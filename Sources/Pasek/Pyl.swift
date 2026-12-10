import Foundation
import CoreGraphics

// MARK: - Ikona rozsypuje się w pył (czysta logika, bez AppKitu — testowana w Tests/PylTests.swift)
//
// Gdy ikona znika z paska (zamknięta nieprzypięta aplikacja albo odpięta), rozpada się na
// drobne kwadraty — po jednym na punkt ikony — a wiatr niesie je w prawo i w górę, poza
// pasek. Front rozpadu idzie od prawego górnego rogu do lewego dolnego, z poszarpaną
// krawędzią. Okno i rysowanie są w Rozsypanie.swift; tu tylko to, gdzie jest każda drobina.

/// Jedna drobina: kawałek ikony wielkości jednej komórki siatki.
struct Drobina: Equatable {
    /// Środek w chwili oderwania, w punktach od lewego dolnego rogu ikony (y w górę).
    let x: CGFloat
    let y: CGFloat
    /// Kolor bez przemnożenia przez alfę, 0…1.
    let r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat
    /// Kiedy odrywa się od ikony (sekundy od początku animacji).
    let odrywa: Double
    /// Ile leci od oderwania do zgaśnięcia.
    let zycie: Double
    /// Prędkość początkowa i przyspieszenie (wiatr) w pt/s i pt/s².
    let vx: CGFloat, vy: CGFloat, ax: CGFloat, ay: CGFloat
    /// Drganie w poprzek lotu — bez niego pył leci po sztywnych parabolach.
    let falowanie: CGFloat
    let czestosc: Double
    let faza: Double
}

/// Gdzie jest drobina w danej chwili.
struct KlatkaDrobiny: Equatable {
    let x: CGFloat
    let y: CGFloat
    let bok: CGFloat
    let alfa: CGFloat
    let oderwana: Bool
}

enum Pyl {
    /// Komórka siatki w punktach — ikona 28 pt daje 28×28 drobin (na Retinie po 2×2 piksele).
    static let bok: CGFloat = 1
    /// Najwięcej drobin na jeden obraz. Karta podglądu (ok. 170×130 pt) przy komórce 1 pt
    /// dałaby ponad 20 tysięcy kwadratów do narysowania 60 razy na sekundę.
    static let najwiecejDrobin: CGFloat = 2500

    /// Komórka dla obrazu danej wielkości: 1 pt dla ikon, większa dla dużych obrazów,
    /// tak żeby drobin było najwyżej `najwiecejDrobin`.
    static func bok(dla rozmiar: CGSize) -> CGFloat {
        max(bok, (rozmiar.width * rozmiar.height / najwiecejDrobin).squareRoot())
    }
    /// Liczba kolumn i rzędów drobin dla obrazu: w górę, żeby siatka przykryła go całego.
    /// Drobna nadwyżka z rachunku zmiennoprzecinkowego (54,0000001) nie dokłada kolumny.
    static func siatka(dla rozmiar: CGSize, bok: CGFloat) -> (szer: Int, wys: Int) {
        func ile(_ dlugosc: CGFloat) -> Int { max(1, Int((dlugosc / bok - 0.001).rounded(.up))) }
        return (ile(rozmiar.width), ile(rozmiar.height))
    }
    /// Ile trwa przejście frontu rozpadu przez całą ikonę.
    static let czasFrontu = 0.6
    /// Losowe opóźnienie pojedynczej drobiny — poszarpana krawędź zamiast prostej linii.
    static let rozrzutFrontu = 0.08
    /// Komórki prawie przezroczyste (narożniki ikony) nie dają drobin.
    static let progAlfy: UInt8 = 6

    /// Ile miejsca pył może zająć poza ikoną — okno animacji musi go pomieścić.
    /// Liczone z największych prędkości, przyspieszeń i czasu życia poniżej.
    static let zasiegPrawo: CGFloat = 175
    static let zasiegGora: CGFloat = 110
    static let zasiegLewoDol: CGFloat = 8

