import Foundation
import AppKit
import PDFKit
import Vision

// MARK: - Wyszukiwanie zaawansowane: silnik „jak grep"
//
// Przechodzi po plikach wybranego folderu i szuka tekstu w ich treści, wiersz po
// wierszu. Nie korzysta z indeksu Spotlight: znajduje to, co jest w pliku teraz,
// także w kodzie, logach i plikach, których Spotlight nie indeksuje.

struct OpcjeSzukania: Equatable {
    var tekst = ""
    /// Tekst jest wyrażeniem regularnym (składnia ICU, jak w `grep -E`).
    var regex = false
    /// Rozróżniaj wielkość liter (`grep` bez `-i`).
    var wielkoscLiter = false
    /// Tylko całe wyrazy (`grep -w`).
    var caleWyrazy = false
    /// „zrodlo" znajdzie „źródło" — polskie znaki bez znaczenia.
    var bezPolskichZnakow = true
    /// Maska nazw plików, np. „*.swift, *.txt" — pusta: wszystkie.
    var maska = ""
    /// Foldery pomijane w całości (nazwy, po przecinku).
    var pomijane = "node_modules, .git, Library, DerivedData, .build, build, Pods, .Trash"
    var ukryte = false
    /// Także treść PDF i dokumentów (Word, RTF, ODT) — wolniej.
    var dokumenty = true
    /// Skany (PDF bez warstwy tekstu) przez rozpoznawanie tekstu (OCR). Każdy skan
    /// rozpoznawany jest raz, potem tekst bierzemy z pamięci podręcznej.
    var ocrSkanow = true
    /// OCR także zdjęć i zrzutów ekranu (PNG, JPG, HEIC…) — pierwsze szukanie wolne.
    var ocrObrazow = false
    /// Większe pliki są pomijane.
    var maxMB = 10.0
    /// Domyślnie tylko dokumenty — bez kodu programów, folderów projektów i aplikacji.
    var zakres: ZakresPlikow = .dokumenty
}

/// Ręcznie, żeby zapis z poprzedniej wersji (bez nowych pól) dalej się wczytywał —
/// brakujące pole dostaje wartość domyślną zamiast unieważniać cały zapis.
extension OpcjeSzukania: Codable {
    enum CodingKeys: String, CodingKey {
        case tekst, regex, wielkoscLiter, caleWyrazy, bezPolskichZnakow, maska, pomijane, ukryte, dokumenty,
             maxMB, ocrSkanow, ocrObrazow, zakres
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = OpcjeSzukania()
        tekst = try c.decodeIfPresent(String.self, forKey: .tekst) ?? d.tekst
        regex = try c.decodeIfPresent(Bool.self, forKey: .regex) ?? d.regex
        wielkoscLiter = try c.decodeIfPresent(Bool.self, forKey: .wielkoscLiter) ?? d.wielkoscLiter
        caleWyrazy = try c.decodeIfPresent(Bool.self, forKey: .caleWyrazy) ?? d.caleWyrazy
        bezPolskichZnakow = try c.decodeIfPresent(Bool.self, forKey: .bezPolskichZnakow) ?? d.bezPolskichZnakow
        maska = try c.decodeIfPresent(String.self, forKey: .maska) ?? d.maska
        pomijane = try c.decodeIfPresent(String.self, forKey: .pomijane) ?? d.pomijane
        ukryte = try c.decodeIfPresent(Bool.self, forKey: .ukryte) ?? d.ukryte
        dokumenty = try c.decodeIfPresent(Bool.self, forKey: .dokumenty) ?? d.dokumenty
        maxMB = try c.decodeIfPresent(Double.self, forKey: .maxMB) ?? d.maxMB
        ocrSkanow = try c.decodeIfPresent(Bool.self, forKey: .ocrSkanow) ?? d.ocrSkanow
        ocrObrazow = try c.decodeIfPresent(Bool.self, forKey: .ocrObrazow) ?? d.ocrObrazow
        zakres = try c.decodeIfPresent(ZakresPlikow.self, forKey: .zakres) ?? d.zakres
    }
}

/// W czym szukać. „Dokumenty" to to, czego szuka zwykły użytkownik: pliki biurowe,
/// tekstowe, poczta, skany. „Wszystko" — jak prawdziwy grep, także kod źródłowy.
enum ZakresPlikow: String, Codable, CaseIterable {
    case dokumenty, wszystko
}

