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
import OpenDirectory

// MARK: - Widok menu Start

struct PinMenuItems: View {
    let url: URL
    @ObservedObject var model: AppModel

    var body: some View {
        Button(model.isStartPinned(url) ? "Odepnij od menu Start" : "Przypnij do menu Start") { model.toggleStartPin(url) }
        Button(model.isPinned(url) ? "Odepnij od paska zadań" : "Przypnij do paska zadań") { model.togglePin(url) }
        Divider()
        Button("Pokaż w Finderze") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

/// Przewija listę menu Start tak, żeby zaznaczona pozycja była widoczna — o tyle,
/// o ile wystaje poza krawędź, jak w każdej liście macOS.
final class PrzewijanieListy {
    /// Niewidoczny widok AppKitu w treści listy — z niego szukamy jej NSScrollView.
    weak var kotwica: NSView?
    private weak var znaleziony: NSScrollView?
    private var poprzedniWiersz: Int?

    /// NSScrollView listy, szukany dopiero przy pierwszym przewinięciu — wcześniej
    /// kotwica nie musi jeszcze być w oknie.
    ///
    /// `enclosingScrollView` bywa pusty: SwiftUI (SDK 26) nie wkłada widoków AppKitu
    /// z treści ScrollView do hierarchii jego NSScrollView. Wtedy szukamy NSScrollView
    /// w oknie po położeniu — tego, który leży pod środkiem listy (pasek liter jest obok).
    private var widok: NSScrollView? {
        if let z = znaleziony, z.window != nil { return z }
        guard let v = kotwica else { return nil }
        if let s = v.enclosingScrollView { znaleziony = s; return s }
        guard let korzen = v.window?.contentView else { return nil }
        let srodek = v.convert(v.bounds, to: nil).midX
        func wszystkie(_ x: NSView) -> [NSScrollView] {
            ((x as? NSScrollView).map { [$0] } ?? []) + x.subviews.flatMap(wszystkie)
        }
        znaleziony = wszystkie(korzen).filter { s in
            let f = s.convert(s.bounds, to: nil)
            return f.minX <= srodek && srodek <= f.maxX
        }.max { $0.frame.width < $1.frame.width }
        return znaleziony
    }
    private static let margines: CGFloat = 6
    /// Gdy pozycji jeszcze nie ma na ekranie (lista leniwa) — o wysokość wiersza.
    private static let wysokoscWiersza: CGFloat = 42

    /// `ramka` — położenie pozycji względem góry widocznej części listy (z preferencji).
    func pokaz(_ ramka: CGRect?, wysokosc: CGFloat, wiersz: Int?) {
        defer { poprzedniWiersz = wiersz }
        guard let s = widok else { return }
        let clip = s.contentView
        var y = clip.bounds.origin.y
        if let r = ramka, wysokosc > 0 {
            if r.maxY > wysokosc - Self.margines {
                y += r.maxY - wysokosc + Self.margines
            } else if r.minY < Self.margines {
                y += r.minY - Self.margines
            } else {
                return                                   // widać całą — nic nie ruszamy
            }
        } else if let w = wiersz, let p = poprzedniWiersz, w != p {
            y += (w > p ? 1 : -1) * Self.wysokoscWiersza
        } else {
            return
        }
        let najdalej = max(0, (s.documentView?.frame.height ?? 0) - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(0, y), najdalej)))
        s.reflectScrolledClipView(clip)
    }
}

/// Niewidoczny widok w treści listy — kotwica do znalezienia jej NSScrollView.
struct UchwytPrzewijania: NSViewRepresentable {
    let przewijanie: PrzewijanieListy

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        przewijanie.kotwica = v
        return v
    }

    func updateNSView(_ v: NSView, context: Context) { przewijanie.kotwica = v }
}

/// Zgłasza położenie pozycji listy menu Start względem jej widocznego obszaru.
struct PozycjaNaLiscie: View {
    static let przestrzen = "listaMenuStart"
    let id: String

    var body: some View {
        GeometryReader { g in
            Color.clear.preference(key: PozycjeNaLiscie.self,
                                   value: [id: g.frame(in: .named(Self.przestrzen))])
        }
    }
}

struct PozycjeNaLiscie: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, nowy in nowy }
    }
}

