import AppKit
import SwiftUI
import IOKit.ps
import Carbon.HIToolbox
import ServiceManagement
import ApplicationServices
import Network
import QuartzCore
import CoreAudio
import Combine
import UniformTypeIdentifiers
import ScreenCaptureKit

// MARK: - Ustawienia

/// Trzy formularze paska. Kiedyś jeden długi formularz w osobnej zakładce; teraz każdy
/// jest pozycją na wspólnej liście po lewej, obok zestawów kursorów i koła menu —
/// jedno okno, jeden styl nawigacji dla całej aplikacji.
struct PasekForm: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Wygląd") {
                VStack(alignment: .leading) {
                    Text("Wysokość: \(Int(settings.barHeight)) pt")
                    Slider(value: $settings.barHeight, in: 36...72, step: 2)
                }
                Picker("Ikona przycisku menu Start", selection: $settings.startSymbol) {
                    ForEach(Settings.symbols, id: \.self) { name in
                        Image(systemName: name).tag(name)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section("Na pasku") {
                Toggle("Kosz", isOn: $settings.showTrash)
                Toggle("Pobrane", isOn: $settings.showDownloads)
                Toggle("Przycisk zasilania", isOn: $settings.showPower)
                Toggle("„Nie usypiaj” (tabletka: Mac nie zasypia, także po zamknięciu klapy)", isOn: $settings.showNieUsypiaj)
                Toggle("Pasek „Pokaż pulpit” przy prawej krawędzi", isOn: $settings.showDesktopButton)
                Toggle("Animacja rozsypania w pył (ikony i koła podglądu)", isOn: $settings.animacjaZnikania)
                    .help("Działa także przy włączonym „Ogranicz ruch” (Ustawienia systemowe → Dostępność → Wyświetlacz). Pozostałe animacje Varty — koła podglądu, karuzela ⌘Tab, wysuwanie paneli — są wtedy wyłączone.")
            }
            Section("Zasobnik — ikony przy zegarze") {
                // Odznaczona ikona chowa się pod strzałką ˄ przed zasobnikiem.
                ForEach(IkonaZasobnika.allCases) { ikona in
                    Toggle(ikona.etykieta, isOn: Binding(
                        get: { !settings.schowaneWZasobniku.contains(ikona.rawValue) },
                        set: { widoczna in
                            settings.schowaneWZasobniku.removeAll { $0 == ikona.rawValue }
                            if !widoczna { settings.schowaneWZasobniku.append(ikona.rawValue) }
                        }))
                    .disabled(ikona == .nieUsypiaj && !settings.showNieUsypiaj)
                }
                Text("Odznaczone chowają się pod strzałką ˄ przed zasobnikiem.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Kalendarz pod zegarem") {
                Toggle("Wydarzenia z aplikacji Kalendarz (kropki pod dniami, lista po najechaniu)",
                       isOn: $settings.wydarzeniaWKalendarzu)
                if settings.wydarzeniaWKalendarzu { WyborKalendarzy() }
            }
            Section("Podgląd okien") {
                Toggle("Podgląd okien po najechaniu na aplikację", isOn: $settings.windowPeek)
                Picker("Przełącznik okien z miniaturami (jak Alt+Tab)", selection: $settings.przelacznikOkien) {
                    ForEach(SkrotPrzelacznika.allCases) { Text($0.etykieta).tag($0) }
                }
                // Wspólne dla podglądu i przełącznika — wyszarzone dopiero, gdy oba są wyłączone.
                Toggle("Miniatury okien zamiast ikon", isOn: $settings.windowThumbs)
                    .disabled(!settings.windowPeek && settings.przelacznikOkien == .wylaczony)
                    .help("W podglądzie i w przełączniku okien. Wymaga zgody na Nagrywanie ekranu.")
                Toggle("Nieprzeczytane rozmowy jako kółeczka przy Wiadomościach", isOn: $settings.rozmowyWPodgladzie)
                    .disabled(!settings.windowPeek)
                    .help("Klik otwiera rozmowę. Wymaga Pełnego dostępu do dysku; imiona i zdjęcia — z Kontaktów.")
            }
        }
        .formStyle(.grouped)
    }
}

/// Które kalendarze pokazywać pod zegarem; bez zgody — prośba o nią. Domyślnie wszystkie
/// poza kalendarzami świąt, które dublowałyby niebieskie kółka.
struct WyborKalendarzy: View {
    @ObservedObject private var settings = Settings.shared
    @State private var kalendarze: [KalendarzApple.Kalendarz] = []
    @State private var dostep = KalendarzApple.dostep