struct Trafienie: Identifiable, Hashable {
    let wiersz: Int
    /// Wiersz do pokazania (długi — przycięty wokół trafienia).
    let tekst: String
    /// Trafienia w `tekst`, w znakach (nie bajtach).
    let zakresy: [Range<Int>]
    var id: Int { wiersz }
}

struct WynikPliku: Identifiable {
    let url: URL
    let trafienia: [Trafienie]
    /// PDF albo dokument Word/RTF/ODT — numery wierszy liczone w wyciągniętym tekście.
    let dokument: Bool
    var id: URL { url }
}

struct Statystyka: Equatable {
    var przejrzane = 0
    var plikiZTrafieniami = 0
    var trafienia = 0
    var pominiete = 0
    /// Skany i obrazy rozpoznane tym razem (pierwszy raz — potem są w pamięci).
    var rozpoznane = 0
    var czas: TimeInterval = 0
}

enum BladSzukania: Error, Equatable {
    case pusty
    case zleWyrazenie(String)
}

/// Skompilowane dopasowanie: jedno wyrażenie regularne niezależnie od trybu.
struct Dopasowanie {
    let wyrazenie: NSRegularExpression
    let upraszczaj: Bool

    init(_ o: OpcjeSzukania) throws {
        let tekst = o.tekst
        guard !tekst.isEmpty else { throw BladSzukania.pusty }
        upraszczaj = o.bezPolskichZnakow
        let wzor = upraszczaj ? Self.uprosc(tekst) : tekst
        var cialo = o.regex ? wzor : NSRegularExpression.escapedPattern(for: wzor)
        if o.caleWyrazy { cialo = "\\b(?:" + cialo + ")\\b" }
        // ^ i $ jak w grep: początek i koniec każdego wiersza. Bez tego sprawdzenie „czy
        // w ogóle" na całym pliku widziało ^ tylko na początku pliku i odrzucało pliki,
        // w których pasował dopiero któryś dalszy wiersz.
        var opcje: NSRegularExpression.Options = [.anchorsMatchLines]
        if !o.wielkoscLiter { opcje.insert(.caseInsensitive) }
        do {
            wyrazenie = try NSRegularExpression(pattern: cialo, options: opcje)
        } catch {
            throw BladSzukania.zleWyrazenie(error.localizedDescription)
        }
    }

    /// Każdy znak osobno bez ogonków i kresek („ł" → „l"). Liczba znaków się nie
    /// zmienia, więc pozycje trafień przenoszą się 1:1 na oryginalny wiersz.
    static func uprosc(_ s: String) -> String {
        guard !s.utf8.allSatisfy({ $0 < 128 }) else { return s }
        return String(s.map { c -> Character in
            switch c {
            case "ł": return "l"
            case "Ł": return "L"
            default:
                let f = String(c).folding(options: .diacriticInsensitive, locale: nil)
                return f.count == 1 ? Character(f) : c
            }
        })
    }

    /// Szybka wersja `uprosc` dla całego tekstu naraz — liczba znaków może się
    /// zmienić, więc tylko do odpowiedzi „czy jest", nie do pozycji.
    static func uproscSzybko(_ s: String) -> String {
        guard !s.utf8.allSatisfy({ $0 < 128 }) else { return s }
        return s.folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "ł", with: "l").replacingOccurrences(of: "Ł", with: "L")
    }

    private func jest(_ t: String) -> Bool {
        wyrazenie.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }

    /// Szybkie „czy w ogóle" dla całego pliku, zanim podzielimy go na wiersze.
    func wystepuje(w tekst: String) -> Bool {
        jest(upraszczaj ? Self.uproscSzybko(tekst) : tekst)
    }

    /// Trafienia w wierszu, w pozycjach znaków.
    func zakresy(_ wiersz: String) -> [Range<Int>] {
        // Dokładne (znak po znaku) upraszczanie tylko dla wierszy, które w ogóle pasują.
        if upraszczaj && !jest(Self.uproscSzybko(wiersz)) { return [] }
        let t = upraszczaj ? Self.uprosc(wiersz) : wiersz
        return wyrazenie.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { m in
            guard m.range.length > 0, let r = Range(m.range, in: t) else { return nil }
            let od = t.distance(from: t.startIndex, to: r.lowerBound)
            return od..<(od + t.distance(from: r.lowerBound, to: r.upperBound))
        }
    }
}

