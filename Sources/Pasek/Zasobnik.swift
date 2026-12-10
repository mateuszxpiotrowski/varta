import AppKit
import SwiftUI

// MARK: - Prawa strona paska: Pobrane, sieć, głośność, bateria, zasilanie
//
// Każdy przycisk ma własne menu — jak w Windows, gdzie sieć, dźwięk i bateria to
// osobne ikony. Menu wyrastają z lewej krawędzi przycisku, tak jak menu aplikacji.

/// Przycisk zasobnika: ikona (albo kilka) w HoverBoxie, klik otwiera menu nad paskiem.
/// Ma pełną wysokość paska — podświetlenie i pole kliknięcia idą za tą ramką.
struct ZasobnikPrzycisk<Content: View>: View {
    let help: String
    /// Dostaje lewą krawędź przycisku (globalnie) i sama otwiera menu — także później,
    /// gdy jego zawartość trzeba najpierw przeczytać w tle.
    let otworz: (_ x: CGFloat, _ ekran: NSRect) -> Void
    @ViewBuilder var content: () -> Content
    @ObservedObject private var settings = Settings.shared
    @State private var lewo: CGFloat = 0
    /// Ustawiona, gdy przycisk leży w panelu pod strzałką ˄ — jego menu otwiera się wtedy
    /// nad strzałką, a panel się zamyka.
    @Environment(\.kotwicaZasobnika) private var kotwica

    init(help: String, menu: @escaping () -> NSMenu,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(help: help,
                  otworz: { x, ekran in popUpAboveBar(menu(), x: x, ekran: ekran) },
                  content: content)
    }

    init(help: String,
         otworz: @escaping (_ x: CGFloat, _ ekran: NSRect) -> Void,
         @ViewBuilder content: @escaping () -> Content) {
        self.help = help
        self.otworz = otworz
        self.content = content
    }

    var body: some View {
        HoverBox {
            content()
                .font(.system(size: 13))
                .padding(.horizontal, 8)
                .frame(minWidth: 32)
                .frame(height: settings.buttonHeight)
        }
        // Położenie przycisku czytamy z tła, a klik łapie sam HoverBox. Przezroczysta
        // nakładka do klikania zabierała mu najechanie kursorem — stąd brak podświetlenia.
        .background(LewaKrawedz(x: $lewo))
        .onTapGesture {
            if let kotwica {
                // Najpierw zamknąć menu ze strzałką — dwa menu naraz macOS nie pokaże.
                PrzepelnienieZasobnika.zamknij()
                DispatchQueue.main.async { otworz(kotwica.x, kotwica.ekran) }
                return
            }
            let ekran = ekranPodKursorem
            otworz(ekran.minX + lewo, ekran)
        }
        .help(help)
    }
}

/// Zapisuje lewą krawędź widoku (we współrzędnych okna paska) — menu ma z niej wyrastać.
struct LewaKrawedz: View {
    @Binding var x: CGFloat

    var body: some View {
        GeometryReader { g in
            let minX = g.frame(in: .global).minX
            Color.clear
                .onAppear { x = minX }
                .onChange(of: minX) { x = $0 }
        }
    }
}

// MARK: Pobrane

/// Folder Pobrane — to, co w Docku siedziało po prawej stronie kreski.
/// Klik pokazuje trzy ostatnio pobrane pliki i przycisk do całego folderu.
struct PobraneButton: View {
    var body: some View {
        ZasobnikPrzycisk(help: "Pobrane", otworz: Pobrane.pokazMenu) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 18, weight: .medium))
                .frame(width: 28)
        }
    }
}

