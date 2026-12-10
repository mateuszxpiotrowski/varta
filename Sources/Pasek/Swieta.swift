import Foundation

// MARK: - Polski kalendarz: święta wolne od pracy i niedziele handlowe
//
// Czysta logika dla kalendarza pod zegarem (Kalendarz.swift), bez AppKit — z testami.
//
// Święta: ustawa z 18 stycznia 1951 r. o dniach wolnych od pracy — Trzech Króli od 2011 r.,
// Wigilia od 2025 r. (Dz.U. 2024 poz. 1965).
// Niedziele handlowe: ustawa o ograniczeniu handlu w niedziele i święta, art. 7 ust. 1,
// w kształcie obowiązującym od 2020 r.: ostatnia niedziela stycznia, kwietnia, czerwca
// i sierpnia, niedziela przed Wielkanocą oraz niedziele przed Wigilią — do 2024 r. dwie,
// od 2025 r. trzy. Wcześniejszych lat (2018–2019 i przed zakazem) kalendarz nie zaznacza.

/// Dzień kalendarza — bez godzin i stref czasowych.
struct Dzien: Hashable, Comparable, CustomStringConvertible {
    let rok: Int
    let miesiac: Int
    let dzien: Int

    init(_ rok: Int, _ miesiac: Int, _ dzien: Int) {
        self.rok = rok
        self.miesiac = miesiac
        self.dzien = dzien
    }

    static func < (a: Dzien, b: Dzien) -> Bool {
        (a.rok, a.miesiac, a.dzien) < (b.rok, b.miesiac, b.dzien)
    }

    var description: String { String(format: "%04d-%02d-%02d", rok, miesiac, dzien) }
}

enum KalendarzPolski {
    /// Gregoriański w UTC: same daty, bez przesunięć przy zmianie czasu.
    private static let kalendarz: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static let miesiace = ["styczeń", "luty", "marzec", "kwiecień", "maj", "czerwiec", "lipiec",
                           "sierpień", "wrzesień", "październik", "listopad", "grudzień"]
    /// „24 grudnia".
    static let miesiaceDopelniacz = ["stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca",
                                     "sierpnia", "września", "października", "listopada", "grudnia"]
    static let dniTygodnia = ["poniedziałek", "wtorek", "środa", "czwartek", "piątek", "sobota", "niedziela"]
    static let dniTygodniaKrotko = ["pn", "wt", "śr", "cz", "pt", "so", "nd"]

    // MARK: Daty

    private static func data(_ d: Dzien) -> Date {
        kalendarz.date(from: DateComponents(year: d.rok, month: d.miesiac, day: d.dzien))!
    }

    private static func dzien(_ data: Date) -> Dzien {
        let c = kalendarz.dateComponents([.year, .month, .day], from: data)
        return Dzien(c.year!, c.month!, c.day!)
    }

    /// Dziś według zegara i strefy Maca.
    static func dzis(_ teraz: Date = Date(), kalendarz k: Calendar = .current) -> Dzien {
        let c = k.dateComponents([.year, .month, .day], from: teraz)
        return Dzien(c.year!, c.month!, c.day!)
    }

    static func przesun(_ d: Dzien, o dni: Int) -> Dzien {
        dzien(kalendarz.date(byAdding: .day, value: dni, to: data(d))!)
    }

    static func roznica(od a: Dzien, do b: Dzien) -> Int {
        kalendarz.dateComponents([.day], from: data(a), to: data(b)).day!
    }

    /// 0 — poniedziałek … 6 — niedziela.
    static func dzienTygodnia(_ d: Dzien) -> Int {
        (kalendarz.component(.weekday, from: data(d)) + 5) % 7
    }

    static func dniWMiesiacu(rok: Int, miesiac: Int) -> Int {
        kalendarz.range(of: .day, in: .month, for: data(Dzien(rok, miesiac, 1)))!.count
    }

    /// Miesiąc przesunięty o `o` (może przejść przez rok).
    static func miesiac(rok: Int, miesiac: Int, o: Int) -> (rok: Int, miesiac: Int) {
        let n = rok * 12 + (miesiac - 1) + o
        return (Int((Double(n) / 12).rounded(.down)), ((n % 12) + 12) % 12 + 1)
    }

    /// Sześć tygodni od poniedziałku, w którym zaczyna się miesiąc — zawsze 6 × 7,
    /// żeby kalendarz w menu nie zmieniał wysokości między miesiącami.
    static func siatka(rok: Int, miesiac: Int) -> [[Dzien]] {
        let pierwszy = Dzien(rok, miesiac, 1)
        let start = przesun(pierwszy, o: -dzienTygodnia(pierwszy))
        return (0..<6).map { w in (0..<7).map { k in przesun(start, o: w * 7 + k) } }
    }

