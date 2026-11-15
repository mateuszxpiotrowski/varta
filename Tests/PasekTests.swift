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
}
