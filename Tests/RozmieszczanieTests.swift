import Foundation
import CoreGraphics

/// Geometria rozmieszczania okien: ramki, odstępy, cykl ½ → ⅔ → ⅓, monitory.
func rozmieszczanieTests() {
    // Obszar roboczy ekranu 1680×1050 bez paska menu (30) i paska Varty (50).
    let obszar = CGRect(x: 0, y: 30, width: 1680, height: 970)

    Check.suite("Rozmieszczanie: ramki") {
        Check.equal("lewa połowa", Geometria.ramka(.init(0, 0, 0.5, 1), w: obszar),
                    CGRect(x: 0, y: 30, width: 840, height: 970))
        Check.equal("prawa dolna ćwiartka", Geometria.ramka(.init(0.5, 0.5, 0.5, 0.5), w: obszar),
                    CGRect(x: 840, y: 515, width: 840, height: 485))
        let l = Geometria.ramka(.init(0, 0, 0.5, 1), w: obszar, odstep: 10)
        let p = Geometria.ramka(.init(0.5, 0, 0.5, 1), w: obszar, odstep: 10)
        Check.equal("odstęp od lewej krawędzi ekranu jest pełny", l.minX, 10)
        Check.equal("między dwiema połowami jest dokładnie jeden odstęp", p.minX - l.maxX, 10)
        Check.equal("odstęp od prawej krawędzi jest pełny", obszar.maxX - p.maxX, 10)
        Check.equal("układ zapisany źle (poza ekranem) zostaje poprawiony",
                    Prostokat(0.8, 0, 0.5, 1).poprawiony, Prostokat(0.5, 0, 0.5, 1))
    }

    Check.suite("Rozmieszczanie: cykl jak w Spectacle") {
        let lewa = Uklady.akcja("lewaPolowa")!.kroki
        let pol = Geometria.ramka(lewa[0], w: obszar)
        let dwieTrzecie = Geometria.ramka(lewa[1], w: obszar)
        let jednaTrzecia = Geometria.ramka(lewa[2], w: obszar)
        let zwykle = CGRect(x: 300, y: 200, width: 700, height: 500)
        Check.equal("okno gdziekolwiek → ½",
                    Geometria.nastepnyKrok(lewa, obecna: zwykle, obszar: obszar, odstep: 0, cykl: true), lewa[0])
        Check.equal("½ → ⅔", Geometria.nastepnyKrok(lewa, obecna: pol, obszar: obszar, odstep: 0, cykl: true), lewa[1])
        Check.equal("⅔ → ⅓", Geometria.nastepnyKrok(lewa, obecna: dwieTrzecie, obszar: obszar, odstep: 0, cykl: true), lewa[2])
        Check.equal("⅓ → ½", Geometria.nastepnyKrok(lewa, obecna: jednaTrzecia, obszar: obszar, odstep: 0, cykl: true), lewa[0])
        Check.equal("bez cyklu zawsze ½",
                    Geometria.nastepnyKrok(lewa, obecna: pol, obszar: obszar, odstep: 0, cykl: false), lewa[0])
        let terminal = pol.insetBy(dx: 0, dy: 6)       // Terminal zaokrągla wysokość do wiersza
        Check.equal("okno zaokrąglone przez aplikację też liczy się jako ½",
                    Geometria.nastepnyKrok(lewa, obecna: terminal, obszar: obszar, odstep: 0, cykl: true), lewa[1])
    }

    Check.suite("Rozmieszczanie: główne ⌥⌘← / ⌥⌘→") {
        let lewo = Uklady.akcja("wLewo")!
        let prawo = Uklady.akcja("wPrawo")!
        func kolejno(_ a: AkcjaOkna) -> [Prostokat] {
            var okno = CGRect(x: 300, y: 200, width: 700, height: 500)
            var wynik: [Prostokat] = []
            for _ in 0..<6 {
                let k = Geometria.nastepnyKrok(a.kroki, obecna: okno, obszar: obszar, odstep: 8, cykl: a.zawszeCykl)!
                wynik.append(k)
                okno = Geometria.ramka(k, w: obszar, odstep: 8)
            }
            return wynik
        }
        let t = 1.0 / 3
        Check.equal("w lewo: ½ → ¼ góra → ¼ dół → ⅓ lewa → ⅓ środek → znów ½", kolejno(lewo), [
            .init(0, 0, 0.5, 1), .init(0, 0, 0.5, 0.5), .init(0, 0.5, 0.5, 0.5),
            .init(0, 0, t, 1), .init(t, 0, t, 1), .init(0, 0, 0.5, 1)])
        Check.equal("w prawo: ½ → ¼ góra → ¼ dół → ⅓ prawa → ⅓ środek → znów ½", kolejno(prawo), [
            .init(0.5, 0, 0.5, 1), .init(0.5, 0, 0.5, 0.5), .init(0.5, 0.5, 0.5, 0.5),
            .init(2.0 / 3, 0, t, 1), .init(t, 0, t, 1), .init(0.5, 0, 0.5, 1)])
        Check.that("cykl działa nawet przy wyłączonym cyklu połów", lewo.zawszeCykl && prawo.zawszeCykl)

        // Przeglądarka nie daje się zwęzić do ⅓ (560 pt) — stoi na 700 pt szerokości.
        let trzecia = Geometria.ramka(lewo.kroki[3], w: obszar, odstep: 0)
        let szersza = CGRect(x: trzecia.minX, y: trzecia.minY, width: 700, height: trzecia.height)
        Check.equal("bez pamięci szersze okno nie pasuje do ⅓ i cykl wracałby do ½",
                    Geometria.indeksKroku(lewo.kroki, obecna: szersza, obszar: obszar, odstep: 0, cykl: true), 0)
        let pamiec = Geometria.Pamiec(krok: 3, cel: trzecia, po: szersza)
        Check.equal("z pamięcią po ⅓ przychodzi ⅓ środek, choć okno jest szersze",
                    Geometria.indeksKroku(lewo.kroki, obecna: szersza, obszar: obszar, odstep: 0, cykl: true,
                                          pamiec: pamiec), 4)
        let przesuniete = szersza.offsetBy(dx: 300, dy: 120)
        Check.equal("okno przesunięte ręcznie zaczyna cykl od nowa",
                    Geometria.indeksKroku(lewo.kroki, obecna: przesuniete, obszar: obszar, odstep: 0, cykl: true,
                                          pamiec: pamiec), 0)
    }

    Check.suite("Rozmieszczanie: rozmiar i położenie") {
        let okno = CGRect(x: 100, y: 100, width: 600, height: 400)
        let s = Geometria.wysrodkuj(okno, w: obszar)
        Check.that("wyśrodkowane zachowuje rozmiar", s.size == okno.size)
        Check.that("wyśrodkowane ma środek w środku obszaru", abs(s.midX - obszar.midX) <= 1 && abs(s.midY - obszar.midY) <= 1)
        let duze = Geometria.zmienRozmiar(CGRect(x: 0, y: 30, width: 1680, height: 970), w: obszar, wieksze: true)
        Check.that("większe nie wychodzi poza ekran", obszar.contains(duze))
        let male = Geometria.zmienRozmiar(CGRect(x: 500, y: 300, width: 250, height: 170), w: obszar, wieksze: false)
        Check.that("mniejsze nie schodzi poniżej minimum", male.width >= 240 && male.height >= 160)
        let wys = Geometria.pelnaWysokosc(okno, w: obszar, odstep: 0)
        Check.that("pełna wysokość zachowuje położenie w poziomie", wys.minX == okno.minX && wys.height == obszar.height)
    }

    Check.suite("Rozmieszczanie: monitory") {
        let drugi = CGRect(x: 1680, y: 0, width: 1920, height: 1080)
        let lewaPol = CGRect(x: 0, y: 30, width: 840, height: 970)
        let tam = Geometria.przeniesNaEkran(lewaPol, z: obszar, na: drugi)
        Check.equal("lewa połowa zostaje lewą połową na drugim monitorze",
                    tam, CGRect(x: 1680, y: 0, width: 960, height: 1080))
        Check.equal("następny po głównym to drugi",
                    Geometria.sasiedniEkran(obszar, ekrany: [drugi, obszar], nastepny: true), drugi)
        Check.equal("poprzedni od pierwszego zawija na ostatni",
                    Geometria.sasiedniEkran(obszar, ekrany: [obszar, drugi], nastepny: false), drugi)
        Check.that("przy jednym monitorze nie ma dokąd przenieść",
                   Geometria.sasiedniEkran(obszar, ekrany: [obszar], nastepny: true) == nil)
    }

    Check.suite("Rozmieszczanie: wbudowane akcje") {
        let ids = Uklady.wbudowane.map(\.id)
        Check.equal("identyfikatory akcji są unikalne", Set(ids).count, ids.count)
        Check.that("każda akcja ma kroki albo działanie specjalne",
                   Uklady.wbudowane.allSatisfy { !$0.kroki.isEmpty || $0.specjalna != nil })
        Check.that("każda akcja należy do znanej grupy",
                   Uklady.wbudowane.allSatisfy { Uklady.grupy.contains($0.grupa) })
        Check.that("wszystkie kroki mieszczą się w ekranie",
                   Uklady.wbudowane.flatMap(\.kroki).allSatisfy { $0 == $0.poprawiony || abs($0.x + $0.w - 1) < 1e-9 })
    }

    Check.suite("Rozmieszczanie: układy z pliku") {
        Check.that("układ bez kroków odpada (edytor by się wywrócił)", Geometria.krokiZPliku([]) == nil)
        let dziesiec = (0..<10).map { _ in Prostokat(0, 0, 0.5, 1) }
        Check.equal("najwyżej 8 kroków, jak w edytorze", Geometria.krokiZPliku(dziesiec)?.count, 8)
        Check.equal("kroki poprawione do ekranu", Geometria.krokiZPliku([Prostokat(-1, 0, 3, 1)]),
                    [Prostokat(-1, 0, 3, 1).poprawiony])
    }

    Check.suite("Rozmieszczanie: miejsce na pasek Varty") {
        // AppKit, y w górę. Drugi monitor 1920×1080 bez Docka: visibleFrame to cały ekran
        // bez paska menu (25 pt u góry).
        let ekran = CGRect(x: 1680, y: 0, width: 1920, height: 1080)
        let widoczny = CGRect(x: 1680, y: 0, width: 1920, height: 1055)
        Check.equal("pasek Varty na ekranie bez Docka — obszar zaczyna się nad nim",
                    Geometria.bezPaska(widoczny: widoczny, ekran: ekran, wysokoscPaska: 50),
                    CGRect(x: 1680, y: 50, width: 1920, height: 1005))
        Check.equal("bez paska na tym ekranie — bez zmian",
                    Geometria.bezPaska(widoczny: widoczny, ekran: ekran, wysokoscPaska: nil), widoczny)
        let zDockiem = CGRect(x: 1680, y: 54, width: 1920, height: 1001)
        Check.equal("Dock zarezerwował już miejsce — bez podwójnego odejmowania",
                    Geometria.bezPaska(widoczny: zDockiem, ekran: ekran, wysokoscPaska: 50), zDockiem)
    }
}
