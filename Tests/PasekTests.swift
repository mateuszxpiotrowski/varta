import Foundation
import CoreGraphics

/// Reguły paska. Każde sprawdzenie odpowiada błędowi, który kiedyś był widoczny na ekranie.
func pasekTests() {
    let ekran = CGRect(x: 0, y: 0, width: 1680, height: 1050)

    Check.suite("Okna-duchy nie trafiają na pasek") {
        Check.that("bezimienna ramka 500×500 poza ekranem odpada",
                   !Reguly.oknoPrawdziwe(naEkranie: false, tytul: "", znaneAX: false))
        Check.that("okno na ekranie zostaje nawet bez tytułu",
                   Reguly.oknoPrawdziwe(naEkranie: true, tytul: "", znaneAX: false))
        Check.that("zminimalizowane z tytułem zostaje",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "bez nazwy", znaneAX: false))
        Check.that("zminimalizowane bez tytułu ratuje Dostępność",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "", znaneAX: true))
        Check.that("dymek podpowiedzi hasła Safari odpada, gdy Dostępność go nie zna",
                   !Reguly.oknoPrawdziwe(naEkranie: true, tytul: "", znaneAX: false, axOdpowiedzialo: true))
        Check.that("okno z tytułem zostaje, choć Dostępność go nie dopasowała (np. w trakcie zmiany rozmiaru)",
                   Reguly.oknoPrawdziwe(naEkranie: true, tytul: "Dokument", znaneAX: false, axOdpowiedzialo: true))
        Check.that("okno znane Dostępności zostaje",
                   Reguly.oknoPrawdziwe(naEkranie: true, tytul: "", znaneAX: true, axOdpowiedzialo: true))
        Check.that("okno z innego biurka z tytułem zostaje mimo braku w Dostępności",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "n8n", znaneAX: false, axOdpowiedzialo: true))
        Check.that("bez odpowiedzi Dostępności okno na ekranie zostaje",
                   Reguly.oknoPrawdziwe(naEkranie: true, tytul: "", znaneAX: false, axOdpowiedzialo: false))
        Check.that("pasek 1680×30 pod menu jest za niski",
                   !Reguly.dosycWysokie(CGRect(x: 0, y: 0, width: 1680, height: 30)))
        Check.that("zwykłe okno jest dość wysokie",
                   Reguly.dosycWysokie(CGRect(x: 100, y: 100, width: 800, height: 600)))
    }

    Check.suite("Tytuł okna") {
        Check.equal("tytuł z listy okien wygrywa", Reguly.tytulOkna(cg: "Dokument", ax: "Inny", numer: 1), "Dokument")
        Check.equal("potem z Dostępności", Reguly.tytulOkna(cg: "", ax: "Z AX", numer: 1), "Z AX")
        Check.equal("numer to ostateczność", Reguly.tytulOkna(cg: "", ax: "", numer: 3), "Okno 3")
    }

    Check.suite("Dopasowanie okna z Dostępności do listy okien") {
        let a = CGRect(x: 100, y: 200, width: 800, height: 600)
        Check.that("różnica ułamka piksela to to samo okno",
                   Reguly.taSamaRamka(a, CGRect(x: 100.5, y: 199.6, width: 800.4, height: 600)))
        Check.that("przesunięcie o 20 pt to inne okno",
                   !Reguly.taSamaRamka(a, a.offsetBy(dx: 20, dy: 0)))
    }

    Check.suite("Pełny ekran") {
        Check.that("okno pełnoekranowe (pod paskiem menu) jest kandydatem",
                   Reguly.kandydatNaPelnyEkran(okno: CGRect(x: 0, y: 30, width: 1680, height: 1020), ekran: ekran))
        Check.that("okno zmaksymalizowane nad paskiem nie jest",
                   !Reguly.kandydatNaPelnyEkran(okno: CGRect(x: 0, y: 0, width: 1680, height: 1000), ekran: ekran))
        Check.that("wąskie okno do dołu ekranu nie jest",
                   !Reguly.kandydatNaPelnyEkran(okno: CGRect(x: 0, y: 30, width: 900, height: 1020), ekran: ekran))
        let drugi = CGRect(x: 1680, y: 0, width: 1680, height: 1050)
        Check.that("okno pełnoekranowe na drugim monitorze tej samej wielkości nie chowa paska głównego",
                   !Reguly.kandydatNaPelnyEkran(okno: drugi, ekran: ekran))
        Check.that("okno pełnoekranowe na drugim monitorze jest kandydatem dla tego monitora",
                   Reguly.kandydatNaPelnyEkran(okno: drugi, ekran: drugi))
        Check.that("okno trafia na ekran, na którym ma środek",
                   Reguly.ekranOkna(CGRect(x: 1700, y: 100, width: 800, height: 600), ekrany: [ekran, drugi]) == drugi)
        Check.that("monitor nad głównym ma ujemne y we współrzędnych CG",
                   Reguly.ramkaCG(CGRect(x: 0, y: 1050, width: 1440, height: 900), wysokoscGlownego: 1050)
                       == CGRect(x: 0, y: -900, width: 1440, height: 900))
        Check.that("kursor na samej krawędzi wysuwa pasek", Reguly.kursorPrzyKrawedzi(odDolu: 0.5))
        Check.that("kursor 5 pt nad krawędzią nie wysuwa", !Reguly.kursorPrzyKrawedzi(odDolu: 5))
        Check.that("kursor na pasku nie zaczyna chowania",
                   !Reguly.kursorPozaPaskiem(odDolu: 30, wysokoscPaska: 50))
        Check.that("kursor wyraźnie nad paskiem zaczyna chowanie",
                   Reguly.kursorPozaPaskiem(odDolu: 120, wysokoscPaska: 50))
    }

    Check.suite("Dock jako rezerwacja miejsca") {
        Check.equal("pasek 50 pt → Dock 30 (rezerwuje 30 + 20)", Reguly.rozmiarDocka(dlaPaska: 50), 30)
        Check.equal("najniższy pasek 36 pt → minimum Docka", Reguly.rozmiarDocka(dlaPaska: 36), 16)
        Check.equal("nigdy poniżej minimum Docka", Reguly.rozmiarDocka(dlaPaska: 20), 16)
        Check.equal("najwyższy pasek 72 pt", Reguly.rozmiarDocka(dlaPaska: 72), 52)
    }

    Check.suite("Menu Start: strzałki") {
        // 3 przypięte w siatce 2 kolumn, 1 „najczęściej", litera A z 2 aplikacjami w 2 kolumnach.
        let e = NawigacjaPrzegladania.uloz([
            .init(ids: ["p1", "p2", "p3"], kolumny: 2),
            .init(ids: ["c1"], kolumny: 1),
            .init(ids: ["a1", "a2"], kolumny: 2),
        ])
        Check.equal("układ: kafelki 2 w rzędzie, każda sekcja od nowego wiersza", e.map { "\($0.id)@\($0.wiersz),\($0.kolumna)" },
                    ["p1@0,0", "p2@0,1", "p3@1,0", "c1@2,0", "a1@3,0", "a2@3,1"])
        Check.equal("↓ z prawego kafelka: kafelek pod nim", NawigacjaPrzegladania.pion(e, od: "p2", krok: 1), "p3")
        Check.equal("↓ z siatki na listę: jej wiersz", NawigacjaPrzegladania.pion(e, od: "p3", krok: 1), "c1")
        Check.equal("↓ na końcu zostaje", NawigacjaPrzegladania.pion(e, od: "a2", krok: 1), "a2")
        Check.equal("→ następna pozycja", NawigacjaPrzegladania.poziom(e, od: "p1", krok: 1), "p2")
        let u = CGFloat(40)
        let ekranOdGory: [String: CGRect] = ["p1": CGRect(x: 0, y: 30, width: 80, height: u),
                                             "p2": CGRect(x: 90, y: 30, width: 80, height: u),
                                             "c1": CGRect(x: 0, y: 120, width: 300, height: u)]
        Check.equal("menu od góry: pierwszy przypięty kafelek, nie litera A",
                    NawigacjaPrzegladania.najwyzejWidoczny(e, ramki: ekranOdGory, wysokoscWidoku: 500), "p1")
        let przewiniete: [String: CGRect] = ["c1": CGRect(x: 0, y: -35, width: 300, height: u),
                                             "a1": CGRect(x: 0, y: 12, width: 150, height: u),
                                             "a2": CGRect(x: 160, y: 12, width: 150, height: u)]
        Check.equal("po przewinięciu: najwyższy wiersz widoczny przynajmniej w połowie, lewy",
                    NawigacjaPrzegladania.najwyzejWidoczny(e, ramki: przewiniete, wysokoscWidoku: 500), "a1")
    }
}
