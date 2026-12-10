import AppKit
import UniformTypeIdentifiers
import os

private let dziennikPlikow = Logger(subsystem: "pl.mateusz.varta", category: "pliki")

// MARK: - Wyszukiwanie plików i folderów w menu Start

/// Plik albo folder w wynikach wyszukiwania.
struct PlikWynik: Identifiable, Hashable {
    let url: URL
    let nazwa: String
    let folder: Bool
    /// Identyfikator typu (UTI) z indeksu — ikona bez czytania samego pliku.
    let typ: String?
    /// Kiedy ostatnio otwarty (z indeksu Spotlight); `nil` — nigdy przez Findera ani `open`.
    let ostatnio: Date?
    /// Jedno z podstawowych miejsc (Dokumenty, Biurko…) — zawsze na górze, z własną ikoną.
    var miejsce = false
    var id: String { url.path }

    var klucz: String { normalize(nazwa) }
}

/// Podstawowe miejsca w katalogu domowym, rozpoznawane po polskiej i angielskiej nazwie
/// oraz po potocznych („pulpit" — w polskim macOS ten folder nazywa się „Biurko").
/// Nie zależą od Spotlight ani od zgód: adres znamy z góry.
enum ZnaneMiejsca {
    struct Miejsce {
        let url: URL
        let nazwy: [String]
    }

    static let wszystkie: [Miejsce] = {
        let fm = FileManager.default
        func katalog(_ d: FileManager.SearchPathDirectory) -> URL? { fm.urls(for: d, in: .userDomainMask).first }
        var out: [Miejsce] = []
        func dodaj(_ url: URL?, _ nazwy: [String]) {
            guard let url, fm.fileExists(atPath: url.path) else { return }
            out.append(Miejsce(url: url, nazwy: ([fm.displayName(atPath: url.path)] + nazwy).map(normalize)))
        }
        dodaj(katalog(.desktopDirectory), ["biurko", "pulpit", "desktop"])
        dodaj(katalog(.documentDirectory), ["dokumenty", "documents", "moje dokumenty"])
        dodaj(katalog(.downloadsDirectory), ["pobrane", "downloads", "pobieranie"])
        dodaj(katalog(.picturesDirectory), ["obrazki", "zdjęcia", "obrazy", "pictures"])
        dodaj(katalog(.moviesDirectory), ["filmy", "wideo", "movies", "video"])
        dodaj(katalog(.musicDirectory), ["muzyka", "music"])
        dodaj(fm.homeDirectoryForCurrentUser, ["katalog domowy", "folder domowy", "dom", "home", NSUserName()])
        dodaj(URL(fileURLWithPath: "/Applications"), ["aplikacje", "programy", "applications"])
        dodaj(fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"),
              ["icloud drive", "icloud", "chmura"])
        return out
    }()