enum Pobrane {
    static var folder: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    /// Pliki jeszcze pobierane przez przeglądarki — otwieranie ich nie ma sensu.
    private static let niedokonczone: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]

    struct Plik {
        let url: URL
        let pobrano: Date
    }

    private static let kolejka = DispatchQueue(label: "pl.mateusz.varta.pobrane", qos: .userInitiated)

    /// Folder czytamy w tle: przy pierwszym użyciu macOS pyta o zgodę i do odpowiedzi
    /// wątek stoi — na głównym zamroziłoby to cały pasek. Duży folder Pobrane to też
    /// tysiące odczytów dat. Menu pokazuje się, gdy lista jest gotowa.
    static func pokazMenu(x: CGFloat, ekran: NSRect) {
        kolejka.async {
            let pliki = ostatnie()
            DispatchQueue.main.async { popUpAboveBar(menu(pliki), x: x, ekran: ekran) }
        }
    }

    /// `nil`, gdy macOS nie dał dostępu do folderu (zgoda „Pliki i foldery").
    static func ostatnie(_ ile: Int = 3) -> [Plik]? {
        guard let folder else { return nil }
        let klucze: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey]
        guard let pliki = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: klucze, options: [.skipsHiddenFiles])
        else { return nil }
        // „Dodano" to chwila pobrania; data utworzenia bywa datą z archiwum albo z serwera.
        func kiedy(_ u: URL) -> Date {
            let v = try? u.resourceValues(forKeys: Set(klucze))
            return v?.addedToDirectoryDate ?? v?.creationDate ?? .distantPast
        }
        return pliki
            .filter { !niedokonczone.contains($0.pathExtension.lowercased()) }
            .map { Plik(url: $0, pobrano: kiedy($0)) }
            .sorted { $0.pobrano > $1.pobrano }
            .prefix(ile)
            .map { $0 }
    }

    static func menu(_ lista: [Plik]?) -> NSMenu {
        let m = NSMenu()
        if let pliki = lista {
            if pliki.isEmpty {
                let pusto = NSMenuItem(title: "Folder Pobrane jest pusty", action: nil, keyEquivalent: "")
                pusto.isEnabled = false
                m.addItem(pusto)
            }
            let czas = RelativeDateTimeFormatter()
            czas.locale = Locale(identifier: "pl_PL")
            czas.unitsStyle = .short
            for plik in pliki {
                let url = plik.url
                let item = ActionItem(FileManager.default.displayName(atPath: url.path)) {
                    NSWorkspace.shared.open(url)
                }
                let ikona = NSWorkspace.shared.icon(forFile: url.path)
                ikona.size = NSSize(width: 32, height: 32)
                item.image = ikona
                if #available(macOS 14.4, *), plik.pobrano != .distantPast {
                    item.subtitle = czas.localizedString(for: plik.pobrano, relativeTo: Date())
                }
                item.toolTip = url.path
                m.addItem(item)
                // Z wciśniętą Opcją zamiast otwarcia — pokazanie pliku w Finderze.
                let pokaz = ActionItem("Pokaż w Finderze: " + url.lastPathComponent) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                pokaz.image = ikona
                pokaz.isAlternate = true
                pokaz.keyEquivalentModifierMask = .option
                m.addItem(pokaz)
            }
        } else {
            let brak = NSMenuItem(title: "Varta nie ma dostępu do folderu Pobrane", action: nil, keyEquivalent: "")
            brak.isEnabled = false
            m.addItem(brak)
            m.addItem(ActionItem("Nadaj zgodę…", symbol: "lock.open") {
                openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")
            })
        }
        m.addItem(.separator())
        m.addItem(ActionItem("Otwórz folder Pobrane", symbol: "folder") {
            if let folder { NSWorkspace.shared.open(folder) }
        })
        return m
    }
}

// MARK: Kosz

/// Kosz: klik pokazuje ostatnio usunięte rzeczy i przyciski „Otwórz" / „Opróżnij",
/// upuszczenie pliku na ikonę wyrzuca go do Kosza.
struct KoszButton: View {
    @State private var cel = false

    var body: some View {
        ZasobnikPrzycisk(help: "Kosz", otworz: Kosz.pokazMenu) {
            Image(systemName: cel ? "trash.fill" : "trash")
                .font(.system(size: 18, weight: .medium))
                .frame(width: 28)
        }
        .onDrop(of: [.fileURL], isTargeted: $cel) { providers in
            for p in providers where p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
            }
            return true
        }
    }
}

enum Kosz {
    /// Co wiemy o Koszu. macOS chroni jego zawartość: listę plików daje dopiero pełny
    /// dostęp do dysku. Bez niego pytamy Findera o samą liczbę elementów (wystarczy
    /// zgoda na Automatyzację Findera, ta sama co przy kole menu).
    enum Stan {
        case pliki([Pobrane.Plik], liczba: Int)
        case liczba(Int?)
    }

