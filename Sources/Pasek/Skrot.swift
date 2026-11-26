import AppKit
import Carbon.HIToolbox

// MARK: - Globalne skróty klawiszowe

/// Skrót: kod klawisza i modyfikatory w zapisie Carbon (cmdKey, optionKey…).
struct Skrot: Codable, Hashable {
    var kod: UInt32
    var modyfikatory: UInt32

    /// Napis jak w menu macOS: ⌃⌥⇧⌘ i klawisz według bieżącego układu klawiatury.
    var etykieta: String {
        var s = ""
        if modyfikatory & UInt32(controlKey) != 0 { s += "⌃" }
        if modyfikatory & UInt32(optionKey) != 0 { s += "⌥" }
        if modyfikatory & UInt32(shiftKey) != 0 { s += "⇧" }
        if modyfikatory & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.nazwaKlawisza(kod)
    }

    /// Z naciśnięcia w edytorze. `nil`, gdy skrót byłby za łatwy do przypadkowego
    /// naciśnięcia podczas pisania: bez ⌃/⌥/⌘ wolno tylko klawisze funkcyjne.
    init?(zdarzenie e: NSEvent) {
        let f = e.modifierFlags
        var m: UInt32 = 0
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.command) { m |= UInt32(cmdKey) }
        let kod = UInt32(e.keyCode)
        let silne = m & UInt32(controlKey | optionKey | cmdKey) != 0
        guard silne || Self.funkcyjne.contains(Int(kod)) else { return nil }
        self.init(kod: kod, modyfikatory: m)
    }

    init(kod: UInt32, modyfikatory: UInt32) {
        self.kod = kod
        self.modyfikatory = modyfikatory
    }

    init(_ kod: Int, _ modyfikatory: Int) {
        self.init(kod: UInt32(kod), modyfikatory: UInt32(modyfikatory))
    }

    private static let funkcyjne: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7,
                                             kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13,
                                             kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]

    private static let specjalne: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "Spacja",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19",
    ]

    /// Litera klawisza w bieżącym układzie (polski programisty, QWERTZ…), a nie w US.
    static func nazwaKlawisza(_ kod: UInt32) -> String {
        if let s = specjalne[Int(kod)] { return s }
        guard let zrodlo = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let dane = TISGetInputSourceProperty(zrodlo, kTISPropertyUnicodeKeyLayoutData)
        else { return "#\(kod)" }
        let uklad = Unmanaged<CFData>.fromOpaque(dane).takeUnretainedValue() as Data
        var stan: UInt32 = 0
        var znaki = [UniChar](repeating: 0, count: 4)
        var dlugosc = 0
        let wynik = uklad.withUnsafeBytes { bajty -> OSStatus in
            guard let p = bajty.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(p, UInt16(kod), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &stan, 4, &dlugosc, &znaki)
        }
        guard wynik == noErr, dlugosc > 0 else { return "#\(kod)" }
        return String(utf16CodeUnits: znaki, count: dlugosc).uppercased()
    }
}

/// Wszystkie globalne skróty Varty w jednym miejscu: jeden handler Carbon, wiele
/// rejestracji rozróżnianych numerem. Wcześniej był jeden skrót (menu Start) z własnym
/// handlerem, który reagował na KAŻDY skrót aplikacji — przy kilkudziesięciu skrótach
/// do okien każde naciśnięcie otwierałoby też menu Start.
final class SkrotyGlobalne {
    static let shared = SkrotyGlobalne()

    private struct Rejestracja {
        let skrot: Skrot
        let akcja: () -> Void
        var ref: EventHotKeyRef?
    }

    private var handler: EventHandlerRef?
    private var rejestracje: [UInt32: Rejestracja] = [:]
    private var nastepny: UInt32 = 1
    /// Na czas nagrywania skrótu w edytorze: inaczej naciśnięcie zajętej kombinacji
    /// wykonałoby akcję zamiast dać się nagrać.
    private(set) var wstrzymane = false

    private func zainstalujHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, zdarzenie, _ in
            var id = EventHotKeyID()
            let st = GetEventParameter(zdarzenie, EventParamName(kEventParamDirectObject),
                                       EventParamType(typeEventHotKeyID), nil,
                                       MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard st == noErr, id.signature == SkrotyGlobalne.sygnatura else {
                return OSStatus(eventNotHandledErr)
            }
            let numer = id.id
            DispatchQueue.main.async { SkrotyGlobalne.shared.rejestracje[numer]?.akcja() }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    fileprivate static let sygnatura = OSType(0x5641_5254)   // 'VART'

    /// Zwraca numer rejestracji albo `nil`, gdy system odmówił — zwykle dlatego,
    /// że tę kombinację zajęła już inna aplikacja.
    @discardableResult
    func zarejestruj(_ skrot: Skrot, akcja: @escaping () -> Void) -> UInt32? {
        zainstalujHandler()
        let numer = nastepny
        nastepny += 1
        var r = Rejestracja(skrot: skrot, akcja: akcja, ref: nil)
        if !wstrzymane {
            guard let ref = Self.systemowa(skrot, numer) else { return nil }
            r.ref = ref
        }
        rejestracje[numer] = r
        return numer
    }

    func wyrejestruj(_ numer: UInt32) {
        if let ref = rejestracje[numer]?.ref { UnregisterEventHotKey(ref) }
        rejestracje[numer] = nil
    }

    func wstrzymaj() {
        guard !wstrzymane else { return }
        wstrzymane = true
        for (n, r) in rejestracje {
            if let ref = r.ref { UnregisterEventHotKey(ref) }
            rejestracje[n]?.ref = nil
        }
    }

    func wznow() {
        guard wstrzymane else { return }
        wstrzymane = false
        for (n, r) in rejestracje { rejestracje[n]?.ref = Self.systemowa(r.skrot, n) }
    }

    private static func systemowa(_ s: Skrot, _ numer: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: sygnatura, id: numer)
        let st = RegisterEventHotKey(s.kod, s.modyfikatory, id, GetApplicationEventTarget(), 0, &ref)
        return st == noErr ? ref : nil
    }
}

/// Jeden skrót z czasem życia obiektu — zwolnienie obiektu zdejmuje rejestrację.
final class HotKey {
    private var numer: UInt32?

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        numer = SkrotyGlobalne.shared.zarejestruj(Skrot(kod: keyCode, modyfikatory: modifiers), akcja: action)
    }

    /// Zmiana skrótu w ustawieniach podmienia obiekt, więc stara rejestracja
    /// musi odejść — inaczej działałyby oba naraz.
    deinit {
        if let numer { SkrotyGlobalne.shared.wyrejestruj(numer) }
    }
}