struct StartTile: View {
    let url: URL
    @ObservedObject var model: AppModel
    var highlighted = false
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
        .background(Rectangle().fill(highlighted ? Color.accentColor.opacity(0.22) : .clear))
        .onTapGesture { model.open(url); StartMenu.shared.hide() }
        .overlay(alignment: .leading) { DropLine(active: celDropu) }
        // Przeciągnięty na pasek — przypina się tam (Przeciaganie.swift).
        .onDrag { Przeciaganie.shared.rozpocznij(url, z: .start) }
        .onDrop(of: UTType.doPaska, isTargeted: $celDropu) { _ in
            // Kafelek z menu Start albo ikona z paska — staje przed tym kafelkiem.
            guard model.dragging != nil else { return false }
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
        .background(Rectangle().fill(highlighted ? Color.accentColor.opacity(0.22) : .clear))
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

/// Zdjęcie konta macOS — to samo co na ekranie logowania i w Ustawieniach systemowych.
/// Bez zdjęcia (albo zanim się wczyta) — szara sylwetka.
struct AwatarKonta: View {
    var rozmiar: CGFloat
    @ObservedObject private var konto = KontoUzytkownika.shared

    var body: some View {
        Group {
            if let z = konto.zdjecie {
                Image(nsImage: z)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: rozmiar, height: rozmiar)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: rozmiar - 4))
                    .foregroundStyle(.secondary)
                    .frame(width: rozmiar, height: rozmiar)
            }
        }
        .onAppear { konto.wczytaj() }
    }
}

/// Zdjęcie konta czytane z katalogu użytkowników (atrybut JPEGPhoto, a gdy go nie ma —
/// obrazek z biblioteki macOS wskazany w atrybucie Picture). Nie wymaga żadnej zgody.
/// Zmniejszane od razu: oryginał ma ok. 1500×1500 px, a pokazujemy 28 pt.
final class KontoUzytkownika: ObservableObject {
    static let shared = KontoUzytkownika()
    @Published private(set) var zdjecie: NSImage?
    private var wczytane: Date?

    /// Raz na kilka minut — zdjęcie zmienia się rzadko, ale może w trakcie działania Varty.
    func wczytaj() {
        if let w = wczytane, Date().timeIntervalSince(w) < 300 { return }
        wczytane = Date()
        DispatchQueue.global(qos: .utility).async {
            let obraz = Self.odczytaj().map { Self.pomniejsz($0, do: 96) }
            DispatchQueue.main.async { self.zdjecie = obraz }
        }
    }

    private static func odczytaj() -> NSImage? {
        guard let wezel = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes)),
              let rekord = try? wezel.record(withRecordType: kODRecordTypeUsers, name: NSUserName(),
                                             attributes: [kODAttributeTypeJPEGPhoto, kODAttributeTypePicture])
        else { return nil }
        if let dane = (try? rekord.values(forAttribute: kODAttributeTypeJPEGPhoto))?.first as? Data,
           let obraz = NSImage(data: dane) {
            return obraz
        }
        if let sciezka = (try? rekord.values(forAttribute: kODAttributeTypePicture))?.first as? String {
            return NSImage(contentsOfFile: sciezka)
        }
        return nil
    }

    private static func pomniejsz(_ obraz: NSImage, do bok: CGFloat) -> NSImage {
        let rozmiar = NSSize(width: bok, height: bok)
        let nowy = NSImage(size: rozmiar)
        nowy.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        obraz.draw(in: NSRect(origin: .zero, size: rozmiar), from: .zero, operation: .copy, fraction: 1)
        nowy.unlockFocus()
        return nowy
    }
}

/// Plik albo folder: nazwa, folder nadrzędny i kiedy ostatnio otwarty.
struct PlikRow: View {
    let plik: PlikWynik
    var highlighted = false
    let action: () -> Void

