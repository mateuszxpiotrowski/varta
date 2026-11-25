import AppKit
import SwiftUI

// MARK: - Prawa strona paska: Pobrane, sieć, głośność, bateria, zasilanie
//
// Każdy przycisk ma własne menu — jak w Windows, gdzie sieć, dźwięk i bateria to
// osobne ikony. Menu wyrastają z lewej krawędzi przycisku, tak jak menu aplikacji.

/// Przycisk zasobnika: ikona (albo kilka) w HoverBoxie, klik otwiera menu nad paskiem.
///
/// `wysokosc` — ikony stojące obok Kosza (Pobrane, zasilanie) mają jego wysokość
/// przycisku, ikony stanu (sieć, dźwięk, bateria) niższą, jak zegar obok nich.
/// Podświetlenie i pole kliknięcia idą za tą ramką, więc musi być jedna.
struct ZasobnikPrzycisk<Content: View>: View {
    let help: String
    var wysokosc: CGFloat?
    /// Dostaje lewą krawędź przycisku (globalnie) i sama otwiera menu — także później,
    /// gdy jego zawartość trzeba najpierw przeczytać w tle.
    let otworz: (_ x: CGFloat, _ ekran: NSRect) -> Void
    @ViewBuilder var content: () -> Content
    @ObservedObject private var settings = Settings.shared
    @State private var lewo: CGFloat = 0

    init(help: String, wysokosc: CGFloat? = nil, menu: @escaping () -> NSMenu,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(help: help, wysokosc: wysokosc,
                  otworz: { x, ekran in popUpAboveBar(menu(), x: x, ekran: ekran) },
                  content: content)
    }

    init(help: String, wysokosc: CGFloat? = nil,
         otworz: @escaping (_ x: CGFloat, _ ekran: NSRect) -> Void,
         @ViewBuilder content: @escaping () -> Content) {
        self.help = help
        self.wysokosc = wysokosc
        self.otworz = otworz
        self.content = content
    }

    var body: some View {
        HoverBox {
            content()
                .font(.system(size: 13))
                .padding(.horizontal, 8)
                .frame(minWidth: 32)
                .frame(height: wysokosc ?? settings.contentHeight)
        }
        // Położenie przycisku czytamy z tła, a klik łapie sam HoverBox. Przezroczysta
        // nakładka do klikania zabierała mu najechanie kursorem — stąd brak podświetlenia.
        .background(LewaKrawedz(x: $lewo))
        .onTapGesture {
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
    var height: CGFloat

    var body: some View {
        ZasobnikPrzycisk(help: "Pobrane", wysokosc: height, otworz: Pobrane.pokazMenu) {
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
            m.addItem(ActionItem("Nadaj dostęp…", symbol: "lock.open") {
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
    var height: CGFloat

    var body: some View {
        ZasobnikPrzycisk(help: "Zasilanie", wysokosc: height, menu: Zasobnik.menuZasilania) {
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
    static func menuZasilania() -> NSMenu {
        let m = NSMenu()
        m.addItem(ActionItem("Uśpij", symbol: "moon", Power.sleep))
        m.addItem(ActionItem("Zablokuj ekran", symbol: "lock", Power.lock))
        m.addItem(.separator())
        m.addItem(ActionItem("Uruchom ponownie…", symbol: "arrow.clockwise", Power.restart))
        m.addItem(ActionItem("Wyłącz…", symbol: "power", Power.shutdown))
        m.addItem(.separator())
        m.addItem(ActionItem("Wyloguj…", symbol: "rectangle.portrait.and.arrow.right", Power.logout))
        return m
    }
}
