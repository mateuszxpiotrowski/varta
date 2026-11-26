import SwiftUI
import AppKit
import os

// MARK: - Wyszukiwanie zaawansowane: okno

final class ModelWyszukiwania: ObservableObject {
    @Published var opcje: OpcjeSzukania { didSet { zapisz() } }
    @Published var folder: URL { didSet { zapisz() } }
    @Published private(set) var wyniki: [WynikPliku] = []
    @Published private(set) var stat = Statystyka()
    @Published private(set) var trwa = false
    @Published private(set) var komunikat: String?
    /// Zmienia się przy każdym nowym szukaniu — widok przewija się wtedy na górę.
    @Published private(set) var numer = 0

    private var biezace: Przeszukiwanie?
    private static let kluczOpcji = "wyszukiwanieZaawansowane"
    private static let kluczFolderu = "wyszukiwanieZaawansowaneFolder"

    init() {
        let d = UserDefaults.standard
        var o = d.data(forKey: Self.kluczOpcji).flatMap { try? JSONDecoder().decode(OpcjeSzukania.self, from: $0) }
            ?? OpcjeSzukania()
        o.tekst = ""
        opcje = o
        // Domyślnie cały dysk (bez ukrytych). Folder domowy był domyślny w pierwszej
        // wersji — zapisany wtedy przechodzi na cały dysk; wybrany samemu inny zostaje.
        let zapisany = d.string(forKey: Self.kluczFolderu)
        let dom = FileManager.default.homeDirectoryForCurrentUser.path
        if d.integer(forKey: Self.kluczWersji) < 2, zapisany == nil || zapisany == dom {
            folder = Self.calyDysk
        } else {
            folder = zapisany.map { URL(fileURLWithPath: $0) } ?? Self.calyDysk
        }
        d.set(2, forKey: Self.kluczWersji)
    }

    static let calyDysk = URL(fileURLWithPath: "/")
    private static let kluczWersji = "wyszukiwanieZaawansowaneWersja"

    private func zapisz() {
        var o = opcje
        o.tekst = ""                                    // samo zapytanie nie przechodzi na następny raz
        if let d = try? JSONEncoder().encode(o) { UserDefaults.standard.set(d, forKey: Self.kluczOpcji) }
        UserDefaults.standard.set(folder.path, forKey: Self.kluczFolderu)
    }

    func szukaj() {
        zatrzymaj()
        komunikat = nil
        let d: Dopasowanie
        do {
            d = try Dopasowanie(opcje)
        } catch BladSzukania.zleWyrazenie(let opis) {
            komunikat = "Błędne wyrażenie regularne: \(opis)"
            return
        } catch {
            wyniki = []
            stat = Statystyka()
            return
        }
        wyniki = []
        stat = Statystyka()
        trwa = true
        numer += 1
        let p = Przeszukiwanie()
        biezace = p
        p.start(folder: folder, opcje: opcje, dopasowanie: d, porcja: { [weak self] nowe, s in
            guard let self, self.biezace === p else { return }
            if !nowe.isEmpty { self.wyniki += nowe }
            self.stat = s
        }, koniec: { [weak self] s, powod in
            guard let self, self.biezace === p else { return }
            self.stat = s
            self.trwa = false
            self.biezace = nil
            switch powod {
            case .limit: self.komunikat = "Zatrzymano po \(Przeszukiwanie.maksTrafien) trafieniach — zawęź tekst, folder albo maskę plików."
            case .przerwane: self.komunikat = "Przerwano."
            case .gotowe: if s.trafienia == 0 { self.komunikat = "Nic nie znaleziono." }
            }
        })
    }

    func zatrzymaj() {
        biezace?.anuluj()
        biezace = nil
        trwa = false
    }
}

/// Diagnostyka bez klikania: rozgłoszenie `pl.mateusz.varta.test.grep` z „folder|tekst"
/// w `object` przeszukuje w procesie Varty (z jej zgodami i zapisanymi opcjami)
/// i zapisuje wynik w dzienniku. Tylko odczyt.
enum DiagnostykaWyszukiwania {
    private static let dziennik = Logger(subsystem: "pl.mateusz.varta", category: "grep")