    // MARK: Święta

    /// Niedziela Wielkanocna (algorytm Meeusa/Jonesa/Butchera, kalendarz gregoriański).
    static func wielkanoc(_ rok: Int) -> Dzien {
        let a = rok % 19, b = rok / 100, c = rok % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        return Dzien(rok, n / 31, n % 31 + 1)
    }

    /// Dni wolne od pracy w danym roku, z nazwami.
    static func swieta(_ rok: Int) -> [Dzien: String] {
        let w = wielkanoc(rok)
        var s: [Dzien: String] = [
            Dzien(rok, 1, 1): "Nowy Rok",
            w: "Wielkanoc",
            przesun(w, o: 1): "Poniedziałek Wielkanocny",
            Dzien(rok, 5, 1): "Święto Pracy",
            Dzien(rok, 5, 3): "Święto Konstytucji 3 Maja",
            przesun(w, o: 49): "Zielone Świątki",
            przesun(w, o: 60): "Boże Ciało",
            Dzien(rok, 8, 15): "Wniebowzięcie NMP",
            Dzien(rok, 11, 1): "Wszystkich Świętych",
            Dzien(rok, 11, 11): "Święto Niepodległości",
            Dzien(rok, 12, 25): "Boże Narodzenie",
            Dzien(rok, 12, 26): "Drugi dzień świąt",
        ]
        if rok >= 2011 { s[Dzien(rok, 1, 6)] = "Trzech Króli" }
        if rok >= 2025 { s[Dzien(rok, 12, 24)] = "Wigilia" }
        return s
    }

    /// Niedziele, w które sklepy są otwarte (od 2020 r.; wcześniej pusto).
    static func niedzieleHandlowe(_ rok: Int) -> Set<Dzien> {
        guard rok >= 2020 else { return [] }
        func ostatniaNiedziela(_ m: Int) -> Dzien {
            let ostatni = Dzien(rok, m, dniWMiesiacu(rok: rok, miesiac: m))
            return przesun(ostatni, o: -((dzienTygodnia(ostatni) + 1) % 7))
        }
        var n: Set<Dzien> = Set([1, 4, 6, 8].map(ostatniaNiedziela))
        n.insert(przesun(wielkanoc(rok), o: -7))
        // Niedziele przed Wigilią — ściśle przed: Wigilia w niedzielę sama handlowa nie jest.
        let wigilia = Dzien(rok, 12, 24)
        let ostatniaPrzed = przesun(wigilia, o: -(dzienTygodnia(wigilia) == 6 ? 7 : dzienTygodnia(wigilia) + 1))
        for i in 0..<(rok >= 2025 ? 3 : 2) { n.insert(przesun(ostatniaPrzed, o: -7 * i)) }
        // W święto sklepy są zamknięte (Wielkanoc w ostatnią niedzielę kwietnia — wtedy
        // handlowa jest i tak niedziela przed nią).
        return n.subtracting(swieta(rok).keys)
    }

    // MARK: Do wyświetlenia

    /// Ciągi kolejnych dni spełniających `warunek` w każdym wierszu siatki — każdy ciąg
    /// to jedno kółko albo kapsuła od `od` do `do` (kolumny).
    static func ciagi(_ siatka: [[Dzien]], _ warunek: (Dzien) -> Bool) -> [(wiersz: Int, od: Int, do: Int)] {
        var wynik: [(wiersz: Int, od: Int, do: Int)] = []
        for (w, tydzien) in siatka.enumerated() {
            var start: Int?
            for k in 0...tydzien.count {
                let tak = k < tydzien.count && warunek(tydzien[k])
                if tak, start == nil { start = k }
                if !tak, let s = start { wynik.append((w, s, k - 1)); start = nil }
            }
        }
        return wynik
    }

    /// Dymek po najechaniu na dzień: „Dzień wolny od pracy" z nazwą święta albo
    /// „Niedziela handlowa"; zwykłe dni — nic.
    static func informacja(_ d: Dzien, biezacyRok: Int = dzis().rok) -> (tytul: String, opis: String)? {
        if let s = swieta(d.rok)[d] { return ("Dzień wolny od pracy", "\(s) · \(opis(d, biezacyRok: biezacyRok))") }
        if niedzieleHandlowe(d.rok).contains(d) { return ("Niedziela handlowa", opis(d, biezacyRok: biezacyRok)) }
        return nil
    }

    /// „czwartek, 24 grudnia".
    static func opis(_ d: Dzien, biezacyRok: Int = dzis().rok) -> String {
        "\(dniTygodnia[dzienTygodnia(d)]), \(d.dzien) \(miesiaceDopelniacz[d.miesiac - 1])"
            + (d.rok == biezacyRok ? "" : " \(d.rok)")
    }
}