    /// Drobiny z bitmapy ikony. `rgba` — piksele RGBA z alfą przemnożoną (tak rysuje
    /// CGBitmapContext), wiersz 0 to GÓRA ikony. Jeden piksel bitmapy = jedna komórka `bok`.
    static func drobiny<G: RandomNumberGenerator>(rgba: [UInt8], szerokosc w: Int, wysokosc h: Int,
                                                  bok: CGFloat = bok, los: inout G) -> [Drobina] {
        guard w > 0, h > 0, rgba.count >= w * h * 4 else { return [] }
        var wynik: [Drobina] = []
        wynik.reserveCapacity(w * h)
        for wiersz in 0..<h {
            for kol in 0..<w {
                let i = (wiersz * w + kol) * 4
                let A = rgba[i + 3]
                guard A >= progAlfy else { continue }
                let a = CGFloat(A) / 255
                func kanal(_ v: UInt8) -> CGFloat { min(1, CGFloat(v) / 255 / a) }
                // u: 0 lewo → 1 prawo, v: 0 dół → 1 góra; front startuje w prawym górnym rogu.
                let u = (Double(kol) + 0.5) / Double(w)
                let v = 1 - (Double(wiersz) + 0.5) / Double(h)
                let odleglosc = ((1 - u) + (1 - v)) / 2
                wynik.append(Drobina(
                    x: (CGFloat(kol) + 0.5) * bok,
                    y: (CGFloat(h - 1 - wiersz) + 0.5) * bok,
                    r: kanal(rgba[i]), g: kanal(rgba[i + 1]), b: kanal(rgba[i + 2]), a: a,
                    odrywa: odleglosc * czasFrontu + Double.random(in: 0...rozrzutFrontu, using: &los),
                    // Szybki start: oderwana drobina od razu odchodzi od ikony i powstaje
                    // smuga, a nie chmura kłębiąca się nad tym, co jeszcze się trzyma.
                    zycie: Double.random(in: 0.55...0.95, using: &los),
                    vx: CGFloat.random(in: 35...70, using: &los),
                    vy: CGFloat.random(in: 20...50, using: &los),
                    ax: CGFloat.random(in: 60...140, using: &los),
                    ay: CGFloat.random(in: 30...90, using: &los),
                    falowanie: CGFloat.random(in: 0.5...2, using: &los),
                    czestosc: Double.random(in: 2...5, using: &los),
                    faza: Double.random(in: 0...(2 * .pi), using: &los)))
            }
        }
        return wynik
    }

    /// Stan drobiny w chwili `t`; `nil`, gdy już zgasła.
    static func klatka(_ d: Drobina, t: Double, bok: CGFloat = bok) -> KlatkaDrobiny? {
        guard t >= d.odrywa else {
            return KlatkaDrobiny(x: d.x, y: d.y, bok: bok, alfa: d.a, oderwana: false)
        }
        let e = t - d.odrywa
        guard e < d.zycie else { return nil }
        let p = e / d.zycie
        let ec = CGFloat(e)
        // Drganie w poprzek kierunku lotu (ten idzie mniej więcej pod 30° w górę w prawo).
        // Odjęte sin(faza): w chwili oderwania drobina jest dokładnie w swojej komórce.
        let w = d.falowanie * CGFloat(sin(2 * .pi * d.czestosc * e + d.faza) - sin(d.faza))
        let x = d.x + d.vx * ec + 0.5 * d.ax * ec * ec - 0.45 * w
        let y = d.y + d.vy * ec + 0.5 * d.ay * ec * ec + 0.9 * w
        // Przez pierwszą jedną trzecią lotu pełny kolor, potem gaśnie coraz szybciej.
        let gasniecie = max(0, (p - 0.35) / 0.65)
        let alfa = d.a * CGFloat(pow(1 - gasniecie, 1.4))
        return KlatkaDrobiny(x: x, y: y, bok: bok * CGFloat(1 - 0.3 * p), alfa: alfa, oderwana: true)
    }

    /// Kiedy gaśnie ostatnia drobina.
    static func czasTrwania(_ d: [Drobina]) -> Double {
        d.map { $0.odrywa + $0.zycie }.max() ?? 0
    }

    /// Które pozycje paska naprawdę z niego zniknęły. Identyfikator to ścieżka dla
    /// przypiętej aplikacji i „pid-…" dla nieprzypiętej, więc odpięcie DZIAŁAJĄCEJ
    /// aplikacji (albo jej przypięcie) też zmienia identyfikator — ale ikona zostaje na
    /// pasku, tylko pod innym. Taka zmiana to nie zniknięcie i nie dostaje animacji.
    static func zniknely(stare: [(id: String, sciezka: String?)],
                         nowe: [(id: String, sciezka: String?)]) -> [String] {
        let stareId = Set(stare.map(\.id))
        let noweId = Set(nowe.map(\.id))
        let przybyle = nowe.filter { !stareId.contains($0.id) }.compactMap(\.sciezka)
        var przeniesione = przybyle.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        var wynik: [String] = []
        for s in stare where !noweId.contains(s.id) {
            if let sc = s.sciezka, let n = przeniesione[sc], n > 0 {
                przeniesione[sc] = n - 1
            } else {
                wynik.append(s.id)
            }
        }
        return wynik
    }
}

/// Powtarzalny generator liczb losowych (SplitMix64) — dla testów i stałego wyglądu.
struct LosZZiarna: RandomNumberGenerator {
    private var stan: UInt64
    init(_ ziarno: UInt64) { stan = ziarno }
    mutating func next() -> UInt64 {
        stan &+= 0x9E37_79B9_7F4A_7C15
        var z = stan
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