enum Silnik {
    static let maksTrafienNaPlik = 200
    static let dlugoscWiersza = 300

    /// Wiersze z trafieniami — numerowane od 1, długie przycięte wokół pierwszego trafienia.
    static func przeszukaj(_ tekst: String, _ d: Dopasowanie) -> [Trafienie] {
        guard d.wystepuje(w: tekst) else { return [] }
        var out: [Trafienie] = []
        var nr = 0
        tekst.enumerateLines { wiersz, stop in
            nr += 1
            let z = d.zakresy(wiersz)
            guard !z.isEmpty else { return }
            out.append(przytnij(wiersz, z, nr))
            if out.count >= maksTrafienNaPlik { stop = true }
        }
        return out
    }

    static func przytnij(_ wiersz: String, _ zakresy: [Range<Int>], _ nr: Int) -> Trafienie {
        let znaki = Array(wiersz)
        guard znaki.count > dlugoscWiersza, let pierwszy = zakresy.first else {
            return Trafienie(wiersz: nr, tekst: wiersz, zakresy: zakresy)
        }
        let od = max(0, min(pierwszy.lowerBound - 80, znaki.count - dlugoscWiersza))
        let doZnaku = min(znaki.count, od + dlugoscWiersza)
        let przod = od > 0 ? "…" : "", tyl = doZnaku < znaki.count ? "…" : ""
        let przesuniecie = przod.count - od
        let widoczne = zakresy.compactMap { r -> Range<Int>? in
            let a = max(r.lowerBound, od), b = min(r.upperBound, doZnaku)
            return a < b ? (a + przesuniecie)..<(b + przesuniecie) : nil
        }
        return Trafienie(wiersz: nr, tekst: przod + String(znaki[od..<doZnaku]) + tyl, zakresy: widoczne)
    }

    // MARK: Pliki

    /// Rozszerzenia, których nie ma sensu czytać jako tekstu — oszczędza otwierania.
    static let binarne: Set<String> = [
        "png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "tif", "tiff", "bmp", "ico", "icns", "psd", "ai",
        "sketch", "fig", "mov", "mp4", "m4v", "avi", "mkv", "mp3", "m4a", "aac", "wav", "flac", "ogg",
        "zip", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg", "iso", "jar", "class", "o", "a",
        "dylib", "so", "pyc", "sqlite", "db", "ttf", "otf", "woff", "woff2", "car", "nib", "keynote",
        "key", "numbers", "pages", "xlsx", "xls", "pptx", "ppt",
    ]
    static let dokumentowe: Set<String> = ["pdf", "docx", "doc", "rtf", "rtfd", "odt"]

    /// Tekst pliku albo `nil` (binarny, nieczytelny). `dokument` — wyciągnięty z PDF/Worda
    /// albo rozpoznany ze skanu. `rozpoznano` — OCR zrobiony teraz (nie z pamięci).
    static func tekst(_ url: URL, _ o: OpcjeSzukania) -> (tekst: String, dokument: Bool)? {
        tekstZOCR(url, o).map { ($0.tekst, $0.dokument) }
    }

    static func tekstZOCR(_ url: URL, _ o: OpcjeSzukania) -> (tekst: String, dokument: Bool, rozpoznano: Bool)? {
        let ext = url.pathExtension.lowercased()
        if o.ocrObrazow && OCR.obrazy.contains(ext) {
            return OCR.tekst(url) { OCR.rozpoznajObraz(url) }.map { ($0.tekst, true, $0.nowy) }
        }
        if dokumentowe.contains(ext) {
            guard o.dokumenty else { return nil }
            if ext == "pdf" {
                guard let pdf = PDFDocument(url: url) else { return nil }
                let warstwa = pdf.string ?? ""
                // Skan: strony to zdjęcia, tekstu brak albo prawie brak (sam numer strony).
                let skan = warstwa.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 * max(1, pdf.pageCount) / 2
                if skan && o.ocrSkanow {
                    return OCR.tekst(url) { OCR.rozpoznajPDF(pdf) }.map { ($0.tekst, true, $0.nowy) }
                }
                return (warstwa, true, false)
            }
            return (try? NSAttributedString(url: url, options: [:], documentAttributes: nil))
                .map { ($0.string, true, false) }
        }
        if binarne.contains(ext) { return nil }
        guard let dane = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        // Bajt zerowy w początku pliku — plik binarny, jak w grep.
        if dane.prefix(8000).contains(0) { return nil }
        // Polskie pliki bywają w Windows-1250; Latin-1 przyjmie wszystko.
        let s = String(data: dane, encoding: .utf8)
            ?? String(data: dane, encoding: .windowsCP1250)
            ?? String(data: dane, encoding: .isoLatin1)
        return s.map { ($0, false, false) }
    }