    private static let czas: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.unitsStyle = .full
        return f
    }()

    private var opis: String {
        let dom = FileManager.default.homeDirectoryForCurrentUser.path
        var gdzie = plik.url.deletingLastPathComponent().path
        if gdzie.hasPrefix(dom) { gdzie = "~" + gdzie.dropFirst(dom.count) }
        guard let d = plik.ostatnio else { return gdzie }
        return gdzie + " · otwarte " + Self.czas.localizedString(for: d, relativeTo: Date())
    }

    var body: some View {
        RowShell(highlighted: highlighted, action: action) {
            Image(nsImage: WyszukiwaniePlikow.shared.ikona(plik))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(plik.nazwa).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Text(opis).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.head)
            }
        }
        .contextMenu {
            Button("Otwórz", action: action)
            Button("Pokaż w Finderze") {
                NSWorkspace.shared.activateFileViewerSelecting([plik.url])
                StartMenu.shared.hide()
            }
            Button("Kopiuj ścieżkę") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(plik.url.path, forType: .string)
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
        // Z listy wszystkich aplikacji też da się przeciągnąć aplikację na pasek.
        .onDrag { Przeciaganie.shared.rozpocznij(entry.url, z: .start) }
    }
}

/// Przycisk w stopce menu Start, który otwiera menu. Zwykłe `Menu` ze SwiftUI nie
/// dostawało podświetlenia po najechaniu — tu ten sam HoverBox co przy kole zębatym
/// obok, a menu wyrasta w górę z lewej krawędzi przycisku.
struct PrzyciskZMenu: View {
    let systemName: String
    let help: String
    let menu: () -> NSMenu
    @State private var kotwica = KotwicaMenu()

    var body: some View {
        HoverBox {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 40)
        }
        .background(UchwytKotwicy(kotwica: kotwica))
        .onTapGesture { kotwica.pokaz(menu()) }
        .help(help)
    }
}

/// Widok AppKit pod przyciskiem — względem niego NSMenu wie, gdzie się otworzyć.
final class KotwicaMenu: Kotwica {
    func pokaz(_ menu: NSMenu) {
        guard let v = widok, v.window != nil else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            return
        }
        // Punkt to lewy górny róg menu: tyle nad przyciskiem, ile menu jest wysokie.
        let nad = wysokoscWidoczna(menu) + 4
        let y = v.isFlipped ? -nad : v.bounds.maxY + nad
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: v)
    }
}

