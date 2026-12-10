import Foundation
import CoreGraphics

/// Animacja rozsypania ikony: z czego powstaje pył, jak leci i kiedy ją pokazać.
func pylTests() {
    /// Bitmapa w×h jednego koloru (alfa przemnożona), z przezroczystym lewym dolnym rogiem.
    func bitmapa(_ w: Int, _ h: Int, rgba: (UInt8, UInt8, UInt8, UInt8)) -> [UInt8] {
        var d = [UInt8](repeating: 0, count: w * h * 4)
        for wiersz in 0..<h {
            for kol in 0..<w where !(wiersz == h - 1 && kol == 0) {
                let i = (wiersz * w + kol) * 4
                d[i] = rgba.0; d[i + 1] = rgba.1; d[i + 2] = rgba.2; d[i + 3] = rgba.3
            }
        }
        return d
    }

    Check.suite("Pył: drobiny z ikony") {
        var los = LosZZiarna(1)
        let d = Pyl.drobiny(rgba: bitmapa(10, 8, rgba: (128, 0, 0, 128)), szerokosc: 10, wysokosc: 8, los: &los)
        Check.equal("po jednej drobinie na nieprzezroczystą komórkę", d.count, 10 * 8 - 1)
        Check.that("przezroczysta komórka (lewy dolny róg) nie daje drobiny",
                   !d.contains { $0.x < 1 && $0.y < 1 })
        Check.that("kolor bez przemnożenia przez alfę: 128/128 → pełna czerwień",
                   d.allSatisfy { abs($0.r - 1) < 0.01 && $0.g == 0 && abs($0.a - 128.0 / 255) < 0.01 })
        // Wiersz 0 bitmapy to góra ikony — tak układa piksele CGBitmapContext.
        var los2 = LosZZiarna(2)
        var gora = [UInt8](repeating: 0, count: 4 * 4 * 4)
        for kol in 0..<4 { gora[kol * 4 + 3] = 255 }
        let g = Pyl.drobiny(rgba: gora, szerokosc: 4, wysokosc: 4, los: &los2)
        Check.that("wiersz 0 bitmapy ląduje u góry ikony (y w górę)", g.count == 4 && g.allSatisfy { $0.y == 3.5 },
                   g.map(\.y).description)
    }

    Check.suite("Pył: ruch drobin") {
        var los = LosZZiarna(3)
        let w = 28, h = 28
        let d = Pyl.drobiny(rgba: bitmapa(w, h, rgba: (40, 120, 200, 255)), szerokosc: w, wysokosc: h, los: &los)
        let prawyGorny = d.max { ($0.x + $0.y) < ($1.x + $1.y) }!
        let lewyDolny = d.min { ($0.x + $0.y) < ($1.x + $1.y) }!
        Check.that("rozpad zaczyna się w prawym górnym rogu, lewy dolny odrywa się ostatni",
                   prawyGorny.odrywa < lewyDolny.odrywa,
                   "\(prawyGorny.odrywa) vs \(lewyDolny.odrywa)")
        Check.that("na początku cała ikona stoi na miejscu",
                   d.allSatisfy { Pyl.klatka($0, t: 0) == KlatkaDrobiny(x: $0.x, y: $0.y, bok: Pyl.bok, alfa: $0.a, oderwana: false) || $0.odrywa == 0 })
        let koniec = Pyl.czasTrwania(d)
        Check.that("animacja trwa 1–1,7 s", koniec > 1 && koniec <= 1.7,
                   "\(koniec)")
        Check.that("po końcu żadnej drobiny już nie widać", d.allSatisfy { Pyl.klatka($0, t: koniec + 0.01) == nil })

        // Tuż przed zgaśnięciem każda drobina jest w prawo i w górę od swojej komórki
        // i mieści się w oknie animacji.
        var wPrawoWGore = true, wOknie = true
        for x in d {
            guard let k = Pyl.klatka(x, t: x.odrywa + x.zycie - 0.001) else { wPrawoWGore = false; continue }
            if !(k.x > x.x && k.y > x.y) { wPrawoWGore = false }
            if k.x > CGFloat(w) + Pyl.zasiegPrawo || k.y > CGFloat(h) + Pyl.zasiegGora
                || k.x < -Pyl.zasiegLewoDol || k.y < -Pyl.zasiegLewoDol { wOknie = false }
        }
        Check.that("wiatr niesie pył w prawo i w górę", wPrawoWGore)
        Check.that("pył nie wylatuje poza okno animacji", wOknie)
        // Także w trakcie lotu — drganie nie może wypchnąć drobiny w dół ani w lewo poza okno.
        var minX = CGFloat.infinity, minY = CGFloat.infinity
        for x in d {
            for krok in stride(from: x.odrywa, to: x.odrywa + x.zycie, by: 0.01) {
                if let k = Pyl.klatka(x, t: krok) { minX = min(minX, k.x); minY = min(minY, k.y) }
            }
        }
        Check.that("w trakcie lotu też", minX >= -Pyl.zasiegLewoDol && minY >= -Pyl.zasiegLewoDol, "\(minX), \(minY)")
        Check.that("drobina w chwili oderwania jest dokładnie w swojej komórce",
                   d.allSatisfy { x in Pyl.klatka(x, t: x.odrywa).map { abs($0.x - x.x) < 0.001 && abs($0.y - x.y) < 0.001 } ?? false })
        let srodek = d.compactMap { Pyl.klatka($0, t: $0.odrywa + $0.zycie * 0.9) }
        Check.that("pod koniec lotu drobiny gasną", srodek.allSatisfy { $0.alfa < 0.5 })
    }

    Check.suite("Pył: siatka przykrywa cały obraz") {
        // Karta podglądu 162×100 przy boku 2,98: zaokrąglenie do najbliższej dawało 54 kolumny,
        // czyli 160,9 pt — pas przy prawej krawędzi znikał w pierwszej klatce.
        let bok: CGFloat = 2.98
        let s = Pyl.siatka(dla: CGSize(width: 162, height: 100), bok: bok)
        Check.that("kolumny sięgają prawej krawędzi", CGFloat(s.szer) * bok >= 162, "\(s.szer)")
        Check.that("rzędy sięgają górnej krawędzi", CGFloat(s.wys) * bok >= 100, "\(s.wys)")
        Check.that("najwyżej jedna kolumna i rząd nadwyżki",
                   CGFloat(s.szer - 1) * bok < 162 && CGFloat(s.wys - 1) * bok < 100)
        let ikona = Pyl.siatka(dla: CGSize(width: 28, height: 28), bok: 2)
        Check.that("ikona dzielona bez reszty — bez pustej kolumny", ikona.szer == 14 && ikona.wys == 14,
                   "\(ikona)")
        let wlos = Pyl.siatka(dla: CGSize(width: 2 * 54.0000001, height: 4), bok: 2)
        Check.equal("błąd zaokrąglenia nie dokłada kolumny", wlos.szer, 54)
    }

    Check.suite("Pył: kiedy ikona znika z paska") {
        typealias P = (id: String, sciezka: String?)
        let safari: P = ("/Applications/Safari.app", "/Applications/Safari.app")
        let notatki: P = ("pid-42", "/System/Applications/Notes.app")
        Check.equal("zamknięta nieprzypięta aplikacja znika",
                    Pyl.zniknely(stare: [safari, notatki], nowe: [safari]), ["pid-42"])
        Check.equal("zamknięta przypięta zostaje (ten sam identyfikator)",
                    Pyl.zniknely(stare: [safari, notatki], nowe: [safari, notatki]), [])
        Check.equal("odpięta niedziałająca znika",
                    Pyl.zniknely(stare: [safari, notatki], nowe: [notatki]), ["/Applications/Safari.app"])
        Check.equal("odpięta DZIAŁAJĄCA zostaje na pasku jako uruchomiona — bez animacji",
                    Pyl.zniknely(stare: [safari], nowe: [("pid-7", "/Applications/Safari.app")]), [])
        Check.equal("przypięcie działającej to też nie zniknięcie",
                    Pyl.zniknely(stare: [notatki], nowe: [("/System/Applications/Notes.app", "/System/Applications/Notes.app")]), [])
        Check.equal("z dwóch kopii tej samej aplikacji zamknięta jedna — znika jedna ikona",
                    Pyl.zniknely(stare: [("pid-1", "/A.app"), ("pid-2", "/A.app")], nowe: [("pid-1", "/A.app")]), ["pid-2"])
    }
}