    static func zainstaluj() {
        DistributedNotificationCenter.default().addObserver(
            forName: .init("pl.mateusz.varta.test.grep"), object: nil, queue: .main
        ) { n in
            guard let s = n.object as? String, let kreska = s.firstIndex(of: "|") else { return }
            var o = OknoWyszukiwania.shared.model.opcje
            o.tekst = String(s[s.index(after: kreska)...])
            let folder = URL(fileURLWithPath: String(s[..<kreska]))
            guard let d = try? Dopasowanie(o) else { dziennik.notice("test: złe zapytanie"); return }
            var pliki: [String] = []
            dziennik.notice("test start: \(folder.path, privacy: .public) „\(o.tekst, privacy: .public)” ocr=\(o.ocrSkanow) dok=\(o.dokumenty) maxMB=\(o.maxMB)")
            Przeszukiwanie().start(folder: folder, opcje: o, dopasowanie: d, porcja: { w, s in
                pliki += w.map(\.url.path)
                if !w.isEmpty { dziennik.notice("test porcja: \(w.map(\.url.lastPathComponent).joined(separator: " | "), privacy: .public) [przejrzane \(s.przejrzane), OCR \(s.rozpoznane)]") }
            }, koniec: { s, p in
                dziennik.notice("test koniec (\(String(describing: p), privacy: .public)): plików \(s.przejrzane), trafień \(s.trafienia) w \(s.plikiZTrafieniami), OCR \(s.rozpoznane), \(String(format: "%.1f", s.czas), privacy: .public) s")
            })
        }
    }
}

/// Okno otwierane z menu Start — jedno, wraca z poprzednimi opcjami i folderem.
final class OknoWyszukiwania {
    static let shared = OknoWyszukiwania()
    let model = ModelWyszukiwania()
    private var okno: NSWindow?

    func pokaz(tekst: String? = nil) {
        if okno == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 640),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Wyszukiwanie zaawansowane"
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 640, height: 420)
            w.contentView = NSHostingView(rootView: WidokWyszukiwania(model: model))
            w.setFrameAutosaveName("VartaWyszukiwanieZaawansowane")
            if !w.setFrameUsingName("VartaWyszukiwanieZaawansowane") { w.center() }
            okno = w
        }
        // Aplikacja jest typu .accessory — bez aktywacji okno nie dostałoby klawiatury.
        NSApp.activate(ignoringOtherApps: true)
        okno?.makeKeyAndOrderFront(nil)
        if let tekst, !tekst.trimmingCharacters(in: .whitespaces).isEmpty {
            model.opcje.tekst = tekst.trimmingCharacters(in: .whitespaces)
            model.szukaj()
        }
    }
}