    private static let kolejka = DispatchQueue(label: "pl.mateusz.varta.kosz", qos: .userInitiated)

    static func pokazMenu(x: CGFloat, ekran: NSRect) {
        kolejka.async {
            let stan = odczytaj()
            DispatchQueue.main.async { popUpAboveBar(menu(stan), x: x, ekran: ekran) }
        }
    }

    static var folder: URL? { FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first }

    private static func odczytaj() -> Stan {
        if let folder,
           let pliki = try? FileManager.default.contentsOfDirectory(
               at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey], options: [.skipsHiddenFiles]) {
            // „Dodano do folderu" w Koszu to chwila usunięcia.
            let wedlugUsuniecia = pliki.map { u in
                Pobrane.Plik(url: u, pobrano: (try? u.resourceValues(forKeys: [.addedToDirectoryDateKey]))?
                    .addedToDirectoryDate ?? .distantPast)
            }.sorted { $0.pobrano > $1.pobrano }
            return .pliki(Array(wedlugUsuniecia.prefix(3)), liczba: pliki.count)
        }
        return .liczba(liczbaWedlugFindera())
    }

    private static func liczbaWedlugFindera() -> Int? {
        var blad: NSDictionary?
        let wynik = NSAppleScript(source: "tell application \"Finder\" to count items of trash")?
            .executeAndReturnError(&blad)
        guard blad == nil, let wynik else { return nil }
        return Int(wynik.int32Value)
    }

    static func menu(_ stan: Stan) -> NSMenu {
        let m = NSMenu()
        var pusty = false
        switch stan {
        case .pliki(let pliki, let liczba):
            if pliki.isEmpty {
                pusty = true
                m.addItem(naglowek("Kosz jest pusty"))
            } else {
                m.addItem(naglowek("W Koszu: \(liczba) \(odmiana(liczba)) — ostatnio usunięte:"))
                let czas = RelativeDateTimeFormatter()
                czas.locale = Locale(identifier: "pl_PL")
                czas.unitsStyle = .short
                for p in pliki {
                    let item = ActionItem(FileManager.default.displayName(atPath: p.url.path)) {
                        NSWorkspace.shared.activateFileViewerSelecting([p.url])
                    }
                    let ikona = NSWorkspace.shared.icon(forFile: p.url.path)
                    ikona.size = NSSize(width: 32, height: 32)
                    item.image = ikona
                    if #available(macOS 14.4, *), p.pobrano != .distantPast {
                        item.subtitle = "usunięto " + czas.localizedString(for: p.pobrano, relativeTo: Date())
                    }
                    item.toolTip = "Pokaż w Koszu"
                    m.addItem(item)
                }
            }
        case .liczba(let liczba):
            if let liczba {
                pusty = liczba == 0
                m.addItem(naglowek(liczba == 0 ? "Kosz jest pusty" : "W Koszu: \(liczba) \(odmiana(liczba))"))
            }
            if !pusty {
                m.addItem(naglowek("Lista ostatnio usuniętych wymaga Pełnego dostępu do dysku"))
                m.addItem(ActionItem("Nadaj zgodę…", symbol: "lock.open") {
                    openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
                })
            }
        }
        m.addItem(.separator())
        m.addItem(ActionItem("Otwórz Kosz", symbol: "trash") {
            Power.appleScript("tell application \"Finder\"\nopen trash\nactivate\nend tell")
        })
        // Finder sam pyta o potwierdzenie, zgodnie z ustawieniem użytkownika.
        let oproznij = ActionItem("Opróżnij Kosz…", symbol: "trash.slash") {
            Power.appleScript("tell application \"Finder\"\nactivate\nempty trash\nend tell")
        }
        oproznij.isEnabled = !pusty
        m.addItem(oproznij)
        m.autoenablesItems = false
        return m
    }

    private static func naglowek(_ t: String) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    /// 1 element, 2–4 elementy, 5 elementów, 22 elementy, 25 elementów.
    static func odmiana(_ n: Int) -> String {
        if n == 1 { return "element" }
        let j = n % 10, d = n % 100
        return (2...4).contains(j) && !(12...14).contains(d) ? "elementy" : "elementów"
    }
}

// MARK: Sieć, głośność, bateria

