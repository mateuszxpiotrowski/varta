import Foundation

func gronoTests() {
    Check.suite("Podgląd okien: rozkład grona") {
        typealias G = GronoOkien
        Check.equal("bez okien — nic", G.promienie(liczba: 0), [])
        let r3 = G.promienie(liczba: 3)
        Check.that("okno na wierzchu największe", r3[0] > r3[1] && r3[1] == r3[2], "\(r3)")
        Check.that("przy wielu oknach koła mniejsze", G.promienie(liczba: 12)[1] < G.promienie(liczba: 4)[1])

        var nachodza: [String] = []
        var wysokieNizSzerokie: [Int] = []
        for n in 1...24 {
            let r = G.promienie(liczba: n)
            let s = G.uklad(r)
            for i in 0..<n {
                for j in (i + 1)..<max(i + 1, n) {
                    let d = hypot(s[i].x - s[j].x, s[i].y - s[j].y)
                    if d < r[i] + r[j] + G.odstep - 1e-6 { nachodza.append("n=\(n): \(i)–\(j) \(d)") }
                }
            }
            let o = G.obrys(liczba: n)
            if n > 1 && o.wysokosc > o.szerokosc { wysokieNizSzerokie.append(n) }
            let dol = s.indices.map { s[$0].y - r[$0] }.min()!
            let lewo = s.indices.map { s[$0].x - r[$0] }.min()!
            if abs(dol) > 1e-9 || abs(lewo + o.szerokosc / 2) > 1e-9 { nachodza.append("n=\(n): początek układu nie na środku dołu") }
        }
        Check.that("koła nigdy na siebie nie nachodzą (z odstępem), początek na środku dołu",
                   nachodza.isEmpty, nachodza.prefix(3).joined(separator: "; "))
        Check.that("grono szersze niż wyższe", wysokieNizSzerokie.isEmpty, "\(wysokieNizSzerokie)")
        let trzy = G.uklad(r3)
        Check.that("trzy okna — w rzędzie, największe pośrodku",
                   trzy.allSatisfy { abs($0.y - trzy[0].y) < 1e-6 } && abs(trzy[0].x) < 1e-6, "\(trzy)")
        let r8 = G.promienie(liczba: 8)
        Check.that("osiem okien — w dwóch rzędach, nie w długim pasie",
                   G.obrys(liczba: 8).szerokosc < 6 * (2 * r8[1] + G.odstep), "\(G.obrys(liczba: 8))")
        Check.equal("ten sam układ za każdym razem", G.uklad(r8), G.uklad(r8))

        Check.equal("1", G.opis(liczba: 1), "1 okno")
        Check.equal("3", G.opis(liczba: 3), "3 okna")
        Check.equal("5", G.opis(liczba: 5), "5 okien")
        Check.equal("12", G.opis(liczba: 12), "12 okien")
        Check.equal("22", G.opis(liczba: 22), "22 okna")
    }

    Check.suite("Podgląd Wiadomości: kółeczka rozmów w gronie") {
        typealias G = GronoOkien
        Check.equal("same okna — jak dotąd", G.promienie(okien: 3, rozmow: 0), G.promienie(liczba: 3))
        Check.equal("same rozmowy", G.promienie(okien: 0, rozmow: 2), [G.promienRozmowy, G.promienRozmowy])
        let r = G.promienie(okien: 2, rozmow: 3)
        Check.that("rozmowy za oknami i mniejsze od nich",
                   r.count == 5 && r[2...].allSatisfy { $0 == G.promienRozmowy } && r[..<2].allSatisfy { $0 > G.promienRozmowy },
                   "\(r)")
        var nachodza: [String] = []
        for okien in 0...8 {
            for rozmow in 0...6 where okien + rozmow > 0 {
                let r = G.promienie(okien: okien, rozmow: rozmow)
                let s = G.uklad(r)
                for i in r.indices {
                    for j in r.indices where j > i {
                        let d = hypot(s[i].x - s[j].x, s[i].y - s[j].y)
                        if d < r[i] + r[j] + G.przerwa(r[i], r[j]) - 1e-6 { nachodza.append("\(okien)+\(rozmow): \(i)–\(j)") }
                    }
                }
                let o = G.obrys(liczba: okien, rozmow: rozmow)
                let dol = s.indices.map { s[$0].y - r[$0] }.min()!
                if abs(dol) > 1e-9 || o.szerokosc <= 0 { nachodza.append("\(okien)+\(rozmow): obrys") }
            }
        }
        Check.that("okna i rozmowy razem nie nachodzą na siebie", nachodza.isEmpty, nachodza.prefix(3).joined(separator: "; "))
        Check.equal("między oknami odstęp jak dotąd", G.przerwa(50, 38), G.odstep)
        Check.equal("przy kółeczku rozmowy mniejszy", G.przerwa(50, G.promienRozmowy), G.odstepRozmowy)
        Check.that("rozmowy powiększają obrys",
                   G.obrys(liczba: 2, rozmow: 3).szerokosc > G.obrys(liczba: 2).szerokosc)

        Check.equal("1", G.opisRozmow(liczba: 1), "1 rozmowa")
        Check.equal("3", G.opisRozmow(liczba: 3), "3 rozmowy")
        Check.equal("5", G.opisRozmow(liczba: 5), "5 rozmów")
        Check.equal("12", G.opisRozmow(liczba: 12), "12 rozmów")
        Check.equal("22", G.opisRozmow(liczba: 22), "22 rozmowy")
    }

    Check.suite("Podgląd okien: ruch grona") {
        typealias G = GronoOkien
        func cele(_ n: Int) -> [(id: Int, x: Double, y: Double, r: Double)] {
            let r = G.promienie(liczba: n)
            return zip(G.uklad(r), r).enumerated().map { i, p in (id: 100 + i, x: p.0.x, y: p.0.y, r: p.1) }
        }
        let ruch = RuchGrona()
        let zrodlo = PunktGrona(x: -40, y: -60)
        ruch.ustaw(cele(6), teraz: 0, zrodlo: zrodlo)
        let start = ruch.krok(teraz: 0)
        Check.that("na otwarcie wszystkie u ikony, małe",
                   start.allSatisfy { abs($0.x - zrodlo.x) < G.dryf + 0.01 && abs($0.y - zrodlo.y) < G.dryf + 0.01 && $0.r < 20 },
                   "\(start.map { ($0.x, $0.y, $0.r) })")
        let poChwili = Dictionary(uniqueKeysWithValues: (1...6).map { ruch.krok(teraz: Double($0) / 120) }.last!.map { ($0.id, $0.y) })
        Check.that("wypływają po kolei: pierwsze już w drodze, ostatnie jeszcze czeka",
                   poChwili[100]! > zrodlo.y + G.dryf && abs(poChwili[105]! - zrodlo.y) <= G.dryf + 0.01, "\(poChwili)")

        // Kilkanaście sekund dryfu: miniatury nigdy na siebie nie wchodzą, a ciecz raz łączy
        // sąsiadów, raz nie (odstęp przechodzi przez próg mostka, ok. 25 pt).
        var najmniejszy = Double.infinity, najwiekszy = 0.0, wychylenie = 0.0
        let miejsca = cele(6)
        var t = 6.0 / 120
        func przebieg(do koniec: Double) {
            while t < koniec {
                t += 1.0 / 60
                let k = ruch.krok(teraz: t)
                guard t > 1.5 else { continue }
                for a in k { for b in k where b.id > a.id {
                    let odstep = hypot(a.x - b.x, a.y - b.y) - a.r - b.r
                    let miejsceA = miejsca[a.id - 100], miejsceB = miejsca[b.id - 100]
                    let wSpoczynku = hypot(miejsceA.x - miejsceB.x, miejsceA.y - miejsceB.y) - miejsceA.r - miejsceB.r
                    najmniejszy = min(najmniejszy, odstep)
                    if wSpoczynku < G.odstep + 1 { najwiekszy = max(najwiekszy, odstep) }
                } }
                for a in k { wychylenie = max(wychylenie, hypot(a.x - miejsca[a.id - 100].x, a.y - miejsca[a.id - 100].y)) }
            }
        }
        przebieg(do: 15)
        Check.that("dojechały na miejsca", ruch.naMiejscach)
        Check.that("w dryfie miniatury nie wchodzą na siebie", najmniejszy > 0, "\(najmniejszy)")
        Check.that("sąsiedzi zbliżają się i oddalają wokół progu mostka",
                   najmniejszy < 2 * 7 + 10 && najwiekszy > 2 * 7 + 12, "\(najmniejszy) … \(najwiekszy)")
        Check.that("dryf nie dalej niż zapowiedziany", wychylenie <= G.dryf * 1.42, "\(wychylenie)")

        // Kursor nad gronem: dryf przycicha, koło pod kursorem staje i rośnie.
        ruch.kursorNad = true
        ruch.najechane = 102
        wychylenie = 0
        najmniejszy = .infinity
        let poczatekSpokoju = t
        while t < poczatekSpokoju + 1 { t += 1.0 / 60; _ = ruch.krok(teraz: t) }
        var najechane: RuchGrona.Polozenie?
        while t < poczatekSpokoju + 8 {
            t += 1.0 / 60
            let k = ruch.krok(teraz: t)
            for a in k where a.id != 102 { wychylenie = max(wychylenie, hypot(a.x - miejsca[a.id - 100].x, a.y - miejsca[a.id - 100].y)) }
            for a in k { for b in k where b.id > a.id { najmniejszy = min(najmniejszy, hypot(a.x - b.x, a.y - b.y) - a.r - b.r) } }
            najechane = k.first { $0.id == 102 }
        }
        Check.that("z kursorem nad gronem dryf mniejszy", wychylenie < G.dryf * 0.5, "\(wychylenie)")
        Check.that("koło pod kursorem stoi i jest większe",
                   najechane.map { abs($0.x - miejsca[2].x) < 0.05 && abs($0.r - miejsca[2].r - G.wzrost) < 0.05 && $0.najechanie > 0.99 } ?? false,
                   "\(String(describing: najechane))")
        Check.that("i nie wchodzi na sąsiadów", najmniejszy > 0, "\(najmniejszy)")

        // Okno zamknięte: koło maleje do zera i znika.
        ruch.ustaw(Array(cele(6).prefix(5)), teraz: t)
        var zostalo = 6
        let koniecZamkniecia = t + 2
        while t < koniecZamkniecia { t += 1.0 / 60; zostalo = ruch.krok(teraz: t).count }
        Check.equal("koło zamkniętego okna zniknęło", zostalo, 5)
    }

    Check.suite("Ogranicz ruch: grono i karuzela stoją") {
        let ruch = RuchGrona()
        ruch.bezRuchu = true
        let cele: [(id: Int, x: Double, y: Double, r: Double)] = [(1, 0, 0, 50), (2, 120, 0, 50)]
        ruch.ustaw(cele, teraz: 0, zrodlo: PunktGrona(x: 0, y: -300))
        let start = ruch.krok(teraz: 0)
        Check.that("koła od razu na miejscach, bez wypływania z ikony",
                   start.count == 2 && start.allSatisfy { k in cele.contains { $0.id == k.id && $0.x == k.x && $0.y == k.y && $0.r == k.r } },
                   start.description)
        Check.that("z miniaturą od razu", start.allSatisfy { $0.miniatura == 1 })
        var najdalej = 0.0
        var t = 0.0
        while t < 6 {
            t += 1.0 / 60
            for k in ruch.krok(teraz: t) {
                let c = cele.first { $0.id == k.id }!
                najdalej = max(najdalej, hypot(k.x - c.x, k.y - c.y))
            }
        }
        Check.equal("bez dryfu", najdalej, 0)
        ruch.najechane = 2
        let pod = ruch.krok(teraz: t + 1.0 / 60).first { $0.id == 2 }
        Check.that("pod kursorem obwódka od razu, bez rośnięcia",
                   pod.map { $0.najechanie == 1 && $0.r == 50 } ?? false, String(describing: pod))
        ruch.ustaw(Array(cele.prefix(1)), teraz: t)
        Check.equal("zamknięte okno znika od razu", ruch.krok(teraz: t + 1.0 / 60).count, 1)

        let k = RuchKaruzeli()
        k.bezRuchu = true
        k.resetuj(cel: 0, zakres: -2...2)
        k.przesun(na: 1, teraz: 0)
        Check.equal("karuzela: zaznaczenie przeskakuje, koła na miejscach",
                    k.krok(teraz: 1.0 / 60).map(\.p), [-2, -1, 0, 1, 2])
        Check.that("i nic się nie rusza", !k.trwa)
    }
}