    var body: some View {
        Group {
            switch dostep {
            case .jest:
                ForEach(kalendarze) { k in
                    Toggle(isOn: pokazywany(k)) {
                        HStack(spacing: 7) {
                            Circle().fill(Color(nsColor: k.kolor)).frame(width: 9, height: 9)
                            Text(k.tytul)
                            Text(k.zrodlo).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
            case .nieZapytano:
                HStack {
                    Text("Varta potrzebuje zgody na Kalendarze.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Nadaj zgodę…") { KalendarzApple.shared.poprosODostep { _ in odswiez() } }
                }
            case .brak:
                HStack {
                    Text("Brak zgody na Kalendarze — włącz Vartę w Ustawieniach systemowych.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Otwórz Ustawienia systemowe…") { openSettings(KalendarzApple.panelZgody) }
                }
            }
        }
        .onAppear(perform: odswiez)
        // Powrót z Ustawień systemowych albo z okna zgody.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in odswiez() }
    }

    private func odswiez() {
        dostep = KalendarzApple.dostep
        KalendarzApple.shared.kalendarze { kalendarze = $0 }
    }

    private func pokazywany(_ k: KalendarzApple.Kalendarz) -> Binding<Bool> {
        let pominiete = { KalendarzApple.pominiete(kalendarze.map { (id: $0.id, tytul: $0.tytul) }) }
        return Binding(
            get: { !pominiete().contains(k.id) },
            set: { pokaz in
                var p = pominiete()
                if pokaz { p.remove(k.id) } else { p.insert(k.id) }
                settings.pominieteKalendarze = p.sorted()
            })
    }
}

struct MenuStartForm: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Układ") {
                VStack(alignment: .leading) {
                    Text("Szerokość: \(Int(settings.startWidth)) pt")
                    Slider(value: $settings.startWidth, in: 560...1000, step: 20)
                }
                Stepper("Przypiętych kafelków w rzędzie: \(settings.startColumns)",
                        value: $settings.startColumns, in: 3...9)
                Picker("Lista wszystkich aplikacji", selection: $settings.listColumns) {
                    Text("Jedna kolumna").tag(1)
                    Text("Dwie kolumny").tag(2)
                    Text("Trzy kolumny").tag(3)
                }
            }
            Section("Skrót") {
                Picker("Otwieranie menu Start", selection: $settings.hotKey) {
                    ForEach(HotKeyChoice.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
            }
            Section {
                Toggle("Szukaj także plików i folderów", isOn: $settings.szukajPlikow)
            } header: {
                Text("Wyszukiwanie")
            } footer: {
                Text("Pliki i foldery z katalogu domowego, z indeksu Spotlight. Na górze te otwierane w ostatnich 90 dniach — od najświeższego; pozostałe pod nimi.")
            }
            Section {
                Toggle("⌘Spacja i ⌥⌘Spacja otwierają wyszukiwanie Varty", isOn: $settings.zamiastSpotlight)
                Toggle("Klawisz Spotlight (F4 z lupą) otwiera wyszukiwanie Varty", isOn: $settings.klawiszSpotlight)
            } header: {
                Text("Zamiast Spotlight")
            } footer: {
                Text("Na czas działania Varty skrót Spotlight jest wyłączony, a klawisz z lupą przemapowany. Po wyłączeniu przełącznika albo zamknięciu Varty Spotlight wraca od razu — ustawienia systemowe na dysku zostają nietknięte.")
            }
        }
        .formStyle(.grouped)
    }
}

struct SystemForm: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var model = AppModel.shared
    @AppStorage("returnOtwieraWFinderze") private var returnWFinderze = true

    var body: some View {
        Form {
            Section("Zastąpienie Docka") {
                Toggle("Varta zastępuje Dock i pasek menu macOS", isOn: $settings.zastepujeDock)
                Text(Settings.opisZastapieniaDocka + " Wyłączenie przywraca Dock i pasek menu.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Dock schowany całkiem (okna przycina Varta)", isOn: $settings.ukryjDock)
                    .disabled(!settings.zastepujeDock)
                Text("Dock nie prześwituje spod paska ani w Mission Control. Okno rozciągnięte do dołu "
                     + "ekranu (maksymalizacja, kafelkowanie) Varta skraca do górnej krawędzi paska — także "
                     + "na dodatkowych monitorach. Wymaga zgody na Dostępność. Wyłączone: Dock leży pod "
                     + "paskiem i sam rezerwuje miejsce.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Finder") {
                Toggle("Return otwiera zaznaczony folder, jak Enter w Windows", isOn: $returnWFinderze)
                    .onChange(of: returnWFinderze) { ReturnWFinderze.shared.wlaczone = $0 }
                Text("Nazwę zmienia wtedy F2 (na klawiaturze Maca fn+F2). W polach tekstowych, "
                   + "przy zmianie nazwy i w okienkach z pytaniem Return działa jak zwykle.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Monitory") {
                Toggle("Pasek na wszystkich monitorach", isOn: $settings.allScreens)
                Text("Miejsce pod pasek rezerwuje Dock, a ten jest tylko na jednym ekranie — "
                   + "na pozostałych zmaksymalizowane okna wejdą pod pasek.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Uruchamianie") {
                Toggle("Uruchamiaj Vartę przy logowaniu", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                Button("Pokaż ekran powitalny") { PowitanieWindow.shared.show() }
            }
            Section {
                HStack {
                    Button("Przywróć domyślne ustawienia paska") { settings.reset() }
                    Spacer()
                    Text("Zmiany działają od razu.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct ZgodyForm: View {
    var body: some View {
        Form { Section("Zgody systemowe") { ZgodyView().padding(.vertical, 6) } }
            .formStyle(.grouped)
    }
}

/// Jedno okno na całą Vartę: lista po lewej prowadzi i do ustawień paska, i do kursorów.
struct VartaSettingsView: View {
    var body: some View {
        ContentView()
            .environmentObject(Kursory.store)
            .environmentObject(Kursory.wheel)
            .frame(minWidth: 860, minHeight: 620)
    }
}

/// Zakładka, którą ustawienia mają pokazać przy następnym otwarciu.
final class NawigacjaUstawien: ObservableObject {
    static let shared = NawigacjaUstawien()
    @Published var zadany: Panel?
}

final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(panel: Panel? = nil) {
        if let panel { NawigacjaUstawien.shared.zadany = panel }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 660),
                             styleMask: [.titled, .closable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Ustawienia Varty"
            w.isReleasedWhenClosed = false       // okno wraca po zamknięciu
            w.contentView = NSHostingView(rootView: VartaSettingsView())
            w.center()
            window = w
        }
        // Aplikacja jest typu .accessory, więc bez aktywacji okno nie dostanie klawiatury.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