struct WidokWyszukiwania: View {
    @ObservedObject var model: ModelWyszukiwania
    @FocusState private var fokus: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                pasekSzukania
                pasekFolderu
                pasekOpcji
            }
            .padding(14)
            Divider()
            pasekStanu
            Divider()
            wynikiLista
        }
        .frame(minWidth: 640, minHeight: 420)
        .onAppear { fokus = true }
    }

    private var pasekSzukania: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass").foregroundStyle(.secondary)
                TextField(model.opcje.regex ? "Wyrażenie regularne, np. func\\s+\\w+" : "Szukany tekst w treści plików",
                          text: $model.opcje.tekst)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, design: model.opcje.regex ? .monospaced : .default))
                    .focused($fokus)
                    .onSubmit { model.szukaj() }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)))
            if model.trwa {
                Button("Zatrzymaj") { model.zatrzymaj() }.keyboardShortcut(.cancelAction)
            } else {
                Button("Szukaj") { model.szukaj() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.opcje.tekst.isEmpty)
            }
        }
    }

    private var pasekFolderu: some View {
        HStack(spacing: 8) {
            Text("W folderze").foregroundStyle(.secondary)
            Image(nsImage: NSWorkspace.shared.icon(forFile: model.folder.path))
                .resizable().frame(width: 16, height: 16)
            Text(model.folder.path == "/" ? "Cały dysk (\(FileManager.default.displayName(atPath: "/")))"
                                          : skrocona(model.folder.path))
                .lineLimit(1).truncationMode(.head)
            Menu("Zmień") {
                Button("Cały dysk (\(FileManager.default.displayName(atPath: "/")))") {
                    model.folder = ModelWyszukiwania.calyDysk
                }
                Divider()
                ForEach(ZnaneMiejsca.wszystkie, id: \.url) { m in
                    Button(FileManager.default.displayName(atPath: m.url.path)) { model.folder = m.url }
                }
                Divider()
                Button("Wybierz folder…", action: wybierzFolder)
            }
            .fixedSize()
            Spacer()
            Text("Pliki:").foregroundStyle(.secondary)
            TextField("wszystkie (np. *.swift, *.txt)", text: $model.opcje.maska)
                .textFieldStyle(.roundedBorder)
                .frame(width: 200)
                .onSubmit { model.szukaj() }
        }
        .font(.system(size: 12))
    }

    private var pasekOpcji: some View {
        HStack(spacing: 14) {
            Picker("", selection: $model.opcje.zakres) {
                Text("Dokumenty").tag(ZakresPlikow.dokumenty)
                Text("Wszystkie pliki").tag(ZakresPlikow.wszystko)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(model.opcje.zakres == .dokumenty
                  ? "PDF, Word, RTF, ODT, TXT, MD, CSV, poczta i skany — bez kodu programów, folderów projektów (z .git) i aplikacji"
                  : "Wszystkie pliki tekstowe, także kod źródłowy i pliki aplikacji — jak grep")
            Toggle("Wielkość liter", isOn: $model.opcje.wielkoscLiter)
                .help("Rozróżniaj wielkie i małe litery (jak grep bez -i)")
            Toggle("Całe wyrazy", isOn: $model.opcje.caleWyrazy)
                .help("Tylko całe wyrazy (jak grep -w)")
            Toggle("Wyrażenie regularne", isOn: $model.opcje.regex)
                .help("Składnia jak w grep -E: . * + ? [ ] ( ) | ^ $ \\b \\d \\w")
            Toggle("Bez polskich znaków", isOn: $model.opcje.bezPolskichZnakow)
                .help("„zrodlo” znajdzie też „źródło”")
            Toggle("PDF i Word", isOn: $model.opcje.dokumenty)
                .help("Szukaj też w treści PDF, DOCX, DOC, RTF i ODT (wolniej)")
            Toggle("Skany (OCR)", isOn: $model.opcje.ocrSkanow)
                .disabled(!model.opcje.dokumenty)
                .help("PDF-y bez tekstu (zeskanowane) — tekst rozpoznawany ze stron, raz na plik, potem z pamięci")
            Toggle("Zdjęcia (OCR)", isOn: $model.opcje.ocrObrazow)
                .help("Tekst ze zdjęć i zrzutów ekranu (PNG, JPG, HEIC…) — pierwsze szukanie potrwa dłużej")
            Toggle("Ukryte", isOn: $model.opcje.ukryte)
                .help("Także ukryte pliki i foldery (zaczynające się od kropki)")
            Spacer()
            Menu("Więcej") {
                Text("Pomijane foldery: \(model.opcje.pomijane)")
                Button("Zmień pomijane foldery…", action: zmienPomijane)
                Divider()
                Button("Wyczyść pamięć rozpoznanego tekstu (\(ByteCountFormatter.string(fromByteCount: Int64(OCR.rozmiarPamieci()), countStyle: .file)))") {
                    OCR.wyczyscPamiec()
                }
                Divider()
                Picker("Pomijaj pliki większe niż", selection: $model.opcje.maxMB) {
                    Text("1 MB").tag(1.0)
                    Text("10 MB").tag(10.0)
                    Text("50 MB").tag(50.0)
                    Text("200 MB").tag(200.0)
                }
            }
            .fixedSize()
        }
        .toggleStyle(.checkbox)
        .font(.system(size: 12))
    }

    private var pasekStanu: some View {
        HStack(spacing: 8) {
            if model.trwa { ProgressView().controlSize(.small) }
            Text(opisStanu).font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            if let k = model.komunikat {
                Text(k).font(.system(size: 11.5)).foregroundStyle(k.hasPrefix("Błędne") ? .red : .secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
    }

    private var opisStanu: String {
        let s = model.stat
        guard s.przejrzane > 0 || model.trwa else { return "Wpisz tekst i naciśnij Enter" }
        var t = "Przejrzano \(s.przejrzane) plików · \(s.trafienia) trafień w \(s.plikiZTrafieniami) plikach"
        if s.pominiete > 0 { t += " · pominięto \(s.pominiete) za dużych" }
        if s.rozpoznane > 0 { t += " · rozpoznano tekst w \(s.rozpoznane) skanach (następnym razem od razu)" }
        t += String(format: " · %.1f s", s.czas)
        return t
    }

    private var wynikiLista: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Color.clear.frame(height: 0).id("gora")
                    ForEach(model.wyniki) { plik in
                        Section {
                            ForEach(plik.trafienia) { t in
                                WierszTrafienia(trafienie: t, plik: plik)
                            }
                        } header: {
                            NaglowekPliku(plik: plik)
                        }
                    }
                }
                .padding(.bottom, 10)
            }
            .onChange(of: model.numer) { _ in proxy.scrollTo("gora", anchor: .top) }
        }
    }

    private func skrocona(_ sciezka: String) -> String {
        let dom = FileManager.default.homeDirectoryForCurrentUser.path
        return sciezka.hasPrefix(dom) ? "~" + sciezka.dropFirst(dom.count) : sciezka
    }

    private func wybierzFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.directoryURL = model.folder
        p.prompt = "Szukaj tutaj"
        if p.runModal() == .OK, let u = p.url { model.folder = u }
    }

    private func zmienPomijane() {
        let a = NSAlert()
        a.messageText = "Pomijane foldery"
        a.informativeText = "Nazwy folderów oddzielone przecinkami — ich zawartość nie będzie przeszukiwana."
        let pole = NSTextField(string: model.opcje.pomijane)
        pole.frame = NSRect(x: 0, y: 0, width: 360, height: 24)
        a.accessoryView = pole
        a.addButton(withTitle: "Zapisz")
        a.addButton(withTitle: "Anuluj")
        if a.runModal() == .alertFirstButtonReturn { model.opcje.pomijane = pole.stringValue }
    }
}