    /// Czy nazwa pliku pasuje do maski („*.swift, *.txt"); pusta maska — wszystko.
    static func pasujeDoMaski(_ nazwa: String, _ maska: String) -> Bool {
        let wzory = maska.split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" }).map(String.init)
        guard !wzory.isEmpty else { return true }
        return wzory.contains { fnmatch($0, nazwa, FNM_CASEFOLD) == 0 }
    }

    /// Miejsca pomijane zawsze, gdy szukamy od góry (np. od całego dysku). macOS pokazuje
    /// dane użytkownika drugi raz pod `/System/Volumes/Data` — bez tego każde trafienie
    /// wychodziło podwójnie. `/Volumes` to inne dyski (i dowiązanie do tego samego),
    /// `/dev` to urządzenia, a reszta — pliki tymczasowe i pamięć wymiany.
    // MARK: Zakres „Dokumenty"

    /// Pliki, które są dokumentami człowieka, a nie częścią programu.
    static let rozszerzeniaDokumentow: Set<String> = [
        "pdf", "docx", "doc", "rtf", "rtfd", "odt", "txt", "text", "md", "markdown", "csv", "tsv", "eml", "emlx",
    ]

    /// Czy plik liczy się w zakresie „Dokumenty" (zdjęcia — gdy włączony ich OCR).
    static func dokumentCzlowieka(_ url: URL, _ o: OpcjeSzukania) -> Bool {
        let ext = url.pathExtension.lowercased()
        return rozszerzeniaDokumentow.contains(ext) || (o.ocrObrazow && OCR.obrazy.contains(ext))
    }

    /// Foldery systemu i aplikacji — w zakresie „Dokumenty" pomijane w całości
    /// (chyba że użytkownik zaczął szukać w środku któregoś z nich).
    static let folderyProgramow: Set<String> = ["/Applications", "/System", "/Library", "/usr", "/opt",
                                                "/private", "/bin", "/sbin", "/cores"]

    /// Folder projektu programistycznego: ma w sobie repozytorium (.git, .hg, .svn).
    /// Kod Varty, focalboarda i innych projektów to nie dokumenty — wcześniej
    /// szukanie „5G Bardziej" pokazywało pliki źródłowe Varty obok umowy.
    static func folderProjektu(_ url: URL) -> Bool {
        [".git", ".hg", ".svn"].contains { FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path) }
    }

    /// Czy pominąć cały folder w zakresie „Dokumenty". Folderu, od którego zaczęto
    /// szukać, nie pomijamy nigdy — skoro ktoś wskazał projekt, chce w nim szukać.
    static func pominWDokumentach(_ url: URL, start: URL) -> Bool {
        guard url.path != start.path else { return false }
        if folderyProgramow.contains(url.path) && !start.path.hasPrefix(url.path) { return true }
        return folderProjektu(url)
    }

    static let systemowePomijane: Set<String> = ["/System/Volumes", "/Volumes", "/dev", "/private/var/vm",
                                                 "/private/var/folders"]

    /// Czy pominąć folder: z listy systemowej — chyba że szukanie zaczęło się w nim
    /// (np. wybrany wprost dysk zewnętrzny w /Volumes).
    static func pominFolderSystemowy(_ sciezka: String, start: String) -> Bool {
        systemowePomijane.contains(sciezka) && !start.hasPrefix(sciezka)
    }

    static func listaPomijanych(_ tekst: String) -> Set<String> {
        Set(tekst.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }
}

/// Jedno przeszukanie folderu w tle. Wyniki przychodzą porcjami na głównym wątku,
/// żeby lista rosła na oczach, a nie dopiero po kilkudziesięciu sekundach.
final class Przeszukiwanie {
    /// Po tylu trafieniach przerywamy — dalsze i tak nikt nie przejrzy.
    static let maksTrafien = 20_000

    enum Koniec: Equatable { case gotowe, przerwane, limit }

    private let blokada = NSLock()
    private var _anulowane = false
    var anulowane: Bool {
        get { blokada.lock(); defer { blokada.unlock() }; return _anulowane }
        set { blokada.lock(); _anulowane = newValue; blokada.unlock() }
    }

