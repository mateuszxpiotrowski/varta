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
                    Text("Wysokość: \(Int(settings.barHeight)) px")
                    Slider(value: $settings.barHeight, in: 36...72, step: 2)
                }
                Picker("Ikona przycisku Aplikacje", selection: $settings.startSymbol) {
                    ForEach(Settings.symbols, id: \.self) { name in
                        Image(systemName: name).tag(name)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section("Zawartość") {
                Toggle("Pasek „Pokaż pulpit” przy prawej krawędzi", isOn: $settings.showDesktopButton)
                Toggle("Kosz na pasku", isOn: $settings.showTrash)
                Toggle("Folder Pobrane na pasku", isOn: $settings.showDownloads)
                Toggle("Przycisk zasilania na pasku", isOn: $settings.showPower)
                Toggle("Ikona znikająca z paska rozsypuje się w pył", isOn: $settings.animacjaZnikania)
            }
            Section("Podgląd okien") {
                Toggle("Podgląd okien po najechaniu na aplikację", isOn: $settings.windowPeek)
                Toggle("Żywe miniatury w podglądzie", isOn: $settings.windowThumbs)
                    .disabled(!settings.windowPeek)
            }
        }
        .formStyle(.grouped)
    }
}

struct MenuStartForm: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Form {
            Section("Układ") {
                VStack(alignment: .leading) {
                    Text("Szerokość: \(Int(settings.startWidth)) px")
                    Slider(value: $settings.startWidth, in: 560...1000, step: 20)
                }
                Stepper("Kafelki przypiętych w rzędzie: \(settings.startColumns)",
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
                Toggle("⌘ Spacja i ⌥⌘ Spacja otwierają wyszukiwanie Varty", isOn: $settings.zamiastSpotlight)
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

    var body: some View {
        Form {
            Section("Zastąpienie Docka") {
                Toggle("Varta zastępuje Dock i pasek menu macOS", isOn: $settings.zastepujeDock)
                Text("Dock leży schowany pod paskiem i rezerwuje mu miejsce, więc okna innych "
                   + "aplikacji kończą się nad paskiem. Wyłączenie przywraca Dock i pasek menu.")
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
