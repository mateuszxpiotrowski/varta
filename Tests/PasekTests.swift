import Foundation
import Carbon.HIToolbox
import CoreGraphics

/// Reguły paska. Każde sprawdzenie odpowiada błędowi, który kiedyś był widoczny na ekranie.
func pasekTests() {
    let ekran = CGRect(x: 0, y: 0, width: 1680, height: 1050)

    Check.suite("Schowany Dock: okna nie wchodzą pod pasek") {
        let ekran = CGRect(x: 0, y: 0, width: 1680, height: 1050)
        func p(_ o: CGRect, _ rozmiar: Bool = true) -> CGRect? {
            DolEkranu.poprawka(okno: o, ekran: ekran, wysokoscPaska: 50, mozeZmienicRozmiar: rozmiar)
        }
        Check.equal("zmaksymalizowane — kończy się nad paskiem",
                    p(CGRect(x: 0, y: 0, width: 1680, height: 1050)), CGRect(x: 0, y: 0, width: 1680, height: 1000))
        Check.equal("macOS zostawia 4 pt przy schowanym Docku — też",
                    p(CGRect(x: 0, y: 0, width: 1680, height: 1046)), CGRect(x: 0, y: 0, width: 1680, height: 1000))
        Check.equal("dolna połowa (kafelek)",
                    p(CGRect(x: 0, y: 525, width: 840, height: 525)), CGRect(x: 0, y: 525, width: 840, height: 475))
        Check.that("już nad paskiem — bez zmian", p(CGRect(x: 0, y: 0, width: 1680, height: 1000)) == nil)
        Check.that("położone ręcznie częściowo pod paskiem — zostaje", p(CGRect(x: 100, y: 600, width: 800, height: 420)) == nil)
        Check.that("wysunięte poza dół ekranu — zostaje", p(CGRect(x: 100, y: 700, width: 800, height: 500)) == nil)
        Check.equal("bez zmiany rozmiaru — podniesione",
                    p(CGRect(x: 200, y: 650, width: 400, height: 400), false), CGRect(x: 200, y: 600, width: 400, height: 400))
        Check.equal("za niskie po przycięciu — podniesione",
                    p(CGRect(x: 200, y: 960, width: 400, height: 90)), CGRect(x: 200, y: 910, width: 400, height: 90))
        let drugi = CGRect(x: 1680, y: 0, width: 1920, height: 1080)
        Check.equal("drugi monitor — liczy się jego dół",
                    DolEkranu.poprawka(okno: CGRect(x: 1680, y: 0, width: 1920, height: 1080), ekran: drugi,
                                       wysokoscPaska: 50, mozeZmienicRozmiar: true),
                    CGRect(x: 1680, y: 0, width: 1920, height: 1030))
        Check.that("okno z innego ekranu — nie to", DolEkranu.poprawka(okno: CGRect(x: 0, y: 0, width: 1680, height: 1050),
                                                                         ekran: drugi, wysokoscPaska: 50, mozeZmienicRozmiar: true) == nil)
    }

    Check.suite("Zasobnik: strzałka ˄ ze schowanymi ikonami") {
        typealias I = IkonaZasobnika
        let wszystkie: Set<I> = Set(I.allCases)
        let nic = I.podzial(dostepne: wszystkie, schowane: [])
        Check.equal("domyślnie wszystkie na pasku, w stałej kolejności", nic.naPasku, [.nieUsypiaj, .siec, .glosnosc, .bateria])
        Check.that("i bez strzałki", nic.podStrzalka.isEmpty)
        let dwie = I.podzial(dostepne: wszystkie, schowane: ["bateria", "nieUsypiaj"])
        Check.equal("schowane znikają z paska", dwie.naPasku, [.siec, .glosnosc])
        Check.equal("i są pod strzałką w tej samej kolejności", dwie.podStrzalka, [.nieUsypiaj, .bateria])
        let bezBaterii = I.podzial(dostepne: [.siec, .glosnosc], schowane: ["bateria"])
        Check.that("schowana, ale niedostępna (Mac bez baterii) — strzałki nie ma", bezBaterii.podStrzalka.isEmpty)
        let obce = I.podzial(dostepne: wszystkie, schowane: ["zegar"])
        Check.equal("nieznany zapis nic nie psuje", obce.naPasku.count, 4)
    }

    Check.suite("Przeciąganie: kolejność przypiętych") {
        func w(_ l: [String], _ e: String, _ c: String?) -> [String] {
            KolejnoscPrzypietych.wstaw(l, e, przed: c, rowne: ==)
        }
        let l = ["A", "B", "C", "D"]
        Check.equal("nowa aplikacja przed ikoną, na którą upadła", w(l, "X", "C"), ["A", "B", "X", "C", "D"])
        Check.equal("nowa w puste miejsce — na końcu", w(l, "X", nil), ["A", "B", "C", "D", "X"])
        Check.equal("przypięta w lewo", w(l, "D", "B"), ["A", "D", "B", "C"])
        Check.equal("przypięta w prawo — staje przed celem", w(l, "A", "D"), ["B", "C", "A", "D"])
        Check.equal("przypięta w puste miejsce — na koniec", w(l, "B", nil), ["A", "C", "D", "B"])
        Check.equal("upuszczona na siebie — bez zmian", w(l, "C", "C"), l)
        Check.equal("nieznany cel — na końcu", w(l, "X", "Q"), ["A", "B", "C", "D", "X"])
        Check.equal("bez duplikatów", w(l, "B", "B").count, 4)
        let wielkie = KolejnoscPrzypietych.wstaw(["/Apps/Safari.app"], "/apps/safari.app", przed: nil,
                                                 rowne: { $0.lowercased() == $1.lowercased() })
        Check.equal("ta sama aplikacja pod inną ścieżką — zostaje zapisana postać", wielkie, ["/Apps/Safari.app"])
        Check.that("aplikacja .app przypina się", KolejnoscPrzypietych.czyAplikacja(URL(fileURLWithPath: "/Applications/Safari.app")))
        Check.that("dokument nie", !KolejnoscPrzypietych.czyAplikacja(URL(fileURLWithPath: "/tmp/notatka.txt")))
    }

    Check.suite("Okna-duchy nie trafiają na pasek") {
        Check.that("bezimienna ramka 500×500 poza ekranem odpada",
                   !Reguly.oknoPrawdziwe(naEkranie: false, tytul: "", znaneAX: false))
        Check.that("okno na ekranie zostaje nawet bez tytułu",
                   Reguly.oknoPrawdziwe(naEkranie: true, tytul: "", znaneAX: false))
        Check.that("zminimalizowane z tytułem zostaje",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "bez nazwy", znaneAX: false))
        Check.that("zminimalizowane bez tytułu ratuje Dostępność",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "", znaneAX: true))
        Check.that("okno schowane przez aplikację (bez biurka) odpada mimo tytułu",
                   !Reguly.oknoPrawdziwe(naEkranie: false, tytul: "Claude", znaneAX: false,
                                         axOdpowiedzialo: true, naBiurku: false))
        Check.that("okno schowane odpada nawet znane Dostępności",
                   !Reguly.oknoPrawdziwe(naEkranie: false, tytul: "", znaneAX: true, naBiurku: false))
        Check.that("okno na innym biurku zostaje",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "Claude", znaneAX: false, naBiurku: true))
        Check.that("okno zminimalizowane zostaje, nawet gdyby system nie podał biurka",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "", znaneAX: true, naBiurku: false,
                                        zminimalizowane: true))
        Check.that("bez Dostępności: poza ekranem na bieżącym biurku — zminimalizowane",
                   Reguly.zminimalizowaneBezAX(naEkranie: false, pelnyEkran: false, naInnymBiurku: false))
        Check.that("bez Dostępności: okno pełnoekranowe poza ekranem (Chrome) — nie zminimalizowane",
                   !Reguly.zminimalizowaneBezAX(naEkranie: false, pelnyEkran: true, naInnymBiurku: nil))
        Check.that("bez Dostępności: okno na innym biurku — nie zminimalizowane",
                   !Reguly.zminimalizowaneBezAX(naEkranie: false, pelnyEkran: false, naInnymBiurku: true))
        Check.that("okno na ekranie nigdy nie jest zminimalizowane",
                   !Reguly.zminimalizowaneBezAX(naEkranie: true, pelnyEkran: false, naInnymBiurku: false))
        Check.that("bez odpowiedzi systemu o biurko działa dawna reguła",
                   Reguly.oknoPrawdziwe(naEkranie: false, tytul: "Claude", znaneAX: false, naBiurku: nil))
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
        Check.that("pojedynczy odczyt w trakcie przejścia nie kończy pełnego ekranu",
                   !Reguly.wyjsciePotwierdzone(po: 0) && !Reguly.wyjsciePotwierdzone(po: 0.4))
        Check.that("odczyt powtórzony po zwłoce już tak", Reguly.wyjsciePotwierdzone(po: Reguly.zwlokaWyjscia))
        Check.equal("pierwsze ponowne wystawienie paska od razu", Reguly.przerwaPrzedProba(nieudane: 0), 0)
        Check.equal("po nieudanym — 4 s", Reguly.przerwaPrzedProba(nieudane: 1), 4)
        Check.equal("potem coraz rzadziej", Reguly.przerwaPrzedProba(nieudane: 3), 16)
        Check.equal("najwyżej co minutę", Reguly.przerwaPrzedProba(nieudane: 40), 60)
        Check.equal("rysowany pasek zostawiamy w spokoju",
                    Reguly.naprawaPaska(rysowany: true, naBiezacymBiurku: false, proba: 1), .nic)
        Check.equal("pasek przypisany do innego biurka — dopisać do bieżącego",
                    Reguly.naprawaPaska(rysowany: false, naBiezacymBiurku: false, proba: 0), .dodajDoBiurka)
        Check.equal("na dobrym biurku albo nie wiadomo — wystawić od nowa",
                    Reguly.naprawaPaska(rysowany: false, naBiezacymBiurku: nil, proba: 0), .wystawOdNowa)
        Check.equal("pierwsza próba nie pomogła — nowe okno",
                    Reguly.naprawaPaska(rysowany: false, naBiezacymBiurku: true, proba: 1), .noweOkno)
        Check.equal("nowe okno tylko raz",
                    Reguly.naprawaPaska(rysowany: false, naBiezacymBiurku: false, proba: 2), .dodajDoBiurka)
    }

    Check.suite("Przełączenie na okno: kiedy powtórzyć") {
        func ponowic(_ naEkranie: Bool?, schowana: Bool = false, teraz: pid_t?) -> Bool {
            Reguly.ponowicPrzelaczenie(naEkranie: naEkranie, schowana: schowana, cel: 7, przedtem: 3, teraz: teraz)
        }
        Check.that("okno już na ekranie — nie", !ponowic(true, teraz: 7))
        Check.that("dalej poprzednia aplikacja — tak", ponowic(false, teraz: 3))
        Check.that("aplikacja aktywna, ale okna nie widać — tak", ponowic(false, teraz: 7))
        Check.that("użytkownik poszedł do trzeciej aplikacji — nie", !ponowic(false, teraz: 9))
        Check.that("okno zamknięte — nie", !ponowic(nil, teraz: 3))
        Check.that("aplikacja schowana drugim kliknięciem — nie", !ponowic(false, schowana: true, teraz: 3))
    }

    Check.suite("Skróty globalne: co wolno zarejestrować") {
        Check.that("sama litera — nie (zabrałaby ją polom tekstowym)",
                   !Reguly.skrotBezpieczny(kod: kVK_ANSI_A, modyfikatory: 0))
        Check.that("litera z samym ⇧ — nie", !Reguly.skrotBezpieczny(kod: kVK_ANSI_A, modyfikatory: shiftKey))
        Check.that("⌃⌥ + litera — tak", Reguly.skrotBezpieczny(kod: kVK_ANSI_A, modyfikatory: controlKey | optionKey))
        Check.that("sam klawisz funkcyjny — tak", Reguly.skrotBezpieczny(kod: kVK_F5, modyfikatory: 0))
    }

    Check.suite("Klawisz Spotlight: przemapowanie tylko własne") {
        typealias M = [[String: UInt64]]
        let s = Reguly.zrodloMapowania, c = Reguly.celMapowania
        let szukaj: UInt64 = 0x0C_0000_0221, f18: UInt64 = 0x07_0000_006D, f19: UInt64 = 0x07_0000_006E
        let cmdOpt: M = [[s: 0x7_0000_00E3, c: 0x7_0000_00E2]]
        Check.equal("dokłada swój wpis i zostawia cudze (np. zamianę ⌘ i ⌥ tej klawiatury)",
                    Reguly.zMapowaniem(cmdOpt, z: szukaj, na: f18), cmdOpt + [[s: szukaj, c: f18]])
        Check.equal("drugie dołożenie niczego nie dubluje",
                    Reguly.zMapowaniem(cmdOpt + [[s: szukaj, c: f18]], z: szukaj, na: f18), cmdOpt + [[s: szukaj, c: f18]])
        Check.that("własne przemapowanie klawisza Spotlight (na F19) zostaje nietknięte",
                   Reguly.zMapowaniem([[s: szukaj, c: f19]], z: szukaj, na: f18) == nil)
        Check.equal("zdejmuje tylko swój wpis", Reguly.bezMapowania(cmdOpt + [[s: szukaj, c: f18]], z: szukaj, na: f18), cmdOpt)
        Check.equal("cudzego przemapowania tego klawisza nie zdejmuje",
                    Reguly.bezMapowania([[s: szukaj, c: f19]], z: szukaj, na: f18), [[s: szukaj, c: f19]])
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

/// Przełącznik okien ⌥Tab.
func przelacznikTests() {
    Check.suite("Przełącznik okien: kolejność i strzałki") {
        typealias O = NawigacjaPrzelacznika.Okno
        let okna = [O(id: 10, pid: 1, indeksWAplikacji: 0), O(id: 11, pid: 1, indeksWAplikacji: 1),
                    O(id: 20, pid: 2, indeksWAplikacji: 0), O(id: 30, pid: 3, indeksWAplikacji: 0),
                    O(id: 31, pid: 3, indeksWAplikacji: 1)]
        // Na ekranie: 20 na wierzchu, pod nim 10. Reszta na innych biurkach / w Docku.
        let k = NawigacjaPrzelacznika.uloz(okna, warstwy: [999, 20, 10], aplikacje: [3, 2, 1])
        Check.equal("okna z ekranu od wierzchu, potem reszta wg ostatnio używanych aplikacji",
                    k, [20, 10, 30, 31, 11])
        Check.equal("⌥Tab zaczyna od poprzedniego okna", NawigacjaPrzelacznika.start(liczba: 5, wstecz: false), 1)
        Check.equal("⌥⇧Tab zaczyna od ostatniego", NawigacjaPrzelacznika.start(liczba: 5, wstecz: true), 4)
        Check.equal("jedno okno — zaznaczone ono", NawigacjaPrzelacznika.start(liczba: 1, wstecz: false), 0)
        Check.equal("aktywna aplikacja bez okna na wierzchu — szybkie ⌘Tab do pierwszego okna",
                    NawigacjaPrzelacznika.start(liczba: 5, wstecz: false, pierwszaZAktywnej: false), 0)
        Check.equal("… a ⇧ dalej od ostatniego",
                    NawigacjaPrzelacznika.start(liczba: 5, wstecz: true, pierwszaZAktywnej: false), 4)
        Check.equal("Tab za ostatnim wraca na początek", NawigacjaPrzelacznika.krok(4, o: 1, z: 5), 0)
        Check.equal("← przed pierwszym idzie na koniec", NawigacjaPrzelacznika.krok(0, o: -1, z: 5), 4)
    }

    Check.suite("Przełącznik okien: świeża lista okien") {
        // Aplikacja 1 miała okno 10; użytkownik otworzył 12 (⌘N) i zamknął 11 — AppModel jeszcze nie wie.
        let u = NawigacjaPrzelacznika.uzupelnij(
            znane: [1: [10, 11], 2: [20]], istniejace: [10, 12, 20, 99],
            naEkranie: [(12, 1), (10, 1), (99, 7)], aplikacje: [1, 2])
        Check.equal("nowe okno na ekranie dochodzi, zamknięte wypada", u[1], [10, 12])
        Check.equal("pozostałe aplikacje bez zmian", u[2], [20])
        Check.that("okno spoza aplikacji z paska (np. samej Varty) nie dochodzi", u[7] == nil)
        let pusta = NawigacjaPrzelacznika.uzupelnij(znane: [3: [30]], istniejace: [], naEkranie: [], aplikacje: [3])
        Check.that("aplikacja, której wszystkie okna zamknięto, wypada z listy okien", pusta[3] == nil)
    }

    Check.suite("Przełącznik okien: karuzela kół") {
        typealias K = KaruzelaPrzelacznika
        Check.equal("pięć kół przy wielu oknach", K.zakres(liczba: 12), -2...2)
        Check.equal("trzy okna — każde raz", K.zakres(liczba: 3), -1...1)
        Check.equal("dwa okna — następne po prawej", K.zakres(liczba: 2), 0...1)
        Check.equal("jedno okno — samo na środku", K.zakres(liczba: 1), 0...0)
        Check.equal("miejsce przed pierwszym to ostatnie okno", K.indeks(-1, liczba: 7), 6)
        Check.equal("po ostatnim wraca pierwsze", K.indeks(7, liczba: 7), 0)
        Check.that("środkowe koło największe, malejące ku brzegom",
                   K.promien(0) > K.promien(1) && K.promien(1) > K.promien(2) && K.promien(-1) == K.promien(1))
        Check.that("symetrycznie", K.x(-2) == -K.x(2))
        func brzeg(_ i: Int) -> Double {
            let a = Double(i), b = Double(i + 1)
            let prawyBrzegA: Double = K.x(a) + K.promien(a)
            let lewyBrzegB: Double = K.x(b) - K.promien(b)
            return lewyBrzegB - prawyBrzegA
        }
        let brzegi = [brzeg(0), brzeg(1)]
        Check.that("w spoczynku równe odstępy między brzegami", brzegi.allSatisfy { abs($0 - K.odstep) < 1e-9 },
                   brzegi.description)
        Check.equal("skraj w pół drogi do zniknięcia", K.widocznosc(2.5, zakres: -2...2), 0.5)
    }

    Check.suite("Przełącznik okien: ruch kół") {
        typealias K = KaruzelaPrzelacznika
        let r = RuchKaruzeli()
        r.resetuj(cel: 1, zakres: -2...2)
        Check.equal("po starcie pięć kół na miejscach", r.krok(teraz: 0).map(\.p), [-2, -1, 0, 1, 2])
        Check.that("w spoczynku nic się nie rusza", !r.trwa)
        r.przesun(na: 2, teraz: 0)                    // Tab
        let poChwili = Dictionary(uniqueKeysWithValues: (1...3).map { i in r.krok(teraz: Double(i) / 120) }.last!.map { ($0.v, $0.p) })
        Check.equal("ciecz łączy nowe główne z dawnym", r.poprzednie, 1)
        Check.that("reszta rusza od razu, dawne główne chwilę później",
                   poChwili[4]! < 3 && poChwili[0]! < -1 && poChwili[1]! == 0, "\(poChwili)")
        // Najmniejsze odstępy między brzegami w trakcie ruchu: dawnego i nowego głównego
        // (tu łączy je „ciecz") i wszystkich pozostałych sąsiadów.
        var wParze = Double.infinity, poza = Double.infinity
        var t = 0.025
        while t < 1.2 {
            let kola = r.krok(teraz: t)
            for (a, b) in zip(kola, kola.dropFirst()) {
                let prawyA: Double = K.x(a.p) + K.promien(a.p, zakres: -2...2)
                let lewyB: Double = K.x(b.p) - K.promien(b.p, zakres: -2...2)
                if a.v == 1 && b.v == 2 { wParze = min(wParze, lewyB - prawyA) } else { poza = min(poza, lewyB - prawyA) }
            }
            t += 1.0 / 120
        }
        Check.that("nowe główne dojeżdża do dawnego bliżej niż w spoczynku (mostek cieczy)",
                   wParze < K.odstep - 8, "\(wParze)")
        Check.that("ale miniatury nie wjeżdżają jedna na drugą", wParze > 0, "\(wParze)")
        Check.that("pozostałe jadą równo: odstęp jak w spoczynku, ciecz ich nie łączy",
                   poza > K.odstep - 0.5, "\(poza)")
        let koniec = r.krok(teraz: 1.3)
        Check.equal("po ruchu znowu pięć kół, przesuniętych o jedno w lewo", koniec.map(\.v), [0, 1, 2, 3, 4])
        Check.that("i stoją na miejscach", koniec.map(\.p).enumerated().allSatisfy { abs($1 - Double($0 - 2)) < 0.01 })
        Check.that("wyjeżdżające z lewej zniknęło", !koniec.contains { $0.v == -1 })

        // Kilka Tab, zanim panel się pokazał: karuzela stoi na starcie i jedzie od razu o dwa.
        let d = RuchKaruzeli()
        d.resetuj(cel: 0, zakres: -2...2)
        _ = d.krok(teraz: 0)
        d.przesun(na: 2, teraz: 0)
        var t2 = 0.0
        while t2 < 2 { t2 += 1.0 / 120; _ = d.krok(teraz: t2) }
        Check.that("ruch był liczony w klatkach", d.klatkiRuchu > 20, "\(d.klatkiRuchu)")
        let poDwoch = d.krok(teraz: 2.1)
        Check.equal("skok o dwa: pięć kół wokół nowego środka", poDwoch.map(\.v), [0, 1, 2, 3, 4])
        Check.that("i stoją na miejscach", poDwoch.map(\.p).enumerated().allSatisfy { abs($1 - Double($0 - 2)) < 0.01 })
        d.resetuj(cel: 2, zakres: -2...2)
        Check.equal("nowe przełączanie zeruje licznik klatek", d.klatkiRuchu, 0)

        // Kropla cieczy za kołem.
        let o = RuchKaruzeli()
        o.resetuj(cel: 0, zakres: -2...2)
        Check.that("w spoczynku kropla pod kołem", o.krok(teraz: 0).allSatisfy { $0.ogon == $0.p })
        o.przesun(na: 1, teraz: 0)
        var zTylu = 0.0, przed = 0.0, uInnych = 0.0, t3 = 0.0
        while t3 < 3 {
            t3 += 1.0 / 120
            for k in o.krok(teraz: t3) {
                if k.v == 0 {   // dawne główne, jedzie w lewo
                    zTylu = max(zTylu, k.ogon - k.p)
                    przed = max(przed, k.p - k.ogon)
                } else {
                    uInnych = max(uInnych, abs(k.ogon - k.p))
                }
            }
        }
        Check.that("w ruchu w lewo kropla dawnego głównego zostaje z prawej (ku nowemu), o mniej więcej pół miejsca",
                   zTylu > 0.4 && zTylu <= RuchKaruzeli.najdluzszyOgon, "\(zTylu)")
        Check.that("pozostałe koła bez kropli", uInnych < 1e-9, "\(uInnych)")
        Check.that("a gdy koło staje, lekko je przeskakuje", przed > 0.005 && przed < 0.1, "\(przed)")
        Check.that("po ruchu kropla znowu pod kołem", o.krok(teraz: 3.01).allSatisfy { abs($0.ogon - $0.p) < 0.001 })
        Check.that("i nic się już nie rusza", !o.trwa)
        o.przesun(na: 0, teraz: 3.1)                 // ←
        Check.equal("po ← ciecz łączy główne z tym, które było główne (po prawej)", o.poprzednie, 1)
        let poStrzalce = o.krok(teraz: 3.1 + 1.0 / 60)
        Check.that("i ono rusza ostatnie", abs(poStrzalce.first { $0.v == 1 }!.p) < 1e-6 && poStrzalce.first { $0.v == 0 }!.p > -0.99,
                   "\(poStrzalce)")
    }

    Check.suite("Przełącznik okien: barwa cieczy z ikony") {
        func ikona(_ rysuj: (CGContext) -> Void) -> CGImage {
            let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            rysuj(c)
            return c.makeImage()!
        }
        let calosc = CGRect(x: 0, y: 0, width: 64, height: 64)
        let czerwona = BarwaCieczy.przewazajaca(ikona { c in
            c.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1); c.fill(calosc)
        })
        Check.that("czerwona ikona — czerwień", czerwona.map { ($0.h < 0.03 || $0.h > 0.97) && $0.s > 0.8 } ?? false,
                   "\(String(describing: czerwona))")
        let zPaskiem = BarwaCieczy.przewazajaca(ikona { c in
            c.setFillColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1); c.fill(calosc)
            c.setFillColor(red: 0.1, green: 0.4, blue: 0.95, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 64, height: 16))
        })
        Check.that("szara z niebieskim paskiem — niebieska, szarość się nie liczy",
                   zPaskiem.map { abs($0.h - 0.6) < 0.04 } ?? false, "\(String(describing: zPaskiem))")
        Check.equal("szara — bez barwy", BarwaCieczy.przewazajaca(ikona { c in
            c.setFillColor(red: 0.5, green: 0.5, blue: 0.52, alpha: 1); c.fill(calosc)
        }), nil)
        Check.equal("przezroczysta — bez barwy", BarwaCieczy.przewazajaca(ikona { _ in }), nil)
        Check.equal("bez barwy — grafit", BarwaCieczy.cieczy(nil), BarwaCieczy.neutralna)
        let blada = BarwaCieczy.cieczy(.init(h: 0.3, s: 0.2, b: 0.4))
        Check.that("blada podbita, żeby ciecz było widać", blada.h == 0.3 && blada.s >= 0.45 && blada.b >= 0.7)
        let jaskrawa = BarwaCieczy.cieczy(.init(h: 0.1, s: 1, b: 1))
        Check.that("jaskrawa przygaszona", jaskrawa.s <= 0.82 && jaskrawa.b <= 0.92)
    }

    Check.suite("Miniatury: ocena zrzutu okna") {
        func obraz(_ w: Int, _ h: Int, _ rysuj: (CGContext) -> Void) -> CGImage {
            let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            rysuj(c)
            return c.makeImage()!
        }
        let przezroczysty = obraz(200, 120) { _ in }
        let czarny = obraz(200, 120) { $0.setFillColor(CGColor(gray: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 120)) }
        let terminal = obraz(200, 120) {
            $0.setFillColor(CGColor(gray: 0, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
            $0.setFillColor(CGColor(gray: 0.9, alpha: 1))
            for i in 0..<6 { $0.fill(CGRect(x: 6, y: 10 + i * 16, width: 90, height: 5)) }
        }
        let bialy = obraz(200, 120) { $0.setFillColor(CGColor(gray: 1, alpha: 1)); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 120)) }
        Check.equal("przezroczysty — pusty", OcenaZrzutu.ocen(przezroczysty), .pusty)
        Check.equal("jednolicie czarny — czarny", OcenaZrzutu.ocen(czarny), .czarny)
        Check.equal("ciemne okno z tekstem — dobre", OcenaZrzutu.ocen(terminal), .dobry)
        Check.equal("jasne okno — dobre", OcenaZrzutu.ocen(bialy), .dobry)
        Check.equal("piksel — pusty", OcenaZrzutu.ocen(obraz(1, 1) { _ in }), .pusty)
        Check.equal("duże okno zmniejszone do wysokości koła", OcenaZrzutu.rozmiar(okna: CGSize(width: 2880, height: 1800)),
                    CGSize(width: 672, height: 420))
        Check.equal("małego nie powiększa", OcenaZrzutu.rozmiar(okna: CGSize(width: 300, height: 200)),
                    CGSize(width: 300, height: 200))
    }

    Check.suite("Przełącznik okien: aplikacje bez okien") {
        let b = NawigacjaPrzelacznika.bezOkien([5, 6, 7], aktywna: 6, aplikacje: [6, 7, 1, 5])
        Check.equal("aktywna bez okien na początku", b.przed, [6])
        Check.equal("reszta na końcu od ostatnio używanej", b.po, [7, 5])
        let n = NawigacjaPrzelacznika.bezOkien([8, 9], aktywna: 1, aplikacje: [])
        Check.equal("aktywna z oknami — nic przed", n.przed, [])
        Check.equal("nieznane kolejnością — w kolejności podanej", n.po, [8, 9])
    }
}
