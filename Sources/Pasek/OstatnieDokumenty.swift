import AppKit
import CoreServices
import UniformTypeIdentifiers

// MARK: - Ostatnie dokumenty w menu prawego kliku na pasku
//
// Jak listy szybkiego dostępu w Windows i „Ostatnie" w menu ikony Docka. Źródła:
// 1. lista systemowa aplikacji (ListaOstatnich.swift) — dokładnie to, co pokazuje Dock;
//    leży w chronionym folderze, więc wymaga Pełnego dostępu do dysku;
// 2. bez tej zgody — Spotlight: ostatnio otwierane pliki typów, które aplikacja
//    obsługuje i które domyślnie otwierają się właśnie w niej.
//
// Bez Pełnego dostępu żaden plik nie jest tu dotykany — ani sprawdzany, czy istnieje, ani
// pytany o typ czy ikonę. Wszystko bierzemy z indeksu Spotlight: dotknięcie pliku
// w Dokumentach czy na Biurku wywołałoby pytanie macOS o dostęp do tego folderu, i to
// po samym najechaniu na ikonę na pasku (ta sama reguła co w Pliki.swift).

/// Dokument z listy. Typ z indeksu Spotlight albo z rozszerzenia — z niego ikona,
/// bez czytania pliku.
struct OstatniDokument: Hashable {
    let url: URL
    let typ: UTType?

    var ikona: NSImage {
        let i = NSWorkspace.shared.icon(for: typ ?? UTType(filenameExtension: url.pathExtension) ?? .data)
        i.size = NSSize(width: 16, height: 16)
        return i
    }
}

/// Lista jednej aplikacji. Przycisk na pasku obserwuje tylko swoją — wczytanie listy jednej
/// aplikacji przerysowuje jeden przycisk, nie cały pasek.
final class ListaDokumentow: ObservableObject {
    @Published fileprivate(set) var pliki: [OstatniDokument] = []
    fileprivate var odswiezona: Date?

    /// Dla pozycji paska bez pakietu aplikacji — nigdy niezmieniana.
    static let pusta = ListaDokumentow()
}

final class OstatnieDokumenty {
    static let shared = OstatnieDokumenty()
    /// Tyle dokumentów pokazuje menu.
    static let ile = 8

    /// Po ścieżce pakietu aplikacji. Tylko z głównego wątku.
    private var listy: [String: ListaDokumentow] = [:]
    private let kolejka = DispatchQueue(label: "pl.mateusz.varta.ostatnie", qos: .userInitiated)

    func lista(_ app: URL) -> ListaDokumentow {
        if let l = listy[app.path] { return l }
        let l = ListaDokumentow()
        listy[app.path] = l
        return l
    }

    /// Wołane po chwili najechania na ikonę: zanim padnie prawy klik, lista zwykle już jest.
    /// Czytanie trwa (Spotlight, rozwiązywanie zakładek), więc w tle i nie częściej niż co 20 s.
    func odswiez(_ app: URL) {
        let l = lista(app)
        if let t = l.odswiezona, Date().timeIntervalSince(t) < 20 { return }
        l.odswiezona = Date()
        kolejka.async {
            let pliki = Self.wczytaj(app)
            DispatchQueue.main.async {
                if l.pliki != pliki { l.pliki = pliki }
            }
        }
    }