    func anuluj() { anulowane = true }

    /// Wyliczanie plików idzie jednym wątkiem (tak działa system plików), a czytanie
    /// i przeszukiwanie — paczkami równolegle na wszystkich rdzeniach. Cały dysk
    /// (ok. 95 tys. plików) po kolei to było ponad 25 s.
    func start(folder: URL, opcje: OpcjeSzukania, dopasowanie d: Dopasowanie,
               porcja: @escaping ([WynikPliku], Statystyka) -> Void,
               koniec: @escaping (Statystyka, Koniec) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let start = Date()
            let zamek = NSLock()
            var stat = Statystyka()              // pod `zamek`
            var czekajace: [WynikPliku] = []     // pod `zamek`
            var ostatniaPorcja = Date()          // pod `zamek`
            var limitOsiagniety = false          // pod `zamek`
            let pomijane = Silnik.listaPomijanych(opcje.pomijane)
            let maksBajtow = Int(opcje.maxMB * 1_048_576)
            let tylkoDokumenty = opcje.zakres == .dokumenty

            /// Wołane pod `zamek`.
            func wyslij(_ wymus: Bool = false) {
                guard wymus || Date().timeIntervalSince(ostatniaPorcja) > 0.15 else { return }
                stat.czas = Date().timeIntervalSince(start)
                let p = czekajace, s = stat
                czekajace = []
                ostatniaPorcja = Date()
                DispatchQueue.main.async { porcja(p, s) }
            }

            let rdzenie = max(2, ProcessInfo.processInfo.activeProcessorCount)
            let praca = DispatchQueue(label: "pl.mateusz.varta.grep", qos: .userInitiated, attributes: .concurrent)
            let grupa = DispatchGroup()
            // Najwyżej tyle paczek naraz — wyliczanie nie ucieka daleko przed czytaniem.
            let miejsca = DispatchSemaphore(value: rdzenie * 2)

            func przetworz(_ paczka: [URL]) {
                miejsca.wait()
                grupa.enter()
                praca.async {
                    defer { miejsca.signal(); grupa.leave() }
                    var lokalne: [WynikPliku] = []
                    var przejrzane = 0, trafienia = 0, rozpoznane = 0
                    for url in paczka {
                        if self.anulowane { break }
                        przejrzane += 1
                        guard let (tekst, dokument, nowy) = Silnik.tekstZOCR(url, opcje) else { continue }
                        if nowy { rozpoznane += 1 }
                        let t = Silnik.przeszukaj(tekst, d)
                        if !t.isEmpty {
                            lokalne.append(WynikPliku(url: url, trafienia: t, dokument: dokument))
                            trafienia += t.count
                        }
                    }
                    zamek.lock()
                    stat.przejrzane += przejrzane
                    stat.rozpoznane += rozpoznane
                    stat.plikiZTrafieniami += lokalne.count
                    stat.trafienia += trafienia
                    czekajace += lokalne
                    if stat.trafienia >= Self.maksTrafien && !limitOsiagniety {
                        limitOsiagniety = true
                        self.anuluj()
                    }
                    wyslij()
                    zamek.unlock()
                }
            }

            var opcjeWyliczania: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
            if !opcje.ukryte { opcjeWyliczania.insert(.skipsHiddenFiles) }
            let klucze: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]
            let wyliczanie = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: klucze,
                                                            options: opcjeWyliczania) { _, _ in true }
            var paczka: [URL] = []
            while let url = wyliczanie?.nextObject() as? URL {
                if anulowane { break }
                guard let v = try? url.resourceValues(forKeys: Set(klucze)) else { continue }
                if v.isDirectory == true {
                    if pomijane.contains(url.lastPathComponent)
                        || Silnik.pominFolderSystemowy(url.path, start: folder.path)
                        || (tylkoDokumenty && Silnik.pominWDokumentach(url, start: folder)) {
                        wyliczanie?.skipDescendants()
                    }
                    continue
                }
                guard v.isRegularFile == true, v.isSymbolicLink != true else { continue }
                if tylkoDokumenty && !Silnik.dokumentCzlowieka(url, opcje) { continue }
                guard Silnik.pasujeDoMaski(url.lastPathComponent, opcje.maska) else { continue }
                if (v.fileSize ?? 0) > maksBajtow {
                    zamek.lock(); stat.pominiete += 1; zamek.unlock()
                    continue
                }
                paczka.append(url)
                if paczka.count >= 32 {
                    przetworz(paczka)
                    paczka = []
                }
            }
            if !paczka.isEmpty && !anulowane { przetworz(paczka) }
            grupa.wait()

            zamek.lock()
            let powod: Koniec = limitOsiagniety ? .limit : (anulowane ? .przerwane : .gotowe)
            wyslij(true)
            stat.czas = Date().timeIntervalSince(start)
            let s = stat
            zamek.unlock()
            DispatchQueue.main.async { koniec(s, powod) }
        }
    }
}

