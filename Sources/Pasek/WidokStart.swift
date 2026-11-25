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

// MARK: - Widok menu Start

struct PinMenuItems: View {
    let url: URL
    @ObservedObject var model: AppModel

    var body: some View {
        Button(model.isStartPinned(url) ? "Odepnij od Start" : "Przypnij do Start") { model.toggleStartPin(url) }
        Button(model.isPinned(url) ? "Odepnij od paska zadań" : "Przypnij do paska zadań") { model.togglePin(url) }
        Divider()
        Button("Pokaż w Finderze") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

struct StartTile: View {
    let url: URL
    @ObservedObject var model: AppModel
    @State private var celDropu = false

    private var label: String { model.displayName(url) }

    var body: some View {
        HoverBox {
            VStack(spacing: 6) {
                AppIcon(image: model.icon(url), size: 34)
                Text(label)
                    .font(.system(size: 10.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        }
        .onTapGesture { model.open(url); StartMenu.shared.hide() }
        .overlay(alignment: .leading) { DropLine(active: celDropu) }
        .onDrag {
            model.dragging = url
            return NSItemProvider(object: url.path as NSString)
        }
        .onDrop(of: [.fileURL, .text], isTargeted: $celDropu) { _ in
            model.moveStartPin(before: url)
            return true
        }
        .contextMenu { PinMenuItems(url: url, model: model) }
        .help(label)
    }
}

/// Kreska wstawienia przy przeciąganiu – bez niej nie widać, gdzie element wyląduje.
struct DropLine: View {
    let active: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(Color.accentColor)
            .frame(width: 3)
            .opacity(active ? 1 : 0)
    }
}

/// Wspólna skorupa wiersza w menu Start: hover, podświetlenie zaznaczenia, „↩" po prawej.
/// Aplikacja, rachunek, panel ustawień i wyszukiwanie w internecie wyglądają tak samo.
struct RowShell<Content: View>: View {
    var highlighted = false
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        HoverBox {
            HStack(spacing: 10) {
                content()
                Spacer(minLength: 4)
                if highlighted {
                    Text("↩").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
        }
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(highlighted ? Color.accentColor.opacity(0.22) : .clear))
        .onTapGesture(perform: action)
    }
}

/// Wiersz z ikoną symbolu – rachunek, panel ustawień, wyszukiwanie w internecie.
struct SymbolRow: View {
    let symbol: String
    let title: String
    var subtitle: String?
    var highlighted = false
    let action: () -> Void

    var body: some View {
        RowShell(highlighted: highlighted, action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

struct AppRow: View {
    let entry: AppEntry
    @ObservedObject var model: AppModel
    var highlighted = false

    var body: some View {
        RowShell(highlighted: highlighted,
                 action: { model.open(entry.url); StartMenu.shared.hide() }) {
            AppIcon(image: model.icon(entry.url), size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).font(.system(size: 13))
                    .lineLimit(1).truncationMode(.tail)
                if entry.fileName != entry.name {
                    Text(entry.fileName).font(.system(size: 10.5)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
        }
        .contextMenu { PinMenuItems(url: entry.url, model: model) }
    }
}

struct StartMenuView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var settings = Settings.shared
    @FocusState private var focused: Bool

    private static let radius: CGFloat = 12
    private static let fieldRadius: CGFloat = 19

    // Liczone przy każdym odrysowaniu, a nie raz przy tworzeniu widoku: korzeń widoku
    // powstaje jeden raz na uruchomienie, więc stała nie zauważyłaby zmiany ustawień.
    private var tileColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4), count: settings.startColumns)
    }
    private var azColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4), count: settings.listColumns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            searchField
            if model.query.isEmpty {
                browse
            } else {
                searchResults
            }
            Divider()
            footer
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)   // rozmiar daje panel (StartMenu.show)
        .background(VisualEffect(material: .popover, cornerRadius: Self.radius))
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .onAppear { focused = true }
        .onChange(of: model.startToken) { _ in
            DispatchQueue.main.async { focused = true }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Szukaj aplikacji (po polsku lub angielsku)", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($focused)
                .onSubmit { model.launchSelected() }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: Self.fieldRadius).fill(Color.primary.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: Self.fieldRadius)
            .strokeBorder(Color.accentColor.opacity(focused ? 0.8 : 0), lineWidth: 1.5))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold))
    }

    // Po otwarciu: przypięte kafelki + pionowa lista wszystkich aplikacji z paskiem A–Z
    private var browse: some View {
        ScrollViewReader { proxy in
            HStack(alignment: .top, spacing: 8) {
                letterStrip(proxy)
                appList
            }
            // Strzałki ↑/↓ przesuwają zaznaczenie – lista musi za nim nadążyć.
            .onChange(of: model.browseIndex) { _ in
                guard let e = model.browseSelection else { return }
                proxy.scrollTo(Self.rowID(e))
            }
        }
    }

    /// Pionowy indeks liter po lewej – klik skacze do sekcji, jak w menu Start.
    private func letterStrip(_ proxy: ScrollViewProxy) -> some View {
        // Własne przewijanie jest konieczne: jako sztywny słupek 27 liter pasek
        // rozpychał menu w pionie i wypychał pole szukania oraz stopkę poza okno.
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 1) {
                ForEach(model.groupedApps) { group in
                    HoverBox {
                        Text(group.id)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 17, height: 16)
                    }
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(Self.sectionID(group.id), anchor: .top)
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
        .frame(width: 17)
    }

    private var appList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if !model.startPins.isEmpty {
                    listHeader("Przypięte")
                    LazyVGrid(columns: tileColumns, spacing: 2) {
                        ForEach(model.startPins, id: \.self) { url in
                            StartTile(url: url, model: model)
                        }
                    }
                    Divider().padding(.vertical, 6)
                }
                // Te trzy nagłówki przewijają się normalnie – przyklejone są tylko
                // litery, bo tylko one mówią, gdzie jesteś na liście A–Z.
                if !model.frequentApps.isEmpty {
                    listHeader("Najczęściej używane")
                    ForEach(model.frequentApps) { entry in shortcutRow(entry) }
                }
                if !model.recentApps.isEmpty {
                    listHeader("Ostatnio dodane")
                    ForEach(model.recentApps) { entry in shortcutRow(entry) }
                }
                listHeader("Wszystkie aplikacje", count: model.allApps.count)
                ForEach(model.groupedApps) { group in
                    Section {
                        // Siatka także przy jednej kolumnie – jeden układ zamiast dwóch gałęzi.
                        LazyVGrid(columns: azColumns, alignment: .leading, spacing: 2) {
                            ForEach(group.apps) { entry in listRow(entry) }
                        }
                    } header: {
                        letterHeader(group.id)
                            .id(Self.sectionID(group.id))
                    }
                }
            }
            .padding(.trailing, 4)
        }
    }

    /// Wiersz listy A–Z: bierze udział w zaznaczaniu strzałkami i w przewijaniu.
    private func listRow(_ entry: AppEntry) -> some View {
        AppRow(entry: entry, model: model,
               highlighted: entry.id == model.browseSelection?.id)
            .id(Self.rowID(entry))
    }

    /// Wiersz w sekcjach u góry. Ten sam program jest też niżej na liście A–Z, więc
    /// nie może dublować ani identyfikatora przewijania, ani podświetlenia.
    private func shortcutRow(_ entry: AppEntry) -> some View {
        AppRow(entry: entry, model: model)
    }

    private static func rowID(_ entry: AppEntry) -> String { "az-" + entry.id }
    private static func sectionID(_ letter: String) -> String { "sekcja-" + letter }

    /// Nagłówek sekcji na liście – płaski, przewija się razem z wierszami.
    private func listHeader(_ text: String, count: Int? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            sectionTitle(text)
            if let count {
                Text("\(count)")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 5)
    }

    private func letterHeader(_ letter: String) -> some View {
        HStack(spacing: 8) {
            Text(letter)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
            Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 0.5)
        }
        .padding(.top, 10)
        .padding(.bottom, 3)
        .padding(.horizontal, 6)
    }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(model.hasAppMatches ? "Najlepsze dopasowania" : "Brak pasujących aplikacji")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { idx, row in
                            resultRow(row, selected: idx == model.selectedIndex)
                                .id(row.id)
                        }
                    }
                }
                .onChange(of: model.selectedIndex) { i in
                    guard model.rows.indices.contains(i) else { return }
                    proxy.scrollTo(model.rows[i].id)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func resultRow(_ row: StartRow, selected: Bool) -> some View {
        switch row {
        case .app(let entry):
            AppRow(entry: entry, model: model, highlighted: selected)
        case .calc(let expression, let result):
            SymbolRow(symbol: "equal.square", title: result,
                      subtitle: "\(expression) · ↩ kopiuje wynik",
                      highlighted: selected) { model.activate(row) }
        case .pane(let pane):
            SymbolRow(symbol: pane.symbol, title: pane.title,
                      subtitle: "Ustawienia systemowe",
                      highlighted: selected) { model.activate(row) }
        case .web(let q):
            SymbolRow(symbol: "globe", title: "Szukaj w internecie: „\(q)”",
                      highlighted: selected) { model.activate(row) }
        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                Text(NSFullUserName()).font(.system(size: 13))
            }
            Spacer()
            BarIconButton(systemName: "gearshape", help: "Ustawienia Varty") {
                StartMenu.shared.hide()
                SettingsWindow.shared.show()
            }
            Menu {
                Button("Ustawienia Varty…") { StartMenu.shared.hide(); SettingsWindow.shared.show() }
                Divider()
                Button("Uśpij") { StartMenu.shared.hide(); Power.sleep() }
                Button("Zablokuj ekran") { StartMenu.shared.hide(); Power.lock() }
                Divider()
                Button("Uruchom ponownie…") { StartMenu.shared.hide(); Power.restart() }
                Button("Wyłącz…") { StartMenu.shared.hide(); Power.shutdown() }
                Button("Wyloguj…") { StartMenu.shared.hide(); Power.logout() }
                Divider()
                Button("Zakończ Vartę") { NSApp.terminate(nil) }
                Button("Przywróć paski macOS i zakończ") { Power.restoreBarsAndQuit() }
            } label: {
                Image(systemName: "power").font(.system(size: 16, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Zasilanie")
        }
    }
}
