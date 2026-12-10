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

    /// Skróty, które Varta bierze przy bieżących ustawieniach. Rozmieszczanie okien ich nie
    /// dostaje (`Rozmieszczanie.konflikt`) — inaczej układ zapisany na ⌘Spację, zarejestrowany
    /// przy starcie wcześniej, zabierał ją menu Start, a systemowy Spotlight był już wyłączony.
    static var skroty: [Skrot] {
        let s = Settings.shared
        var w: [Skrot] = []
        if s.zamiastSpotlight { w += [Skrot(kVK_Space, cmdKey), Skrot(kVK_Space, cmdKey | optionKey)] }
        if s.klawiszSpotlight { w.append(Skrot(kVK_F18, 0)) }
        return w
    }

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
        // Zawsze, nie tylko gdy ten proces pamięta, że przemapował: po awarii, wymuszonym
        // zamknięciu czy `kill -9` przemapowanie zostawało w sterowniku do restartu komputera,
        // a klawisz Spotlight wysyłał F18, którego nikt nie obsługiwał. Zdejmujemy wyłącznie
        // własny wpis, więc bez Varty w tle to nic nie zmienia.
        MapowanieKlawiszy.usun(z: klawiszSzukaj, na: klawiszF18)
        przemapowane = false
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
/// Systemowe skróty w serwerze okien (⌘Spacja Spotlight, ⌘Tab przełącznika aplikacji).
enum SymbolicHotKey {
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

/// Przemapowanie klawiszy w sterowniku (to samo, co `hidutil property --matching … --set
/// UserKeyMapping`). Każda klawiatura ma własną listę i każdą zmieniamy osobno, dokładając
/// i zdejmując tylko swój wpis. Zapis „dla całego systemu" (jak `hidutil` bez `--matching`)
/// rozlewał listę pierwszej klawiatury na wszystkie urządzenia: zamiana ⌘ i ⌥ ustawiona
/// tylko dla klawiatury zewnętrznej trafiała też na wbudowaną i zostawała tam do restartu.
/// Klawiatura podłączona później dostaje przemapowanie przy następnym `zastosuj`.
private enum MapowanieKlawiszy {
    private static let klucz = "UserKeyMapping" as CFString

    private static var klient: IOHIDEventSystemClient { IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault) }

    /// Klawiatury i przyciski multimedialne (Consumer Control) — tylko stamtąd przychodzi
    /// klawisz Spotlight. Reszty urządzeń (czujniki, gładzik) nie dotykamy.
    private static func klawiatury(_ k: IOHIDEventSystemClient) -> [IOHIDServiceClient] {
        // Po wszystkich deklarowanych rolach urządzenia, nie tylko głównej.
        ((IOHIDEventSystemClientCopyServices(k) as? [IOHIDServiceClient]) ?? []).filter { u in
            IOHIDServiceClientConformsTo(u, 1, 6) != 0 || IOHIDServiceClientConformsTo(u, 12, 1) != 0
        }
    }

    private static func lista(_ wartosc: CFTypeRef?) -> [[String: UInt64]] {
        ((wartosc as? [[String: NSNumber]]) ?? []).map { $0.mapValues(\.uint64Value) }
    }

    private static func cf(_ m: [[String: UInt64]]) -> CFArray {
        m.map { $0.mapValues { NSNumber(value: $0) } } as CFArray
    }

    /// `true`, gdy przemapowanie jest choć na jednej klawiaturze.
    static func dodaj(z: UInt64, na: UInt64) -> Bool {
        let k = klient
        sprzatnijGlobalne(k, z: z, na: na)
        var jest = false
        for u in klawiatury(k) {
            let m = lista(IOHIDServiceClientCopyProperty(u, klucz))
            guard let nowa = Reguly.zMapowaniem(m, z: z, na: na) else { continue }
            jest = (nowa == m || IOHIDServiceClientSetProperty(u, klucz, cf(nowa))) || jest
        }
        return jest
    }

    static func usun(z: UInt64, na: UInt64) {
        let k = klient
        sprzatnijGlobalne(k, z: z, na: na)
        for u in klawiatury(k) {
            let m = lista(IOHIDServiceClientCopyProperty(u, klucz))
            let nowa = Reguly.bezMapowania(m, z: z, na: na)
            if nowa != m { _ = IOHIDServiceClientSetProperty(u, klucz, cf(nowa)) }
        }
    }

    /// Wcześniejsze wersje Varty zapisywały przemapowanie dla całego systemu i ono tam
    /// zostaje (system dokłada je też każdemu nowemu urządzeniu). Zdejmujemy z tej listy
    /// tylko swój wpis — raz, potem już go tam nie ma.
    private static func sprzatnijGlobalne(_ k: IOHIDEventSystemClient, z: UInt64, na: UInt64) {
        let m = lista(IOHIDEventSystemClientCopyProperty(k, klucz))
        let nowa = Reguly.bezMapowania(m, z: z, na: na)
        if nowa != m { _ = IOHIDEventSystemClientSetProperty(k, klucz, cf(nowa)) }
    }
}