struct StartMenuView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var settings = Settings.shared
    @FocusState private var focused: Bool

    private static let radius: CGFloat = 12
    private static let fieldRadius: CGFloat = 19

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
            TextField(Settings.shared.szukajPlikow ? "Szukaj aplikacji, plików i folderów"
                                                   : "Szukaj aplikacji (po polsku lub angielsku)",
                      text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($focused)
                .onSubmit { model.launchSelected() }
            Button {
                let tekst = model.query
                StartMenu.shared.hide()
                OknoWyszukiwania.shared.pokaz(tekst: tekst)
            } label: {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Wyszukiwanie zaawansowane — w treści plików, jak grep")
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
        HStack(alignment: .top, spacing: 8) {
            letterStrip
            appList
        }
    }

    /// Dokąd przewinąć listę po kliknięciu litery na pasku po lewej.
    @State private var litera: String?

    /// Pionowy indeks liter po lewej – klik skacze do sekcji, jak w menu Start.
    private var letterStrip: some View {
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
                    .onTapGesture { litera = group.id }
                }
            }
            .padding(.top, 2)
        }
        .frame(width: 17)
    }

    /// Przewijanie za zaznaczeniem robimy sami, na NSScrollView listy: `scrollTo`
    /// z SwiftUI w tym widoku nic nie robił (sprawdzone na wyrenderowanym menu —
    /// przesunięcie 0 przy 40 naciśnięciach ↓, z każdym wariantem identyfikatorów).
    @State private var przewijanie = PrzewijanieListy()

    private var appList: some View {
        ScrollViewReader { proxy in
            lista
                // Strzałki przesuwają zaznaczenie – lista musi za nim nadążyć.
                .onChange(of: model.wybranyWPrzegladaniu) { id in
                    guard let id else { return }
                    przewijanie.pokaz(model.ramkiWPrzegladaniu[id], wysokosc: model.wysokoscListy,
                                      wiersz: model.elementyPrzegladania.first { $0.id == id }?.wiersz)
                }
                .onChange(of: litera) { l in
                    guard let l else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(Self.sectionID(l), anchor: .top) }
                    litera = nil
                }
        }
    }

    private var lista: some View {
        ScrollView {
            // Zwykły VStack, nie leniwy: kilkadziesiąt–kilkaset wierszy to dla SwiftUI nic,
            // a dzięki temu znamy położenie KAŻDEJ pozycji i przewijanie za strzałkami jest
            // dokładne. W leniwym stosie wiersze poza ekranem nie istniały, więc przewijanie
            // do nich szło „na oko" i zaznaczenie uciekało pod dolną krawędź.
            VStack(alignment: .leading, spacing: 2) {
                if !model.startPins.isEmpty {
                    listHeader("Przypięte")
                    // Rzędy jako zwykłe wiersze listy, nie LazyVGrid: przewijanie do pozycji
                    // w siatce zagnieżdżonej w liście w SwiftUI nie działa (sprawdzone) —
                    // zaznaczenie strzałkami uciekało poza ekran, a lista stała w miejscu.
                    ForEach(Self.rzedy(model.startPins, settings.startColumns), id: \.self) { rzad in
                        HStack(spacing: 4) {
                            ForEach(rzad, id: \.self) { url in
                                let id = "pin-" + url.path
                                StartTile(url: url, model: model, highlighted: model.wybranyWPrzegladaniu == id)
                                    .frame(maxWidth: .infinity)
                                    .background(PozycjaNaLiscie(id: id))
                            }
                            Self.wypelnienie(settings.startColumns - rzad.count)
                        }
                        .id("rzad-pin-" + rzad[0].path)
                    }
                    Divider().padding(.vertical, 6)
                }
                // Te trzy nagłówki przewijają się normalnie – przyklejone są tylko
                // litery, bo tylko one mówią, gdzie jesteś na liście A–Z.
                if !model.frequentApps.isEmpty {
                    listHeader("Najczęściej używane")
                    ForEach(model.frequentApps) { entry in shortcutRow(entry, "czeste-") }
                }
                if !model.recentApps.isEmpty {
                    listHeader("Ostatnio dodane")
                    ForEach(model.recentApps) { entry in shortcutRow(entry, "nowe-") }
                }
                listHeader("Wszystkie aplikacje", count: model.allApps.count)
                ForEach(model.groupedApps) { group in
                    Section {
                        // Rzędy także przy jednej kolumnie – jeden układ zamiast dwóch gałęzi.
                        ForEach(Self.rzedy(group.apps, settings.listColumns), id: \.first!.id) { rzad in
                            HStack(spacing: 4) {
                                ForEach(rzad) { entry in
                                    listRow(entry).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Self.wypelnienie(settings.listColumns - rzad.count)
                            }
                            .id("rzad-az-" + rzad[0].id)
                        }
                    } header: {
                        letterHeader(group.id)
                            .id(Self.sectionID(group.id))
                    }
                }
            }
            .padding(.trailing, 4)
            .background(UchwytPrzewijania(przewijanie: przewijanie))
        }
        // Położenia pozycji względem widocznego obszaru — z nich pierwsze naciśnięcie
        // strzałki wybiera najwyższą widoczną pozycję.
        .coordinateSpace(name: PozycjaNaLiscie.przestrzen)
        .background(GeometryReader { g in
            Color.clear.onAppear { model.wysokoscListy = g.size.height }
                .onChange(of: g.size.height) { model.wysokoscListy = $0 }
        })
        .onPreferenceChange(PozycjeNaLiscie.self) { model.ramkiWPrzegladaniu = $0 }
    }

    /// Wiersz listy A–Z: bierze udział w zaznaczaniu strzałkami (przewija się jego rząd).
    private func listRow(_ entry: AppEntry) -> some View {
        let id = Self.rowID(entry)
        return AppRow(entry: entry, model: model, highlighted: model.wybranyWPrzegladaniu == id)
            .background(PozycjaNaLiscie(id: id))
    }

    /// Dzieli pozycje na rzędy po `kolumny`.
    private static func rzedy<T>(_ pozycje: [T], _ kolumny: Int) -> [[T]] {
        let k = max(1, kolumny)
        return stride(from: 0, to: pozycje.count, by: k).map { Array(pozycje[$0..<min($0 + k, pozycje.count)]) }
    }

    /// Puste miejsca w niepełnym ostatnim rzędzie — kolumny zostają tej samej szerokości.
    @ViewBuilder
    private static func wypelnienie(_ ile: Int) -> some View {
        if ile > 0 {
            ForEach(0..<ile, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
    }

    /// Wiersz w sekcjach u góry. Ten sam program jest też niżej na liście A–Z, więc
    /// ma własny identyfikator (z przedrostkiem sekcji) — inaczej dublowałby i miejsce
    /// przewijania, i podświetlenie.
    private func shortcutRow(_ entry: AppEntry, _ przedrostek: String) -> some View {
        let id = przedrostek + entry.id
        return AppRow(entry: entry, model: model, highlighted: model.wybranyWPrzegladaniu == id)
            .id("rzad-" + id)
            .background(PozycjaNaLiscie(id: id))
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
            sectionTitle(model.hasAppMatches || model.hasFileMatches ? "Najlepsze dopasowania" : "Brak dopasowań")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { idx, row in
                            if case .plik = row, idx == model.rows.firstIndex(where: {
                                if case .plik = $0 { return true } else { return false }
                            }) {
                                Text("Pliki i foldery — najpierw ostatnio otwierane")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 8).padding(.leading, 8)
                            }
                            resultRow(row, selected: idx == model.selectedIndex)
                                .id(row.id)
                        }
                        if bezZgodyNaPliki { wierszZgodyNaPliki }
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

    /// Wyszukiwanie plików włączone, ale Spotlight nie pokazuje Varcie Dokumentów, Biurka
    /// i Pobranych — bez tego wiersza wyniki były po prostu uboższe, bez wyjaśnienia.
    private var bezZgodyNaPliki: Bool {
        Settings.shared.szukajPlikow && WyszukiwaniePlikow.dostepPrzyStarcie == false
            && !WyszukiwaniePlikow.pelnyDostepPrzyStarcie
    }

    private var wierszZgodyNaPliki: some View {
        SymbolRow(symbol: "lock.open", title: "Szukaj też w Dokumentach, na Biurku i w Pobranych",
                  subtitle: "Wymaga zgody na Pliki i foldery — kliknij, aby ją nadać") {
            StartMenu.shared.hide()
            if WyszukiwaniePlikow.maDostep() == nil {
                WyszukiwaniePlikow.poprosODostep()      // macOS zapyta o każdy folder
            } else {
                openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")
            }
        }
        .padding(.top, 8)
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
        case .plik(let p):
            PlikRow(plik: p, highlighted: selected) { model.activate(row) }
        case .wZawartosci(let q):
            SymbolRow(symbol: "doc.text.magnifyingglass", title: "Szukaj w zawartości plików: „\(q)”",
                      subtitle: "Wyszukiwanie zaawansowane — w treści, jak grep",
                      highlighted: selected) { model.activate(row) }
        case .web(let q):
            SymbolRow(symbol: "globe", title: "Szukaj w internecie: „\(q)”",
                      highlighted: selected) { model.activate(row) }
        }
    }

    /// Te same polecenia co przycisk zasilania na pasku, plus ustawienia i zakończenie Varty.
    /// Przed każdym poleceniem menu Start się chowa.
    private static func menuZasilania() -> NSMenu {
        let m = Zasobnik.menuZasilania(przed: { StartMenu.shared.hide() })
        m.insertItem(ActionItem("Ustawienia Varty…", symbol: "gearshape") {
            StartMenu.shared.hide(); SettingsWindow.shared.show()
        }, at: 0)
        m.insertItem(.separator(), at: 1)
        m.addItem(.separator())
        m.addItem(ActionItem("Zakończ Vartę", symbol: "xmark.circle") { NSApp.terminate(nil) })
        m.addItem(ActionItem("Przywróć Dock i pasek menu, zakończ Vartę", symbol: "dock.rectangle") {
            Power.restoreBarsAndQuit()
        })
        return m
    }

    private var footer: some View {
        HStack {
            HoverBox {
                HStack(spacing: 8) {
                    AwatarKonta(rozmiar: 28)
                    Text(NSFullUserName()).font(.system(size: 13))
                }
                .padding(.horizontal, 8)
                .frame(height: 40)
            }
            .onTapGesture {
                StartMenu.shared.hide()
                openSettings("com.apple.Users-Groups-Settings.extension")
            }
            .help("Użytkownicy i grupy")
            Spacer()
            BarIconButton(systemName: "gearshape", help: "Ustawienia Varty") {
                StartMenu.shared.hide()
                SettingsWindow.shared.show()
            }
            PrzyciskZMenu(systemName: "power", help: "Zasilanie", menu: Self.menuZasilania)
        }
    }
}