    /// Pasuje, gdy tekst jest początkiem którejś nazwy albo początkiem słowa w niej
    /// („dok", „pul", „moje dok"), a od dwóch liter — także jej dowolnym fragmentem.
    static func pasujace(_ slowa: [String]) -> [PlikWynik] {
        let tekst = slowa.joined(separator: " ")
        guard !tekst.isEmpty else { return [] }
        func ocena(_ m: Miejsce) -> Int {
            m.nazwy.map { n -> Int in
                if n.hasPrefix(tekst) { return 3 }
                if n.split(separator: " ").contains(where: { $0.hasPrefix(tekst) }) { return 2 }
                if tekst.count >= 2 && n.contains(tekst) { return 1 }
                return 0
            }.max() ?? 0
        }
        return wszystkie.map { ($0, ocena($0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { m, _ in
            PlikWynik(url: m.url, nazwa: FileManager.default.displayName(atPath: m.url.path), folder: true,
                      typ: UTType.folder.identifier, ostatnio: nil, miejsce: true)
        }
    }
}

/// Dwa źródła, w kolejności, o którą prosi użytkownik — najpierw ostatnio otwierane:
///
/// 1. **Ostatnio otwierane** (90 dni) trzymane w pamięci i przeszukiwane od razu przy
///    każdej literze — wynik jest natychmiast, zanim Spotlight cokolwiek odpowie.
/// 2. **Cały katalog domowy** przez Spotlight — po krótkiej przerwie w pisaniu,
///    dokłada resztę pasujących plików pod ostatnio otwieranymi.
///
/// Oba to indeks Spotlight, więc Varta nie skanuje dysku i nie czyta plików
/// (ikona idzie z typu, nie z pliku — bez pytań o zgodę na Dokumenty czy Biurko).
final class WyszukiwaniePlikow {
    static let shared = WyszukiwaniePlikow()

    /// Okno „ostatnio otwierane".
    static let dniOstatnich = 90.0
    private static let limitWynikow = 12

    private let kolejka: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()

    // Stan — tylko na głównym wątku.
    private var ostatnie: [PlikWynik] = []
    private var odswiezoneOstatnie: Date?
    private var zapytanieOstatnich: NSMetadataQuery?
    private var zapytania: [NSMetadataQuery] = []
    private var pokolenie = 0
    private var zwloka: DispatchWorkItem?

    // MARK: Zgoda na foldery

    /// Spotlight nie pokazuje aplikacji plików z Dokumentów, Biurka i Pobranych, dopóki
    /// nie dostanie ona zgody na te foldery — bez tego „dok" nie znajdowało nawet
    /// samego folderu Dokumenty. macOS pyta o zgodę przy pierwszym zajrzeniu do folderu,
    /// więc zaglądamy do każdego raz, w tle (pytanie czeka na odpowiedź).
    static let kluczZapytano = "zapytanoOFoldery"
    static let chronione: [FileManager.SearchPathDirectory] = [.documentDirectory, .desktopDirectory, .downloadsDirectory]

    static func poprosODostep() {
        DispatchQueue.global(qos: .utility).async {
            for d in chronione {
                guard let u = FileManager.default.urls(for: d, in: .userDomainMask).first else { continue }
                _ = try? FileManager.default.contentsOfDirectory(atPath: u.path)
            }
            UserDefaults.standard.set(true, forKey: kluczZapytano)
            let jest = maDostep() == true          // też w tle — czyta chronione foldery
            DispatchQueue.main.async {
                // Spotlight sprawdza zgody aplikacji raz, przy jej starcie — nowa zgoda
                // zaczyna działać w wyszukiwaniu dopiero po ponownym uruchomieniu Varty.
                if jest && dostepPrzyStarcie == false {
                    dziennikPlikow.notice("nowa zgoda na foldery — Varta uruchamia się ponownie")
                    poNowejZgodzie?()
                }
            }
        }
    }

    /// Stan zgód w chwili startu Varty — tylko on liczy się dla Spotlight. Ustawiany
    /// w tle zaraz po starcie (`AppDelegate`); `nil`, dopóki sprawdzenie trwa — wtedy nic
    /// nie uznaje zgody za nową i nie uruchamia Varty ponownie.
    static var dostepPrzyStarcie: Bool?
    /// Co zrobić, gdy zgoda przyszła w trakcie działania — ustawia `AppDelegate` (restart).
    static var poNowejZgodzie: (() -> Void)?
    static var pelnyDostepPrzyStarcie = false

    /// Pełny dostęp do dysku (Ustawienia → Prywatność → Pełny dostęp do dysku): obejmuje
    /// wszystkie foldery naraz, także iCloud Drive i dyski zewnętrzne. Nie da się o niego
    /// poprosić oknem — użytkownik włącza go sam. Sprawdzamy, czy da się otworzyć plik,
    /// który bez niego jest zamknięty; samo sprawdzenie o nic nie pyta.
    static func maPelnyDostep() -> Bool {
        let plik = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path
        guard let h = FileHandle(forReadingAtPath: plik) else { return false }
        try? h.close()
        return true
    }

    /// `nil` — jeszcze nie pytano (sprawdzenie samo wywołałoby pytanie).
    static func maDostep() -> Bool? {
        guard UserDefaults.standard.bool(forKey: kluczZapytano) else { return nil }
        return chronione.allSatisfy { d in
            guard let u = FileManager.default.urls(for: d, in: .userDomainMask).first else { return true }
            return (try? FileManager.default.contentsOfDirectory(atPath: u.path)) != nil
        }
    }

    // MARK: Ostatnio otwierane

    /// Przy starcie i przy otwarciu menu Start — nie częściej niż co dwie minuty.
    func odswiezOstatnie() {
        if let t = odswiezoneOstatnie, Date().timeIntervalSince(t) < 120 { return }
        odswiezoneOstatnie = Date()
        guard let q = Self.noweZapytanie("kMDItemLastUsedDate >= $time.today(-\(Int(Self.dniOstatnich)))")
        else { return }
        zapytanieOstatnich = q
        uruchom(q) { [weak self] wyniki in
            self?.ostatnie = wyniki
            self?.zapytanieOstatnich = nil
        }
    }

    /// Plik otwarty z Varty od razu ląduje na górze — indeks Spotlight dowie się o tym
    /// dopiero za chwilę.
    func otwarto(_ p: PlikWynik) {
        ostatnie.removeAll { $0.url == p.url }
        ostatnie.insert(PlikWynik(url: p.url, nazwa: p.nazwa, folder: p.folder, typ: p.typ, ostatnio: Date()), at: 0)
    }

    // MARK: Szukanie

    /// Wołane przy każdej zmianie tekstu. `wynik` przychodzi na głównym wątku do dwóch
    /// razy: od razu (ostatnio otwierane) i po odpowiedzi Spotlight (pełna lista).
    func szukaj(_ tekst: String, wynik: @escaping ([PlikWynik]) -> Void) {
        pokolenie += 1
        let moje = pokolenie
        zwloka?.cancel()
        zapytania.forEach { $0.stop() }
        zapytania = []

        let slowa = Self.slowa(tekst)
        guard !slowa.isEmpty else { wynik([]); return }
        // Jedna litera pasuje do dziesiątek tysięcy plików — wtedy tylko ostatnio otwierane.
        let pelne = slowa.joined().count >= 2

        // Podstawowe miejsca zawsze na górze, potem reszta bez powtórzeń.
        let miejsca = ZnaneMiejsca.pasujace(slowa)
        let adresyMiejsc = Set(miejsca.map(\.url.standardizedFileURL))
        func zloz(_ reszta: [PlikWynik]) -> [PlikWynik] {
            Array((miejsca + reszta.filter { !adresyMiejsc.contains($0.url.standardizedFileURL) })
                .prefix(Self.limitWynikow))
        }

        let szybkie = Self.uloz(ostatnie.filter { Self.pasuje($0, slowa) }, slowa)
        wynik(zloz(szybkie))

        // Przerwa w pisaniu: zapytanie po każdej literze to marnowanie indeksu.
        guard pelne else { return }
        let praca = DispatchWorkItem { [weak self] in
            guard let self, moje == self.pokolenie else { return }
            guard let warunek = Self.warunekNazwy(tekst) else { return }
            // Osobno same foldery: przy krótkim tekście pasują tysiące plików, a z nich
            // bierzemy kilkaset ostatnio używanych — folder bez daty użycia by z nich wypadł.
            let zapytania = [warunek, warunek + " && kMDItemContentType == \"public.folder\""]
                .compactMap(Self.noweZapytanie)
            guard !zapytania.isEmpty else { return }
            self.zapytania = zapytania
            var zebrane: [PlikWynik] = []
            var zostalo = zapytania.count
            for q in zapytania {
                self.uruchom(q) { [weak self] znalezione in
                    guard let self, moje == self.pokolenie else { return }
                    zebrane += znalezione
                    zostalo -= 1
                    guard zostalo == 0 else { return }
                    self.zapytania = []
                    // Spotlight zna świeższą datę — ale plik otwarty przed chwilą z Varty
                    // ma ją już u nas, więc wygrywa nowsza z dwóch.
                    var poUrl: [URL: PlikWynik] = [:]
                    for p in szybkie + zebrane.filter({ Self.pasuje($0, slowa) }) {
                        if let b = poUrl[p.url], (b.ostatnio ?? .distantPast) >= (p.ostatnio ?? .distantPast) { continue }
                        poUrl[p.url] = p
                    }
                    wynik(zloz(Self.uloz(Array(poUrl.values), slowa)))
                }
            }
        }
        zwloka = praca
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: praca)
    }

    /// Kolejność: najpierw otwierane w ostatnich 90 dniach — od najświeższego; dalej
    /// reszta według dopasowania nazwy (cała nazwa, początek, początek słowa, środek).
    static func uloz(_ pliki: [PlikWynik], _ slowa: [String]) -> [PlikWynik] {
        let granica = Date().addingTimeInterval(-dniOstatnich * 86_400)
        func swiezy(_ p: PlikWynik) -> Bool { (p.ostatnio ?? .distantPast) >= granica }
        return pliki.sorted { a, b in
            let sa = swiezy(a), sb = swiezy(b)
            if sa != sb { return sa }
            if sa { return a.ostatnio! > b.ostatnio! }
            let da = dopasowanie(a, slowa), db = dopasowanie(b, slowa)
            if da != db { return da > db }
            if a.folder != b.folder { return a.folder }
            return a.nazwa.count < b.nazwa.count
        }
    }

    private static func dopasowanie(_ p: PlikWynik, _ slowa: [String]) -> Int {
        let n = p.klucz
        let bezRozszerzenia = normalize((p.nazwa as NSString).deletingPathExtension)
        let calosc = slowa.joined(separator: " ")
        if bezRozszerzenia == calosc || n == calosc { return 4 }
        if n.hasPrefix(calosc) { return 3 }
        if splitWords(p.nazwa).contains(where: { $0.hasPrefix(slowa[0]) }) { return 2 }
        return 1
    }

    static func slowa(_ tekst: String) -> [String] {
        normalize(tekst).split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    static func pasuje(_ p: PlikWynik, _ slowa: [String]) -> Bool {
        let n = p.klucz
        return slowa.allSatisfy { n.contains($0) }
    }

    // MARK: Spotlight

    /// Warunek na nazwę w języku zapytań Spotlight: każde słowo gdziekolwiek w nazwie,
    /// bez wielkości liter i znaków diakrytycznych (`cd`).
    ///
    /// Tekstem, a nie przez `NSPredicate(format:)`: NSMetadataQuery przerabia NSPredicate
    /// na ten sam tekst i przy części predykatów — np. złożonym z jednego warunku, czyli
    /// przy KAŻDYM jednowyrazowym zapytaniu — rzuca wyjątek, który zabijał Vartę.
    /// `NSPredicate(fromMetadataQueryString:)` przy złym tekście zwraca po prostu nil.
    ///
    /// Słowa tak, jak wpisane: „ł" to osobna litera, po naszej normalizacji („l")
    /// nie trafiłaby „Łodzi".
    static func warunekNazwy(_ tekst: String) -> String? {
        let slowa = tekst.lowercased().split(separator: " ").map(String.init)
        guard !slowa.isEmpty else { return nil }
        return slowa.map { "kMDItemDisplayName == \"*\(cytat($0))*\"cd" }.joined(separator: " && ")
    }

    /// Znaki specjalne języka zapytań poprzedzone „\" — „*" i „?" to tam symbole
    /// wieloznaczne, a cudzysłów zamykałby tekst.
    static func cytat(_ s: String) -> String {
        var o = ""
        for c in s {
            if "\\\"*?'".contains(c) { o.append("\\") }
            o.append(c)
        }
        return o
    }

    /// Aplikacje szuka już menu Start — tu tylko pliki i foldery.
    static func predykat(_ warunek: String) -> NSPredicate? {
        NSPredicate(fromMetadataQueryString: warunek + " && kMDItemContentType != \"com.apple.application-bundle\"")
    }

    private static func noweZapytanie(_ warunek: String) -> NSMetadataQuery? {
        guard let p = predykat(warunek) else {
            dziennikPlikow.error("Spotlight nie przyjął zapytania")
            return nil
        }
        let q = NSMetadataQuery()
        q.predicate = p
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        return q
    }

    /// Uruchamia zapytanie na własnej kolejce (wyniki przetwarzane poza głównym wątkiem)
    /// i oddaje je na głównym.
    private func uruchom(_ q: NSMetadataQuery, gotowe: @escaping ([PlikWynik]) -> Void) {
        q.operationQueue = kolejka
        final class Uchwyt { var obserwator: NSObjectProtocol? }
        let uchwyt = Uchwyt()
        uchwyt.obserwator = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering, object: q, queue: kolejka
        ) { _ in
            q.disableUpdates()
            dziennikPlikow.debug("Spotlight: \(q.resultCount) wyników")
            var out: [PlikWynik] = []
            for i in 0..<min(q.resultCount, 400) {
                guard let it = q.result(at: i) as? NSMetadataItem,
                      let p = Self.plik(it) else { continue }
                out.append(p)
            }
            q.stop()
            if let o = uchwyt.obserwator { NotificationCenter.default.removeObserver(o) }
            DispatchQueue.main.async { gotowe(out) }
        }
        kolejka.addOperation { q.start() }
    }

    /// Pomijamy to, czego użytkownik nie szuka: wnętrza bibliotek i pakietów, ukryte
    /// foldery, katalogi narzędzi programistycznych.
    private static let pomijane = ["/Library/", "/.Trash/", "/node_modules/", "/.git/", ".app/", "/DerivedData/"]
    /// iCloud Drive (także zsynchronizowane Biurko i Dokumenty oraz foldery aplikacji, jak
    /// Pages) leży w ~/Library/Mobile Documents — reguła „bez /Library/" wycinała go w całości.
    private static let iCloud = "/Library/Mobile Documents/"

    /// Czy wynik Spotlight pominąć. W iCloud Drive reguły stosujemy do ścieżki wewnątrz
    /// niego: kosz iCloud czy ukryte foldery nadal odpadają, zwykłe pliki — już nie.
    static func pominiety(_ sciezka: String) -> Bool {
        var s = sciezka
        if let r = s.range(of: iCloud) { s = "/" + s[r.upperBound...] }
        if pomijane.contains(where: { s.contains($0) }) { return true }
        return s.split(separator: "/").contains { $0.hasPrefix(".") }
    }

    private static func plik(_ it: NSMetadataItem) -> PlikWynik? {
        guard let sciezka = it.value(forAttribute: NSMetadataItemPathKey) as? String,
              !pominiety(sciezka) else { return nil }
        let typ = it.value(forAttribute: NSMetadataItemContentTypeKey) as? String
        let nazwa = it.value(forAttribute: NSMetadataItemDisplayNameKey) as? String
            ?? (sciezka as NSString).lastPathComponent
        return PlikWynik(url: URL(fileURLWithPath: sciezka), nazwa: nazwa,
                         folder: typ == UTType.folder.identifier, typ: typ,
                         ostatnio: it.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date)
    }

    // MARK: Ikony

    private var ikony: [String: NSImage] = [:]

    /// Ikona z typu, nie z pliku: czytanie pliku z Dokumentów czy Biurka kazałoby
    /// macOS pytać o zgodę na dostęp do tych folderów.
    func ikona(_ p: PlikWynik) -> NSImage {
        // Podstawowe miejsca mają własne ikony (Dokumenty, Pobrane…) — ikona samego
        // folderu, bez zaglądania do środka.
        if p.miejsce {
            if let i = ikony[p.url.path] { return i }
            let i = NSWorkspace.shared.icon(forFile: p.url.path)
            ikony[p.url.path] = i
            return i
        }
        let klucz = p.typ ?? (p.folder ? UTType.folder.identifier : UTType.data.identifier)
        if let i = ikony[klucz] { return i }
        let typ = UTType(klucz) ?? (p.folder ? .folder : .data)
        let i = NSWorkspace.shared.icon(for: typ)
        ikony[klucz] = i
        return i
    }
}
