import Foundation
import AppKit
import PDFKit

/// Wyszukiwanie zaawansowane: dopasowanie wierszy jak grep i przeszukanie folderu.
func wyszukiwanieTests() {
    func d(_ tekst: String, regex: Bool = false, wielkosc: Bool = false, wyrazy: Bool = false,
           polskie: Bool = true) -> Dopasowanie {
        var o = OpcjeSzukania()
        o.tekst = tekst; o.regex = regex; o.wielkoscLiter = wielkosc; o.caleWyrazy = wyrazy
        o.bezPolskichZnakow = polskie
        return try! Dopasowanie(o)
    }

    Check.suite("Wyszukiwanie zaawansowane: dopasowanie") {
        Check.equal("pozycja trafienia w znakach", d("raport").zakresy("Nowy raport roczny"), [5..<11])
        Check.equal("wszystkie trafienia w wierszu", d("ab").zakresy("ab-AB-ab").count, 3)
        Check.that("bez -i wielkość liter ma znaczenie", d("Raport", wielkosc: true).zakresy("raport").isEmpty)
        Check.equal("„zrodlo” znajduje „Źródło” w miejscu oryginału",
                    d("zrodlo").zakresy("Moje Źródło danych"), [5..<11])
        Check.that("„lodz” znajduje „Łódź”", !d("lodz").zakresy("Wyjazd do Łodzi").isEmpty)
        Check.that("bez upraszczania „zrodlo” nie trafia w „źródło”", d("zrodlo", polskie: false).zakresy("źródło").isEmpty)
        Check.that("całe wyrazy: „kot” nie trafia w „kotlet”", d("kot", wyrazy: true).zakresy("kotlet").isEmpty)
        Check.that("całe wyrazy: „kot” trafia w „mój kot.”", !d("kot", wyrazy: true).zakresy("mój kot.").isEmpty)
        Check.that("kropka bez wyrażenia regularnego to zwykła kropka", d("a.c").zakresy("abc").isEmpty)
        Check.equal("wyrażenie regularne", d("func\\s+\\w+", regex: true).zakresy("  func szukaj() {"), [2..<13])
        var zle = OpcjeSzukania(); zle.tekst = "(niedomkniete"; zle.regex = true
        Check.that("błędne wyrażenie zgłasza błąd zamiast się wywracać", (try? Dopasowanie(zle)) == nil)
        Check.that("pusty tekst — błąd", (try? Dopasowanie(OpcjeSzukania())) == nil)
        let plik = "pierwszy wiersz\nTODO: drugi\n  TODO wcięte\nkoniec;"
        Check.equal("^ jak w grep: początek każdego wiersza, nie tylko pliku",
                    Silnik.przeszukaj(plik, d("^TODO", regex: true)).map(\.wiersz), [2])
        Check.equal("$ jak w grep: koniec każdego wiersza",
                    Silnik.przeszukaj("a;\nb\nc;\nd", d(";$", regex: true)).map(\.wiersz), [1, 3])
    }

    Check.suite("Wyszukiwanie zaawansowane: rozpoznawanie skanów") {
        Check.equal("wszystkie strony rozpoznane — tekst stron po kolei",
                    OCR.rozpoznajStrony(3) { "strona \($0 + 1)" }, "strona 1\nstrona 2\nstrona 3")
        Check.that("strona, której nie udało się rozpoznać — brak wyniku, nic nie trafia do pamięci",
                   OCR.rozpoznajStrony(3) { $0 == 1 ? nil : "x" } == nil)
        Check.equal("strona bez tekstu (pusta kartka) to nie błąd", OCR.rozpoznajStrony(2) { _ in "" }, "\n")
    }

    Check.suite("Wyszukiwanie zaawansowane: wiersze i pliki") {
        let t = Silnik.przeszukaj("pierwszy\nraport tutaj\r\ntrzeci\nznowu RAPORT", d("raport"))
        Check.equal("numery wierszy (także po \\r\\n)", t.map(\.wiersz), [2, 4])
        let dlugi = String(repeating: "x", count: 1000) + "raport" + String(repeating: "y", count: 1000)
        let p = Silnik.przeszukaj(dlugi, d("raport"))[0]
        Check.that("długi wiersz przycięty", p.tekst.count <= Silnik.dlugoscWiersza + 2)
        let z = p.zakresy[0]
        Check.equal("trafienie w przyciętym wierszu wskazuje dalej „raport”",
                    String(Array(p.tekst)[z]), "raport")
        Check.that("maska *.swift", Silnik.pasujeDoMaski("Plik.SWIFT", "*.swift, *.txt"))
        Check.that("maska odrzuca inne", !Silnik.pasujeDoMaski("a.md", "*.swift *.txt"))
        Check.that("pusta maska — wszystko", Silnik.pasujeDoMaski("cokolwiek", ""))
        Check.that("cały dysk: kopia danych pod /System/Volumes pominięta (inaczej trafienia podwójnie)",
                   Silnik.pominFolderSystemowy("/System/Volumes", start: "/"))
        Check.that("cały dysk: inne dyski w /Volumes pominięte",
                   Silnik.pominFolderSystemowy("/Volumes", start: "/"))
        Check.that("wybrany wprost dysk zewnętrzny jest przeszukiwany",
                   !Silnik.pominFolderSystemowy("/Volumes", start: "/Volumes/Pendrive"))
        Check.that("zwykły folder nie jest pomijany", !Silnik.pominFolderSystemowy("/Users", start: "/"))

        // Prawdziwy folder: tekst, binarny, pominięty folder, Windows-1250.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("varta-grep-\(UUID().uuidString)")
        let fm = FileManager.default
        try? fm.createDirectory(at: tmp.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try? "linia\nszukany tekst\n".write(to: tmp.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try? Data([0x73, 0x7a, 0x75, 0x6b, 0x61, 0x6e, 0x79, 0x00, 0x01]).write(to: tmp.appendingPathComponent("b.bin"))
        try? "szukany".write(to: tmp.appendingPathComponent("node_modules/c.txt"), atomically: true, encoding: .utf8)
        try? "Szukany w pliku z Łodzi".data(using: .windowsCP1250)!.write(to: tmp.appendingPathComponent("d.txt"))
        var o = OpcjeSzukania(); o.tekst = "szukany"
        let gotowe = DispatchSemaphore(value: 0)
        var znalezione: [String] = []
        var statystyka = Statystyka()
        Przeszukiwanie().start(folder: tmp, opcje: o, dopasowanie: try! Dopasowanie(o), porcja: { w, _ in
            znalezione += w.map(\.url.lastPathComponent)
        }, koniec: { s, _ in statystyka = s; gotowe.signal() })
        // Wyniki przychodzą na głównym wątku — kręcimy pętlą, aż przyjdzie koniec.
        while gotowe.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        Check.equal("znaleziony tekst i plik w Windows-1250; binarny i node_modules pominięte",
                    znalezione.sorted(), ["a.txt", "d.txt"])
        Check.equal("liczba trafień", statystyka.trafienia, 2)

        // Zakres „Dokumenty": bez kodu i folderów projektów.
        func znajdz(_ o: OpcjeSzukania, w folder: URL) -> [String] {
            let koniec = DispatchSemaphore(value: 0)
            var wynik: [String] = []
            Przeszukiwanie().start(folder: folder, opcje: o, dopasowanie: try! Dopasowanie(o), porcja: { w, _ in
                wynik += w.map(\.url.lastPathComponent)
            }, koniec: { _, _ in koniec.signal() })
            while koniec.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            return wynik.sorted()
        }
        let dok = tmp.appendingPathComponent("zakres")
        try? fm.createDirectory(at: dok.appendingPathComponent("Projekt/.git"), withIntermediateDirectories: true)
        try? "umowa 5G Bardziej".write(to: dok.appendingPathComponent("umowa.txt"), atomically: true, encoding: .utf8)
        try? "let x = \"5G Bardziej\"".write(to: dok.appendingPathComponent("kod.swift"), atomically: true, encoding: .utf8)
        try? "notatka 5G Bardziej".write(to: dok.appendingPathComponent("Projekt/opis.md"), atomically: true, encoding: .utf8)
        var oz = OpcjeSzukania(); oz.tekst = "5G Bardziej"
        Check.equal("„Dokumenty”: tylko dokument — bez kodu i bez folderu projektu z .git", znajdz(oz, w: dok), ["umowa.txt"])
        oz.zakres = .wszystko
        Check.equal("„Wszystkie pliki”: także kod i projekt", znajdz(oz, w: dok), ["kod.swift", "opis.md", "umowa.txt"])
        oz.zakres = .dokumenty
        Check.equal("wskazany wprost folder projektu jest przeszukiwany",
                    znajdz(oz, w: dok.appendingPathComponent("Projekt")), ["opis.md"])

        // Skan: PDF ze stroną-obrazkiem, bez warstwy tekstu — jak umowa T-Mobile.
        OCR.katalog = tmp.appendingPathComponent("ocr-pamiec")
        let obraz = NSImage(size: NSSize(width: 900, height: 300), flipped: false) { r in
            NSColor.white.setFill(); r.fill()
            ("Taryfa 5G Bardziej dla klienta" as NSString).draw(at: NSPoint(x: 40, y: 130),
                withAttributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
            return true
        }
        let skan = PDFDocument()
        skan.insert(PDFPage(image: obraz)!, at: 0)
        let sciezkaSkanu = tmp.appendingPathComponent("skan.pdf")
        skan.write(to: sciezkaSkanu)
        Check.that("skan nie ma warstwy tekstu", (PDFDocument(url: sciezkaSkanu)?.string ?? "").isEmpty)
        var oSkan = OpcjeSzukania(); oSkan.tekst = "5G Bardziej"
        let pierwszy = Silnik.tekstZOCR(sciezkaSkanu, oSkan)
        Check.that("OCR znajduje „5G Bardziej” w skanie", pierwszy?.tekst.contains("5G Bardziej") == true,
                   pierwszy?.tekst ?? "nil")
        Check.that("pierwszy raz — rozpoznany", pierwszy?.rozpoznano == true)
        Check.that("drugi raz — z pamięci, bez rozpoznawania", Silnik.tekstZOCR(sciezkaSkanu, oSkan)?.rozpoznano == false)
        oSkan.ocrSkanow = false
        Check.that("bez OCR skan nie ma tekstu", Silnik.tekstZOCR(sciezkaSkanu, oSkan)?.tekst.isEmpty == true)

        let stary = try! JSONEncoder().encode(["tekst": "x", "maska": "*.txt"])
        let wczytane = try? JSONDecoder().decode(OpcjeSzukania.self, from: stary)
        Check.that("zapis opcji z poprzedniej wersji dalej się wczytuje (nowe pola domyślne)",
                   wczytane?.maska == "*.txt" && wczytane?.ocrSkanow == true)
        try? fm.removeItem(at: tmp)
    }
}
