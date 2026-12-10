import AppKit
import ApplicationServices
import Carbon.HIToolbox

// MARK: - Return w Finderze otwiera, jak Enter w Windows

/// W Finderze Return zmienia nazwę zaznaczonego elementu, a otwiera dopiero ⌘↓ / ⌘O.
/// Tu, jak w Windows: Return otwiera zaznaczony folder (lub plik), a nazwę zmienia F2
/// (na klawiaturze Maca zwykle fn+F2). Systemowo tego nie przestawisz — robi to aktywny
/// podgląd klawiatury: zamienia Return na ⌘↓, a F2 na Return.
///
/// Return zostaje zwykłym Returnem wszędzie poza samym widokiem plików: przy zmianie
/// nazwy, w wyszukiwaniu, w polach tekstowych, w okienkach z pytaniem („Opróżnić Kosz?")
/// i w każdej innej aplikacji. Rozstrzyga element, który ma fokus (Dostępność).
///
/// Podgląd przechodzi przez KAŻDE naciśnięcie klawisza w systemie, dlatego żyje na
/// własnym wątku: gdyby siedział na głównym, każda chwila zajętości paska opóźniałaby
/// pisanie we wszystkich aplikacjach. Klawisze inne niż Return i F2 przechodzą od razu.
final class ReturnWFinderze {
    static let shared = ReturnWFinderze()
    private static let klucz = "returnOtwieraWFinderze"
    private static let finder = "com.apple.finder"

    /// Domyślnie włączone.
    var wlaczone: Bool {
        get { UserDefaults.standard.object(forKey: Self.klucz) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.klucz)
            newValue ? start() : stop()
        }
    }

    private var watek: Thread?
    private var petla: CFRunLoop?
    private var tap: CFMachPort?
    private var zrodlo: CFRunLoopSource?

    /// Bundle aktywnej aplikacji — z powiadomień, bo wątek podglądu nie powinien pytać
    /// NSWorkspace przy każdym klawiszu.
    private let blokada = NSLock()
    private var _finderAktywny = false
    private var finderAktywny: Bool {
        blokada.lock(); defer { blokada.unlock() }
        return _finderAktywny
    }
    private var obserwator: NSObjectProtocol?

    func start() {
        guard wlaczone, watek == nil else { return }
        ustawAktywna(NSWorkspace.shared.frontmostApplication)
        obserwator = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            self?.ustawAktywna(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        let t = Thread { [weak self] in self?.petlaPodgladu() }
        t.name = "pl.mateusz.varta.return-w-finderze"
        t.qualityOfService = .userInteractive
        watek = t
        t.start()
    }

    func stop() {
        if let obserwator { NSWorkspace.shared.notificationCenter.removeObserver(obserwator) }
        obserwator = nil
        guard let petla else { watek = nil; return }
        CFRunLoopPerformBlock(petla, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            guard let self else { return }
            if let tap = self.tap { CGEvent.tapEnable(tap: tap, enable: false) }
            if let zrodlo = self.zrodlo { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), zrodlo, .commonModes) }
            self.tap = nil
            self.zrodlo = nil
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
        CFRunLoopWakeUp(petla)
        self.petla = nil
        watek = nil
    }

    private func ustawAktywna(_ app: NSRunningApplication?) {
        blokada.lock()
        _finderAktywny = app?.bundleIdentifier == Self.finder
        blokada.unlock()
    }

    private func petlaPodgladu() {
        let maska = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let wskaznik = Unmanaged.passUnretained(self).toOpaque()
        let oddzwonienie: CGEventTapCallBack = { _, typ, zdarzenie, refcon in
            guard let refcon else { return Unmanaged.passUnretained(zdarzenie) }
            let ja = Unmanaged<ReturnWFinderze>.fromOpaque(refcon).takeUnretainedValue()
            return ja.przezPodglad(typ: typ, zdarzenie: zdarzenie)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: maska,
                                           callback: oddzwonienie, userInfo: wskaznik) else {
            dziennikPaska.error("Return w Finderze: nie udało się założyć podglądu klawiatury (zgoda na Dostępność?)")
            DispatchQueue.main.async { [weak self] in self?.watek = nil }
            return
        }
        let zrodlo = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), zrodlo, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        self.zrodlo = zrodlo
        petla = CFRunLoopGetCurrent()
        dziennikPaska.notice("Return w Finderze: podgląd klawiatury założony")
        CFRunLoopRun()
    }

    private func przezPodglad(typ: CGEventType, zdarzenie: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS wyłącza podgląd, który odpowiadał za wolno — włączamy z powrotem.
        if typ == .tapDisabledByTimeout || typ == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(zdarzenie)
        }
        guard typ == .keyDown, finderAktywny else { return Unmanaged.passUnretained(zdarzenie) }
        let kod = Int(zdarzenie.getIntegerValueField(.keyboardEventKeycode))
        guard kod == kVK_Return || kod == kVK_F2 else { return Unmanaged.passUnretained(zdarzenie) }
        let modyfikatory = zdarzenie.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        guard modyfikatory.isEmpty, Self.fokusNaPlikach() else { return Unmanaged.passUnretained(zdarzenie) }

        if kod == kVK_Return {
            // ⌘↓ — „Otwórz" w Finderze: folder w tym samym oknie, plik w swojej aplikacji.
            // Flagi jak przy prawdziwej strzałce (klawisz z bloku numerycznego, „fn").
            zdarzenie.setIntegerValueField(.keyboardEventKeycode, value: Int64(kVK_DownArrow))
            zdarzenie.flags = [.maskCommand, .maskNumericPad, .maskSecondaryFn]
        } else {
            // F2 — zmiana nazwy, czyli to, co w Finderze robi Return.
            zdarzenie.setIntegerValueField(.keyboardEventKeycode, value: Int64(kVK_Return))
            zdarzenie.flags = []
        }
        return Unmanaged.passUnretained(zdarzenie)
    }

    /// Czy fokus jest na samym widoku plików (ikony, lista, kolumny, galeria, biurko).
    /// Wszystko inne — pole tekstowe przy zmianie nazwy, wyszukiwanie, przycisk w okienku
    /// z pytaniem — zostawiamy w spokoju. Gdy nie wiadomo, też: lepiej nie otworzyć
    /// folderu niż zabrać komuś Return w okienku.
    private static func fokusNaPlikach() -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        guard let el = axElement(system, kAXFocusedUIElementAttribute),
              let rola = axString(el, kAXRoleAttribute) else { return false }
        return ["AXOutline", "AXList", "AXTable", "AXBrowser", "AXScrollArea", "AXGroup"].contains(rola)
    }
}