struct SiecButton: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZasobnikPrzycisk(help: "Sieć", menu: { Zasobnik.menuSieci(symbol: model.networkSymbol) }) {
            Image(systemName: model.networkSymbol)
        }
    }
}

struct GlosnoscButton: View {
    @ObservedObject private var volume = VolumeMonitor.shared

    private var podpowiedz: String {
        guard volume.available else { return "Dźwięk" }
        if volume.muted { return "Wyciszono" }
        return "Głośność: \(Int((volume.level * 100).rounded()))%"
    }

    var body: some View {
        ZasobnikPrzycisk(help: podpowiedz, menu: Zasobnik.menuDzwieku) {
            Image(systemName: volume.symbol)
        }
    }
}

struct BateriaButton: View {
    let bateria: BatteryInfo

    var body: some View {
        ZasobnikPrzycisk(help: "Bateria: \(bateria.percent)%" + (bateria.stan.map { ", " + $0 } ?? ""),
                         menu: { Zasobnik.menuBaterii(bateria) }) {
            HStack(spacing: 3) {
                Image(systemName: bateria.symbol)
                Text("\(bateria.percent)%").font(.system(size: 11))
            }
        }
    }
}

struct ZasilanieButton: View {
    var body: some View {
        ZasobnikPrzycisk(help: "Zasilanie", menu: { Zasobnik.menuZasilania() }) {
            Image(systemName: "power")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 24)
        }
    }
}

extension BatteryInfo {
    /// Słownie: ładowanie to nie to samo co podłączenie — pełna bateria na zasilaczu
    /// nie ładuje się, choć ikona dostaje błyskawicę.
    var stan: String? {
        if charging { return "ładowanie" }
        if podlaczona { return "podłączono do zasilania" }
        return nil
    }
}

