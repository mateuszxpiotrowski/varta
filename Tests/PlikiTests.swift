import Foundation

/// Kolejność plików w wyszukiwaniu menu Start: najpierw ostatnio otwierane.
func plikiTests() {
    func p(_ nazwa: String, dni: Double?) -> PlikWynik {
        PlikWynik(url: URL(fileURLWithPath: "/Users/x/" + nazwa), nazwa: nazwa, folder: false, typ: nil,
                  ostatnio: dni.map { Date().addingTimeInterval(-$0 * 86_400) })
    }

    Check.suite("Pliki: kolejność wyników") {
        let slowa = WyszukiwaniePlikow.slowa("raport")
        let wynik = WyszukiwaniePlikow.uloz([
            p("raport.pdf", dni: nil),                   // idealna nazwa, nigdy nie otwierany
            p("stary raport.docx", dni: 200),             // otwierany dawno
            p("raport kwartalny.xlsx", dni: 10),          // otwierany 10 dni temu
            p("notatki do raportu.txt", dni: 1),          // otwierany wczoraj
        ], slowa).map(\.nazwa)
        Check.equal("ostatnio otwierane na górze, od najświeższego, potem reszta wg nazwy", wynik,
                    ["notatki do raportu.txt", "raport kwartalny.xlsx", "raport.pdf", "stary raport.docx"])
    }

    Check.suite("Pliki: co pomijać") {
        let dom = "/Users/x"
        Check.that("plik z iCloud Drive zostaje",
                   !WyszukiwaniePlikow.pominiety(dom + "/Library/Mobile Documents/com~apple~CloudDocs/Umowa.pdf"))
        Check.that("folder aplikacji w iCloud (Pages) zostaje",
                   !WyszukiwaniePlikow.pominiety(dom + "/Library/Mobile Documents/iCloud~com~apple~Pages/Documents/Plan.pages"))
        Check.that("kosz iCloud odpada",
                   WyszukiwaniePlikow.pominiety(dom + "/Library/Mobile Documents/com~apple~CloudDocs/.Trash/stary.pdf"))
        Check.that("reszta biblioteki odpada", WyszukiwaniePlikow.pominiety(dom + "/Library/Caches/x/plik.txt"))
        Check.that("ukryty folder odpada", WyszukiwaniePlikow.pominiety(dom + "/.config/plik.txt"))
        Check.that("zwykły dokument zostaje", !WyszukiwaniePlikow.pominiety(dom + "/Documents/Raport.docx"))
    }

    Check.suite("Pliki: zapytanie do Spotlight nie wywraca Varty") {
        // Jednowyrazowe zapytanie (np. „raport") przez NSPredicate(format:) rzucało wyjątek
        // w NSMetadataQuery i zamykało Vartę. Teraz każde ma dać poprawny predykat.
        for tekst in ["raport", "a", "zdj", "ab cd", "c#", "x*y", "a\"b", "a'b", "a\\b", "(a)", "100%",
                      "a?b", "ą", "1", "&&", "\"", "\\", "Łódź", "  dwa   słowa  "] {
            let w = WyszukiwaniePlikow.warunekNazwy(tekst)
            Check.that("„\(tekst)” daje poprawne zapytanie",
                       w.flatMap(WyszukiwaniePlikow.predykat) != nil, w ?? "nil")
        }
        Check.that("pusty tekst nie daje zapytania", WyszukiwaniePlikow.warunekNazwy("   ") == nil)
        Check.that("zapytanie o ostatnio otwierane jest poprawne",
                   WyszukiwaniePlikow.predykat("kMDItemLastUsedDate >= $time.today(-90)") != nil)
    }

    Check.suite("Szukanie: tylko ciągłe fragmenty nazwy") {
        func ocena(_ tekst: String, _ nazwa: String) -> Int {
            let q = normalize(tekst)
            return ocenaNazwy(q, qc: q.replacingOccurrences(of: " ", with: ""),
                              tokens: q.split(separator: " ").map(String.init), SearchKey(nazwa))
        }
        Check.that("„doku” nie trafia w „Widok blatu” (d-o-k-u z przerwami)", ocena("doku", "Widok blatu") == 0)
        Check.that("„doku” trafia w „Dokumenty”", ocena("doku", "Dokumenty") > 0)
        Check.that("kawałek ze środka nazwy pasuje", ocena("kulat", "Kalkulator") > 0)
        Check.that("inicjały pasują", ocena("vsc", "Visual Studio Code") > 0)
        Check.that("początki kilku słów pasują", ocena("vis cod", "Visual Studio Code") > 0)
        Check.that("bez polskich znaków", ocena("zdjecia", "Zdjęcia") > 0)
        Check.that("początek nazwy wyżej niż środek", ocena("kal", "Kalkulator") > ocena("kul", "Kalkulator"))
    }

    Check.suite("Pliki: dopasowanie") {
        let plik = p("Zdjęcia z Łodzi.jpg", dni: nil)
        Check.that("bez polskich znaków", WyszukiwaniePlikow.pasuje(plik, WyszukiwaniePlikow.slowa("zdjecia lodzi")))
        Check.that("słowa w dowolnej kolejności", WyszukiwaniePlikow.pasuje(plik, WyszukiwaniePlikow.slowa("lodzi zdj")))
        Check.that("brak słowa — nie pasuje", !WyszukiwaniePlikow.pasuje(plik, WyszukiwaniePlikow.slowa("zdjecia krakow")))
    }
}
