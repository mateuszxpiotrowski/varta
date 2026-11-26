import AppKit
import Carbon.HIToolbox
import IOKit.hid

// MARK: - Wyszukiwanie Varty zamiast Spotlight

/// ⌘Spacja i klawisz Spotlight (F4 z lupą) otwierają menu Start z polem wyszukiwania
/// zamiast Spotlight.
///
/// ⌘Spacja: to systemowy skrót („symbolic hotkey" nr 64). Dopóki jest włączony, żadna
/// aplikacja nie dostanie tej kombinacji, więc na czas działania Varty wyłączamy go
/// w serwerze okien — bez ruszania ustawień systemowych na dysku. Po wylogowaniu wraca
/// sam, a przy zamknięciu Varty oddajemy go od razu.
///
/// Klawisz Spotlight nie jest zwykłym klawiszem: wysyła „Szukaj" (HID Consumer, AC Search)
/// i macOS sam otwiera Spotlight, zanim cokolwiek zobaczy aplikacja. Przemapowujemy go
/// w sterowniku klawiatury na F18 — klawisz, którego żadna klawiatura nie ma — i F18
/// rejestrujemy jak zwykły skrót. Tak samo robią Raycast i Alfred.
enum ZamiastSpotlight {
    /// Systemowe skróty: 64 — wyszukiwanie Spotlight, 65 — okno wyszukiwania Findera.
    private static let skrotySystemowe: [Int32] = [64, 65]
    private static let klawiszSzukaj: UInt64 = 0x0C_0000_0221     // Consumer: AC Search
    private static let klawiszF18: UInt64 = 0x07_0000_006D         // Keyboard: F18

    private static var numery: [UInt32] = []
    private static var wylaczoneSystemowe: [Int32] = []
    private static var przemapowane = false

    /// Stan z ustawień — przy starcie i po każdej zmianie przełączników.
    static func zastosuj() {
        przywroc()
        let s = Settings.shared
        let otworz = { StartMenu.shared.toggle() }

        if s.zamiastSpotlight {
            // Według ustawień użytkownika, nie bieżącego stanu: po awarii Varty skrót mógł
            // zostać wyłączony w serwerze okien i bez tego nie wróciłby przy zamknięciu.
            for nr in skrotySystemowe where SymbolicHotKey.wlaczonyWUstawieniach(nr) {
                SymbolicHotKey.ustaw(nr, wlaczony: false)
                wylaczoneSystemowe.append(nr)
            }
            dodaj(Skrot(kVK_Space, cmdKey), otworz)
            dodaj(Skrot(kVK_Space, cmdKey | optionKey), otworz)
        }
        if s.klawiszSpotlight {
            przemapowane = MapowanieKlawiszy.dodaj(z: klawiszSzukaj, na: klawiszF18)
            dodaj(Skrot(kVK_F18, 0), otworz)
        }
        dziennikPaska.notice("zamiast Spotlight: ⌘Spacja=\(s.zamiastSpotlight), klawisz Spotlight=\(s.klawiszSpotlight) (przemapowany=\(przemapowane)), wyłączone skróty systemowe=\(wylaczoneSystemowe, privacy: .public)")
    }

    /// Oddaje systemowi wszystko, co zabrała Varta: przy wyłączeniu funkcji i przy zamknięciu.
    static func przywroc() {
        numery.forEach { SkrotyGlobalne.shared.wyrejestruj($0) }
        numery = []
        // Tylko te, które sami wyłączyliśmy — skrót wyłączony przez użytkownika zostaje wyłączony.
        for nr in wylaczoneSystemowe { SymbolicHotKey.ustaw(nr, wlaczony: true) }
        wylaczoneSystemowe = []
        if przemapowane {
            MapowanieKlawiszy.usun(z: klawiszSzukaj)
            przemapowane = false
        }
    }

    private static func dodaj(_ s: Skrot, _ akcja: @escaping () -> Void) {
        if let n = SkrotyGlobalne.shared.zarejestruj(s, akcja: akcja) {
            numery.append(n)
        } else {
            dziennikPaska.error("zamiast Spotlight: skrót \(s.etykieta, privacy: .public) zajęty")
        }
    }
}

/// Systemowe skróty macOS, włączane i wyłączane w serwerze okien na czas sesji.
private enum SymbolicHotKey {
    private typealias UstawFn = @convention(c) (Int32, Bool) -> CGError
    private typealias CzyFn = @convention(c) (Int32) -> Bool
    private static let ustawFn = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSetSymbolicHotKeyEnabled")
        .map { unsafeBitCast($0, to: UstawFn.self) }
    private static let czyFn = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsSymbolicHotKeyEnabled")
        .map { unsafeBitCast($0, to: CzyFn.self) }

    static func wlaczony(_ nr: Int32) -> Bool { czyFn?(nr) ?? false }

    /// Czy skrót jest włączony w Ustawieniach systemowych (Klawiatura → Skróty).
    /// Brak wpisu znaczy ustawienie fabryczne — włączony.
    static func wlaczonyWUstawieniach(_ nr: Int32) -> Bool {
        let wszystkie = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
                                                  "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        guard let wpis = wszystkie?[String(nr)] as? [String: Any] else { return true }
        return (wpis["enabled"] as? NSNumber)?.boolValue ?? true
    }

    static func ustaw(_ nr: Int32, wlaczony: Bool) {
        _ = ustawFn?(nr, wlaczony)
    }
}

/// Przemapowanie klawiszy w sterowniku (to samo, co `hidutil property --set UserKeyMapping`).
/// Trzyma cudze przemapowania: dokłada i zdejmuje tylko swoje.
private enum MapowanieKlawiszy {
    private static let klucz = "UserKeyMapping" as CFString
    private static let zrodlo = "HIDKeyboardModifierMappingSrc"
    private static let cel = "HIDKeyboardModifierMappingDst"

    private static var klient: IOHIDEventSystemClient { IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault) }

    /// Obecne przemapowania — z pierwszej klawiatury, która jakieś ma.
    private static func obecne(_ k: IOHIDEventSystemClient) -> [[String: UInt64]] {
        let uslugi = (IOHIDEventSystemClientCopyServices(k) as? [IOHIDServiceClient]) ?? []
        for u in uslugi {
            if let m = IOHIDServiceClientCopyProperty(u, klucz) as? [[String: NSNumber]], !m.isEmpty {
                return m.map { $0.mapValues(\.uint64Value) }
            }
        }
        return []
    }

    private static func zapisz(_ m: [[String: UInt64]], _ k: IOHIDEventSystemClient) -> Bool {
        let wartosc = m.map { $0.mapValues { NSNumber(value: $0) } } as CFArray
        return IOHIDEventSystemClientSetProperty(k, klucz, wartosc)
    }

    static func dodaj(z: UInt64, na: UInt64) -> Bool {
        let k = klient
        var m = obecne(k).filter { $0[zrodlo] != z }
        m.append([zrodlo: z, cel: na])
        return zapisz(m, k)
    }

    static func usun(z: UInt64) {
        let k = klient
        _ = zapisz(obecne(k).filter { $0[zrodlo] != z }, k)
    }
}