enum Zasobnik {
    private static func naglowek(_ tekst: String) -> NSMenuItem {
        let i = NSMenuItem(title: tekst, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private static func panel(_ id: String, _ tytul: String? = nil) -> NSMenuItem? {
        guard let p = SettingsPane.find(id) else { return nil }
        return ActionItem((tytul ?? p.title) + "…", symbol: p.symbol) { openSettings(p.pane) }
    }

    static func menuSieci(symbol: String) -> NSMenu {
        let m = NSMenu()
        let stan: String
        switch symbol {
        case "wifi": stan = "Połączono przez Wi‑Fi"
        case "network": stan = "Połączono przez kabel lub inną sieć"
        default: stan = "Brak połączenia z internetem"
        }
        m.addItem(naglowek(stan))
        m.addItem(.separator())
        for id in ["com.apple.wifi-settings-extension", "com.apple.Network-Settings.extension",
                   "com.apple.BluetoothSettings"] {
            if let i = panel(id) { m.addItem(i) }
        }
        return m
    }

    static func menuDzwieku() -> NSMenu {
        let m = NSMenu()
        let vol = VolumeMonitor.shared
        if vol.available {
            m.addItem(VolumeSliderItem())
            m.addItem(ActionItem(vol.muted ? "Włącz dźwięk" : "Wycisz",
                                 symbol: vol.muted ? "speaker.wave.2" : "speaker.slash") {
                vol.toggleMute()
            })
        } else {
            m.addItem(naglowek("To wyjście dźwięku nie ma regulacji głośności"))
        }
        m.addItem(.separator())
        if let i = panel("com.apple.Sound-Settings.extension") { m.addItem(i) }
        return m
    }

    static func menuBaterii(_ b: BatteryInfo) -> NSMenu {
        let m = NSMenu()
        m.addItem(naglowek("Bateria: \(b.percent)%" + (b.stan.map { " — " + $0 } ?? "")))
        m.addItem(.separator())
        if let i = panel("com.apple.Battery-Settings.extension") { m.addItem(i) }
        if let i = panel("com.apple.Displays-Settings.extension") { m.addItem(i) }
        return m
    }

    /// macOS nie ma osobnej hibernacji w interfejsie — „Uśpij" zapisuje stan pamięci
    /// na dysk (tryb `hibernatemode 3`), więc po rozładowaniu baterii i tak wraca.
    /// Ponowne uruchomienie, wyłączenie i wylogowanie pokazują systemowe okno
    /// z odliczaniem — chroni przed przypadkowym kliknięciem i pozwala zachować okna.
    /// `przed` — co zrobić przed każdym poleceniem (menu Start musi się najpierw schować).
    static func menuZasilania(przed: @escaping () -> Void = {}) -> NSMenu {
        let m = NSMenu()
        func dodaj(_ tytul: String, _ symbol: String, _ akcja: @escaping () -> Void) {
            m.addItem(ActionItem(tytul, symbol: symbol) { przed(); akcja() })
        }
        dodaj("Uśpij", "moon", Power.sleep)
        dodaj("Zablokuj ekran", "lock", Power.lock)
        m.addItem(.separator())
        dodaj("Uruchom ponownie…", "arrow.clockwise", Power.restart)
        dodaj("Wyłącz…", "power", Power.shutdown)
        m.addItem(.separator())
        dodaj("Wyloguj…", "rectangle.portrait.and.arrow.right", Power.logout)
        return m
    }
}

// MARK: Strzałka ˄ — ikony schowane z zasobnika

struct KotwicaZasobnika {
    let x: CGFloat
    let ekran: NSRect
}

private struct KluczKotwicyZasobnika: EnvironmentKey {
    static let defaultValue: KotwicaZasobnika? = nil
}

extension EnvironmentValues {
    var kotwicaZasobnika: KotwicaZasobnika? {
        get { self[KluczKotwicyZasobnika.self] }
        set { self[KluczKotwicyZasobnika.self] = newValue }
    }
}

/// Przycisk zasobnika po ikonie — ten sam na pasku i w panelu pod strzałką.
struct IkonaZasobnikaWidok: View {
    let ikona: IkonaZasobnika
    @ObservedObject var model = AppModel.shared

    var body: some View {
        switch ikona {
        case .nieUsypiaj: NieUsypiajButton()
        case .siec: SiecButton(model: model)
        case .glosnosc: GlosnoscButton()
        case .bateria: if let b = model.battery { BateriaButton(bateria: b) }
        }
    }
}

extension IkonaZasobnika {
    /// Które ikony w ogóle są: tabletka, gdy włączona w ustawieniach, bateria — gdy Mac ją ma.
    @MainActor static var dostepne: Set<IkonaZasobnika> {
        var s: Set<IkonaZasobnika> = [.siec, .glosnosc]
        if Settings.shared.showNieUsypiaj { s.insert(.nieUsypiaj) }
        if AppModel.shared.battery != nil { s.insert(.bateria) }
        return s
    }
}

/// Strzałka ˄ przed ikonami zasobnika — jak w Windows: klik pokazuje nad paskiem rząd
/// schowanych ikon, a klik w którąś otwiera jej zwykłe menu.
struct StrzalkaZasobnika: View {
    let schowane: [IkonaZasobnika]

    var body: some View {
        ZasobnikPrzycisk(help: "Pokaż ukryte ikony", otworz: { x, ekran in
            PrzepelnienieZasobnika.pokaz(schowane, x: x, ekran: ekran)
        }) {
            Image(systemName: "chevron.up")
                .font(.system(size: 11, weight: .semibold))
        }
    }
}

enum PrzepelnienieZasobnika {
    private static weak var menu: NSMenu?

    static func pokaz(_ ikony: [IkonaZasobnika], x: CGFloat, ekran: NSRect) {
        let kotwica = KotwicaZasobnika(x: x, ekran: ekran)
        let widok = HStack(spacing: 2) {
            ForEach(ikony) { IkonaZasobnikaWidok(ikona: $0) }
        }
        .padding(.horizontal, 6)
        .environment(\.kotwicaZasobnika, kotwica)
        let host = NSHostingView(rootView: widok)
        host.frame.size = host.fittingSize
        let pozycja = NSMenuItem()
        pozycja.view = host
        let m = NSMenu()
        m.addItem(pozycja)
        m.addItem(.separator())
        m.addItem(ActionItem("Wybierz ikony na pasku…", symbol: "slider.horizontal.3") {
            SettingsWindow.shared.show()
        })
        menu = m
        popUpAboveBar(m, x: x, ekran: ekran)
    }

    static func zamknij() { menu?.cancelTracking() }
}