/// Nagłówek grupy: plik, jego folder i liczba trafień. Klik otwiera plik.
struct NaglowekPliku: View {
    let plik: WynikPliku

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: plik.url.path))
                .resizable().frame(width: 18, height: 18)
            Text(plik.url.lastPathComponent).font(.system(size: 12.5, weight: .semibold))
            Text(folder).font(.system(size: 11)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.head)
            Spacer()
            Text("\(plik.trafienia.count)\(plik.trafienia.count >= Silnik.maksTrafienNaPlik ? "+" : "")")
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(plik.url) }
        .contextMenu { MenuPliku(url: plik.url, wiersz: nil) }
        .help(plik.url.path)
    }

    private var folder: String {
        let dom = FileManager.default.homeDirectoryForCurrentUser.path
        let f = plik.url.deletingLastPathComponent().path
        return f.hasPrefix(dom) ? "~" + f.dropFirst(dom.count) : f
    }
}

/// Wiersz z trafieniem: numer wiersza i tekst z podświetlonym dopasowaniem.
struct WierszTrafienia: View {
    let trafienie: Trafienie
    let plik: WynikPliku
    @State private var najechany = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(trafienie.wiersz)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 54, alignment: .trailing)
            Text(podswietlony)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2.5)
        .background(najechany ? Color.primary.opacity(0.06) : .clear)
        .contentShape(Rectangle())
        .onHover { najechany = $0 }
        .onTapGesture(count: 2) { Otwieranie.otworz(plik.url, wiersz: plik.dokument ? nil : trafienie.wiersz) }
        .contextMenu { MenuPliku(url: plik.url, wiersz: trafienie) }
    }

    private var podswietlony: AttributedString {
        var a = AttributedString(trafienie.tekst.replacingOccurrences(of: "\t", with: "    "))
        // Tabulatory zamienione na 4 spacje — pozycje trafień przesuwają się o 3 na każdy
        // tabulator przed nimi.
        let znaki = Array(trafienie.tekst)
        func przesun(_ i: Int) -> Int { i + znaki.prefix(i).filter { $0 == "\t" }.count * 3 }
        let n = a.characters.count
        for r in trafienie.zakresy {
            let od = min(przesun(r.lowerBound), n), doZ = min(przesun(r.upperBound), n)
            guard od < doZ else { continue }
            let p = a.characters.index(a.startIndex, offsetBy: od)
            let k = a.characters.index(a.startIndex, offsetBy: doZ)
            a[p..<k].backgroundColor = Color.yellow.opacity(0.45)
            a[p..<k].font = .system(size: 12, weight: .bold, design: .monospaced)
        }
        return a
    }
}