    static func otworz(_ plik: URL, w app: URL) {
        NSWorkspace.shared.open([plik], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func wczytaj(_ app: URL) -> [OstatniDokument] {
        zListySystemu(app) ?? zeSpotlight(app)
    }

    // MARK: Lista systemowa

    private static let folderList = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments")

    /// `nil` bez Pełnego dostępu do dysku — wtedy zostaje Spotlight. Rozwiązanie zakładki
    /// i sprawdzenie, czy plik istnieje, dotyka plików w chronionych folderach; z Pełnym
    /// dostępem to nic nie kosztuje, bez niego kończyłoby się pytaniami o dostęp.
    /// Folder czytelny, a pliku aplikacji brak: nic jeszcze w niej nie otwierano.
    static func zListySystemu(_ app: URL) -> [OstatniDokument]? {
        guard WyszukiwaniePlikow.maPelnyDostep(),
              (try? FileManager.default.contentsOfDirectory(atPath: folderList.path)) != nil else { return nil }
        guard let id = Bundle(url: app)?.bundleIdentifier else { return [] }
        for nazwa in ListaOstatnich.nazwyPlikow(identyfikator: id) {
            guard let dane = try? Data(contentsOf: folderList.appendingPathComponent(nazwa)) else { continue }
            var wynik: [OstatniDokument] = []
            for zakladka in ListaOstatnich.zakladki(z: dane) {
                var nieaktualna = false
                guard let u = try? URL(resolvingBookmarkData: zakladka, options: [.withoutUI, .withoutMounting],
                                       relativeTo: nil, bookmarkDataIsStale: &nieaktualna),
                      u.isFileURL, !wKoszu(u.path), FileManager.default.fileExists(atPath: u.path),
                      !wynik.contains(where: { $0.url == u }) else { continue }
                wynik.append(OstatniDokument(url: u, typ: UTType(filenameExtension: u.pathExtension)))
                if wynik.count == ile { break }
            }
            return wynik
        }
        return []
    }

    private static func wKoszu(_ sciezka: String) -> Bool { sciezka.contains("/.Trash/") }

    // MARK: Spotlight

    /// Typy tak ogólne, że pasowałby do nich prawie każdy plik na dysku.
    private static let zbytOgolne: Set<String> = ["public.item", "public.data", "public.content",
                                                  "public.folder", "public.directory", "public.composite-content",
                                                  "public.archive", "com.apple.package"]

    /// Typy dokumentów, które aplikacja deklaruje w Info.plist.
    static func deklarowaneTypy(_ app: URL) -> [String] {
        guard let typy = Bundle(url: app)?.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]] else { return [] }
        var wynik: [String] = []
        for t in typy {
            var id = t["LSItemContentTypes"] as? [String] ?? []
            id += (t["CFBundleTypeExtensions"] as? [String] ?? []).compactMap { UTType(filenameExtension: $0)?.identifier }
            for x in id where !zbytOgolne.contains(x) && !wynik.contains(x) { wynik.append(x) }
        }
        return Array(wynik.prefix(40))
    }

    static func zeSpotlight(_ app: URL) -> [OstatniDokument] {
        let typy = deklarowaneTypy(app)
        guard !typy.isEmpty else { return [] }
        let warunek = typy.map { "kMDItemContentTypeTree == \"\($0)\"" }.joined(separator: " || ")
        let tekst = "kMDItemLastUsedDate >= $time.today(-60) && (\(warunek))"
        // Sortuje sam Spotlight, bez limitu wyników: limit obcinał wyniki PRZED
        // sortowaniem, więc przy tysiącu zrzutów ekranu czy PDF-ów z ostatnich tygodni
        // do listy trafiała przypadkowa trzysetka, często bez pliku sprzed minuty.
        let sortowanie = [kMDItemLastUsedDate] as CFArray
        guard let q = MDQueryCreate(kCFAllocatorDefault, tekst as CFString, nil, sortowanie),
              MDQueryExecute(q, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        // Tylko pliki, które domyślnie otwierają się w tej aplikacji — inaczej Safari
        // pokazywałby każdy ostatnio otwierany PDF, a edytor kodu każdy plik tekstowy.
        // Domyślna aplikacja według TYPU z indeksu, nie pliku: pytanie o plik czytałoby go.
        // (Plik z ustawionym ręcznie „Otwórz za pomocą" może przez to trafić nie tam.)
        let cel = app.resolvingSymlinksInPath().path
        var otwieraTutaj: [String: Bool] = [:]
        var wynik: [OstatniDokument] = []
        // Rosnąco po dacie — najnowsze na końcu.
        for i in stride(from: MDQueryGetResultCount(q) - 1, through: 0, by: -1) {
            guard let surowy = MDQueryGetResultAtIndex(q, i) else { continue }
            let element = Unmanaged<MDItem>.fromOpaque(surowy).takeUnretainedValue()
            guard let sciezka = MDItemCopyAttribute(element, kMDItemPath) as? String,
                  let typId = MDItemCopyAttribute(element, kMDItemContentType) as? String,
                  !wKoszu(sciezka) else { continue }
            let typ = UTType(typId)
            // Bez pakietów aplikacji: otwarcie programu „otwiera się" w nim samym, więc Podgląd
            // pokazywał na swojej liście samego siebie.
            if typ?.conforms(to: .application) == true || sciezka.hasSuffix(".app") { continue }
            let tutaj = otwieraTutaj[typId] ?? {
                let t = typ.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }?
                    .resolvingSymlinksInPath().path == cel
                otwieraTutaj[typId] = t
                return t
            }()
            guard tutaj else { continue }
            wynik.append(OstatniDokument(url: URL(fileURLWithPath: sciezka), typ: typ))
            if wynik.count == ile { break }
        }
        return wynik
    }
}