/// Rozpoznawanie tekstu (OCR) wbudowane w macOS — to samo co Live Text. Wynik każdego
/// pliku trafia do pamięci podręcznej na dysku: klucz to ścieżka, rozmiar i data zmiany,
/// więc zmieniony plik rozpoznaje się od nowa, a niezmieniony — nigdy drugi raz.
enum OCR {
    static let obrazy: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "bmp", "gif", "webp"]

    /// Katalog pamięci podręcznej; testy podmieniają go na tymczasowy.
    static var katalog: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("pl.mateusz.varta/ocr", isDirectory: true)

    /// Tekst z pamięci albo rozpoznany teraz (`nowy`).
    static func tekst(_ url: URL, rozpoznaj: () -> String?) -> (tekst: String, nowy: Bool)? {
        let plik = katalog.appendingPathComponent(klucz(url) + ".txt")
        if let zapisany = try? String(contentsOf: plik, encoding: .utf8) { return (zapisany, false) }
        guard let t = rozpoznaj() else { return nil }
        try? FileManager.default.createDirectory(at: katalog, withIntermediateDirectories: true)
        try? t.write(to: plik, atomically: true, encoding: .utf8)
        return (t, true)
    }

    /// FNV-1a ze ścieżki, rozmiaru i daty zmiany — krótka, stała nazwa pliku w pamięci.
    static func klucz(_ url: URL) -> String {
        let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let opis = "\(url.path)|\(v?.fileSize ?? 0)|\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        var h: UInt64 = 0xcbf29ce484222325
        for b in opis.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    /// Strony renderowane w 2× — w 1× OCR gubił drobny druk (np. „5G Bardziej" w umowie).
    /// `nil`, gdy choć jedna strona się nie udała: wynik trafia do pamięci na dysku na stałe,
    /// więc pusty albo niepełny tekst ukryłby skan przed każdym kolejnym szukaniem.
    /// Bez zapisu — następne szukanie spróbuje jeszcze raz.
    static func rozpoznajPDF(_ pdf: PDFDocument) -> String? {
        rozpoznajStrony(pdf.pageCount) { i in
            guard let p = pdf.page(at: i) else { return nil }
            let r = p.bounds(for: .mediaBox)
            let obraz = p.thumbnail(of: CGSize(width: r.width * 2, height: r.height * 2), for: .mediaBox)
            guard let cg = obraz.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return rozpoznaj(cg)
        }
    }

    /// Tekst kolejnych stron albo `nil`, gdy którakolwiek zawiodła (`strona` dała `nil`).
    static func rozpoznajStrony(_ liczba: Int, _ strona: (Int) -> String?) -> String? {
        var strony: [String] = []
        for i in 0..<liczba {
            guard let t = strona(i) else { return nil }
            strony.append(t)
        }
        return strony.joined(separator: "\n")
    }

    static func rozpoznajObraz(_ url: URL) -> String? {
        guard let zrodlo = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(zrodlo, 0, nil) else { return nil }
        return rozpoznaj(cg)
    }

    static func rozpoznaj(_ obraz: CGImage) -> String? {
        let zadanie = VNRecognizeTextRequest()
        zadanie.recognitionLevel = .accurate
        zadanie.recognitionLanguages = ["pl-PL", "en-US"]
        zadanie.usesLanguageCorrection = true
        guard (try? VNImageRequestHandler(cgImage: obraz).perform([zadanie])) != nil else { return nil }
        return (zadanie.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// Ile miejsca zajmuje pamięć rozpoznanych tekstów (do pokazania w oknie).
    static func rozmiarPamieci() -> Int {
        let pliki = (try? FileManager.default.contentsOfDirectory(at: katalog, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return pliki.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    static func wyczyscPamiec() { try? FileManager.default.removeItem(at: katalog) }
}