struct MenuPliku: View {
    let url: URL
    let wiersz: Trafienie?

    var body: some View {
        Button("Otwórz") { Otwieranie.otworz(url, wiersz: wiersz?.wiersz) }
        Button("Pokaż w Finderze") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Divider()
        Button("Kopiuj ścieżkę") { Otwieranie.kopiuj(url.path) }
        if let w = wiersz {
            Button("Kopiuj ścieżkę z numerem wiersza") { Otwieranie.kopiuj("\(url.path):\(w.wiersz)") }
            Button("Kopiuj wiersz") { Otwieranie.kopiuj(w.tekst) }
        }
    }
}

/// Otwieranie pliku — w edytorze kodu od razu na właściwym wierszu, jeśli jest
/// zainstalowany (VS Code, Cursor, Zed, Sublime, BBEdit); inaczej domyślną aplikacją.
enum Otwieranie {
    private static let edytory: [(id: String, argumenty: (String, Int) -> [String])] = [
        ("com.microsoft.VSCode", { ["--goto", "\($0):\($1)"] }),
        ("com.todesktop.230313mzl4w4u92", { ["--goto", "\($0):\($1)"] }),       // Cursor
        ("dev.zed.Zed", { ["\($0):\($1)"] }),
        ("com.sublimetext.4", { ["\($0):\($1)"] }),
        ("com.barebones.bbedit", { ["+\($1)", $0] }),
    ]

    /// Pliki, które edytor kodu otworzy sensownie — reszta (obrazy, PDF…) domyślną aplikacją.
    private static let tekstowe: Set<String> = [
        "swift", "m", "h", "c", "cpp", "hpp", "cs", "java", "kt", "go", "rs", "py", "rb", "php", "js", "jsx",
        "ts", "tsx", "vue", "svelte", "css", "scss", "html", "xml", "json", "yaml", "yml", "toml", "ini",
        "md", "txt", "sh", "zsh", "bash", "sql", "log", "csv", "env", "conf", "plist", "gradle", "lua", "r",
    ]

    static func otworz(_ url: URL, wiersz: Int?) {
        if let wiersz, tekstowe.contains(url.pathExtension.lowercased()) || url.pathExtension.isEmpty {
            for e in edytory {
                guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: e.id) else { continue }
                let cli = Self.cli(app, e.id)
                if let cli {
                    let p = Process()
                    p.executableURL = cli
                    p.arguments = e.argumenty(url.path, wiersz)
                    if (try? p.run()) != nil { return }
                }
            }
        }
        NSWorkspace.shared.open(url)
    }

    /// Narzędzie wiersza poleceń zaszyte w pakiecie edytora.
    private static func cli(_ app: URL, _ id: String) -> URL? {
        let kandydaci: [String]
        switch id {
        case "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92":
            kandydaci = ["Contents/Resources/app/bin/code", "Contents/Resources/app/bin/cursor"]
        case "dev.zed.Zed": kandydaci = ["Contents/MacOS/cli"]
        case "com.sublimetext.4": kandydaci = ["Contents/SharedSupport/bin/subl"]
        case "com.barebones.bbedit": kandydaci = ["Contents/Helpers/bbedit_tool"]
        default: kandydaci = []
        }
        return kandydaci.map { app.appendingPathComponent($0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func kopiuj(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
