import Foundation

func kalendarzTests() {
    typealias K = KalendarzPolski

    Check.suite("Kalendarz: święta wolne od pracy") {
        for (rok, m, d) in [(2011, 4, 24), (2024, 3, 31), (2025, 4, 20), (2026, 4, 5), (2027, 3, 28), (2038, 4, 25)] {
            Check.equal("Wielkanoc \(rok)", K.wielkanoc(rok), Dzien(rok, m, d))
        }
        let s2026 = K.swieta(2026)
        Check.equal("2026: 14 dni wolnych (z Wigilią)", s2026.count, 14)
        Check.equal("2024: bez Wigilii", K.swieta(2024).count, 13)
        Check.equal("2010: bez Trzech Króli", K.swieta(2010)[Dzien(2010, 1, 6)], nil)
        Check.equal("Wigilia od 2025", s2026[Dzien(2026, 12, 24)], "Wigilia")
        Check.equal("Poniedziałek Wielkanocny 2026", s2026[Dzien(2026, 4, 6)], "Poniedziałek Wielkanocny")
        Check.equal("Zielone Świątki 2026", s2026[Dzien(2026, 5, 24)], "Zielone Świątki")
        Check.equal("Boże Ciało 2026", s2026[Dzien(2026, 6, 4)], "Boże Ciało")
        Check.equal("Boże Ciało w czwartek", K.dzienTygodnia(Dzien(2026, 6, 4)), 3)
    }

    Check.suite("Kalendarz: niedziele handlowe") {
        func lista(_ rok: Int) -> [Dzien] { K.niedzieleHandlowe(rok).sorted() }
        Check.equal("2026 (osiem, trzy w grudniu)", lista(2026),
                    [Dzien(2026, 1, 25), Dzien(2026, 3, 29), Dzien(2026, 4, 26), Dzien(2026, 6, 28),
                     Dzien(2026, 8, 30), Dzien(2026, 12, 6), Dzien(2026, 12, 13), Dzien(2026, 12, 20)])
        Check.equal("2025", lista(2025),
                    [Dzien(2025, 1, 26), Dzien(2025, 4, 13), Dzien(2025, 4, 27), Dzien(2025, 6, 29),
                     Dzien(2025, 8, 31), Dzien(2025, 12, 7), Dzien(2025, 12, 14), Dzien(2025, 12, 21)])
        Check.equal("2024 (dwie w grudniu)", lista(2024),
                    [Dzien(2024, 1, 28), Dzien(2024, 3, 24), Dzien(2024, 4, 28), Dzien(2024, 6, 30),
                     Dzien(2024, 8, 25), Dzien(2024, 12, 15), Dzien(2024, 12, 22)])
        Check.equal("2023: Wigilia w niedzielę — handlowe 10 i 17 grudnia",
                    lista(2023).filter { $0.miesiac == 12 }, [Dzien(2023, 12, 10), Dzien(2023, 12, 17)])
        Check.equal("2028: Wigilia w niedzielę — trzy wcześniejsze",
                    lista(2028).filter { $0.miesiac == 12 }, [Dzien(2028, 12, 3), Dzien(2028, 12, 10), Dzien(2028, 12, 17)])
        Check.equal("2038: Wielkanoc w ostatnią niedzielę kwietnia — handlowa tylko ta przed nią",
                    lista(2038).filter { $0.miesiac == 4 }, [Dzien(2038, 4, 18)])
        Check.that("wszystkie to niedziele", (2020...2040).allSatisfy { r in K.niedzieleHandlowe(r).allSatisfy { K.dzienTygodnia($0) == 6 } })
        Check.that("żadna w święto", (2020...2040).allSatisfy { r in K.niedzieleHandlowe(r).isDisjoint(with: K.swieta(r).keys) })
        Check.that("przed 2020 — bez zaznaczania", K.niedzieleHandlowe(2019).isEmpty)
    }

    Check.suite("Kalendarz: siatka i znaczniki") {
        let g = K.siatka(rok: 2026, miesiac: 12)
        Check.that("6 tygodni po 7 dni", g.count == 6 && g.allSatisfy { $0.count == 7 })
        Check.equal("grudzień 2026 zaczyna poniedziałek 30 listopada", g[0][0], Dzien(2026, 11, 30))
        Check.equal("ostatnie pole", g[5][6], Dzien(2027, 1, 10))
        Check.that("pierwszy dzień miesiąca w pierwszym tygodniu",
                   (1...12).allSatisfy { m in K.siatka(rok: 2027, miesiac: m)[0].contains(Dzien(2027, m, 1)) })

        let swieta = K.swieta(2026)
        let ciagi = K.ciagi(g) { swieta[$0] != nil }
        Check.that("24–26 grudnia to jedna kapsuła (czw–sob, przez przerwę weekendu)",
                   ciagi.contains { $0.wiersz == 3 && $0.od == 3 && $0.do == 5 }, "\(ciagi)")
        Check.equal("w grudniu jedna kapsuła", ciagi.count, 1)
        let kwiecien = K.ciagi(K.siatka(rok: 2026, miesiac: 4)) { swieta[$0] != nil && $0.miesiac == 4 }
        Check.that("Wielkanoc (nd) i poniedziałek — osobno, bo w dwóch tygodniach",
                   kwiecien.count == 2 && kwiecien.allSatisfy { $0.od == $0.do }, "\(kwiecien)")

        Check.that("dymek święta", K.informacja(Dzien(2026, 11, 11), biezacyRok: 2026)
                    .map { $0.tytul == "Dzień wolny od pracy" && $0.opis == "Święto Niepodległości · środa, 11 listopada" } ?? false)
        Check.that("dymek niedzieli handlowej", K.informacja(Dzien(2026, 12, 6), biezacyRok: 2026)
                    .map { $0.tytul == "Niedziela handlowa" && $0.opis == "niedziela, 6 grudnia" } ?? false)
        Check.that("zwykły dzień — bez dymka", K.informacja(Dzien(2026, 12, 9), biezacyRok: 2026) == nil)
        Check.equal("opis dnia", K.opis(Dzien(2026, 12, 24), biezacyRok: 2026), "czwartek, 24 grudnia")
        Check.equal("opis z innego roku", K.opis(Dzien(2027, 1, 1), biezacyRok: 2026), "piątek, 1 stycznia 2027")
        Check.that("miesiące przez granicę roku",
                   K.miesiac(rok: 2026, miesiac: 12, o: 1) == (2027, 1) && K.miesiac(rok: 2026, miesiac: 1, o: -1) == (2025, 12)
                       && K.miesiac(rok: 2026, miesiac: 5, o: -17) == (2024, 12))
    }
}

func terminyTests() {
    Check.suite("Kalendarz: wydarzenia z aplikacji Kalendarz") {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        func data(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
            k.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
        }
        let spotkanie = Termin(tytul: "Spotkanie", poczatek: data(3, 9, 30), koniec: data(3, 10, 30), calyDzien: false, kalendarz: "praca")
        let urlop = Termin(tytul: "Urlop", poczatek: data(9), koniec: data(12), calyDzien: true, kalendarz: "urlop")
        let lot = Termin(tytul: "Lot", poczatek: data(29, 22), koniec: data(30, 2), calyDzien: false, kalendarz: "praca")
        let doPolnocy = Termin(tytul: "Impreza", poczatek: data(5, 20), koniec: data(6), calyDzien: false, kalendarz: "dom")

        Check.equal("spotkanie — jeden dzień", Terminy.dni(spotkanie, kalendarz: k), [Dzien(2026, 12, 3)])
        Check.equal("urlop 9–11 (koniec o północy nie liczy 12.)", Terminy.dni(urlop, kalendarz: k),
                    [Dzien(2026, 12, 9), Dzien(2026, 12, 10), Dzien(2026, 12, 11)])
        Check.equal("lot przez północ — dwa dni", Terminy.dni(lot, kalendarz: k), [Dzien(2026, 12, 29), Dzien(2026, 12, 30)])
        Check.equal("do północy — jeden dzień", Terminy.dni(doPolnocy, kalendarz: k), [Dzien(2026, 12, 5)])

        Check.equal("godzina spotkania", Terminy.godzina(spotkanie, dzien: Dzien(2026, 12, 3), kalendarz: k), "09:30")
        Check.equal("urlop — cały dzień", Terminy.godzina(urlop, dzien: Dzien(2026, 12, 10), kalendarz: k), "cały dzień")
        Check.equal("lot drugiego dnia — do 02:00", Terminy.godzina(lot, dzien: Dzien(2026, 12, 30), kalendarz: k), "do 02:00")

        let dni = Terminy.wedlugDni([spotkanie, urlop, lot, Termin(tytul: "Kawa", poczatek: data(10, 8), koniec: data(10, 9),
                                                                    calyDzien: false, kalendarz: "dom")],
                                    od: Dzien(2026, 11, 30), do: Dzien(2026, 12, 29), kalendarz: k)
        Check.equal("10 grudnia: najpierw całodniowe, potem godziny", dni[Dzien(2026, 12, 10)]?.map(\.tytul), ["Urlop", "Kawa"])
        Check.equal("poza zakresem nic", dni[Dzien(2026, 12, 30)] == nil, true)
        Check.equal("lot w ostatnim dniu zakresu", dni[Dzien(2026, 12, 29)]?.map(\.tytul), ["Lot"])

        let wiele = ["a", "b", "a", "c", "d"].map { Termin(tytul: $0, poczatek: data(1), koniec: data(1, 1), calyDzien: false, kalendarz: $0) }
        Check.equal("kropki: różne kalendarze, najwyżej trzy", Terminy.kropki(wiele), ["a", "b", "c"])

        Check.that("kalendarze świąt rozpoznane", ["Święta w Polsce", "Holidays in Poland", "Polskie święta"].allSatisfy(Terminy.kalendarzSwiat))
        Check.that("zwykłe kalendarze nie", !["Praca", "Dom", "Urodziny", "Rodzina"].contains(where: Terminy.kalendarzSwiat))
    }

    Check.suite("Kalendarz: lista „Dziś i jutro” pod miesiącem") {
        var k = Calendar(identifier: .gregorian)
        k.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        func data(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
            k.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
        }
        func t(_ tytul: String, _ d: Int, _ h: Int) -> Termin {
            Termin(tytul: tytul, poczatek: data(d, h), koniec: data(d, h + 1), calyDzien: false, kalendarz: "praca")
        }
        let dzis = Dzien(2026, 12, 9), jutro = Dzien(2026, 12, 10)

        Check.equal("nic dziś i jutro — jeden wiersz", Terminy.agenda([:], dzis: dzis, jutro: jutro), [.pusto])
        let a = Terminy.agenda([dzis: [t("Kawa", 9, 8)]], dzis: dzis, jutro: jutro)
        Check.equal("dziś z wydarzeniem, jutro puste", a, [
            .naglowek(tytul: "Dziś", dzien: dzis), .termin(t("Kawa", 9, 8), dzien: dzis),
            .naglowek(tytul: "Jutro", dzien: jutro), .brak(dzien: jutro),
        ])
        let duzo = (8..<14).map { t("Spotkanie \($0)", 10, $0) }
        let b = Terminy.agenda([jutro: duzo], dzis: dzis, jutro: jutro)
        Check.equal("najwyżej \(Terminy.wAgendzie) wydarzenia dnia, reszta zbiorczo",
                    b.filter { if case .termin = $0 { return true } else { return false } }.count, Terminy.wAgendzie)
        Check.equal("„i jeszcze 2”", b.last, .wiecej(2, dzien: jutro))
        Check.equal("klik w wydarzenie otwiera jego dzień", WierszAgendy.termin(t("Kawa", 10, 8), dzien: jutro).dzien, jutro)
        Check.that("podpowiedź o zgodzie nie ma dnia", WierszAgendy.zgoda.dzien == nil)

        Check.that("zakończone — przygaszone", Terminy.minelo(t("Kawa", 9, 8), teraz: data(9, 12)))
        Check.that("trwające nie", !Terminy.minelo(t("Kawa", 9, 8), teraz: data(9, 8, 30)))
        let caly = Termin(tytul: "Urlop", poczatek: data(9), koniec: data(10), calyDzien: true, kalendarz: "dom")
        Check.that("całodniowe trwa do końca dnia", !Terminy.minelo(caly, teraz: data(9, 23)))
    }
}
