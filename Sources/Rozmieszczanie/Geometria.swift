import Foundation
import CoreGraphics

// MARK: - Rozmieszczanie okien: czysta geometria (bez AppKitu — testowalna)
//
// Wszystkie ramki we współrzędnych Dostępności i CGWindowList: początek w lewym GÓRNYM
// rogu ekranu głównego, y rośnie w dół. Układ to prostokąt w ułamkach obszaru ekranu
// (0…1), więc ten sam układ pasuje do każdego monitora.

/// Prostokąt w ułamkach obszaru roboczego ekranu: (0,0) to lewy górny róg.
struct Prostokat: Codable, Hashable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    init(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        self.x = x; self.y = y; self.w = w; self.h = h
    }

    /// Przycięty do 0…1 i z minimalnym rozmiarem — edytor nie może wyprodukować
    /// okna o zerowej szerokości ani wystającego poza ekran.
    var poprawiony: Prostokat {
        let w = min(1, max(0.02, self.w)), h = min(1, max(0.02, self.h))
        return Prostokat(min(max(0, x), 1 - w), min(max(0, y), 1 - h), w, h)
    }
}

/// Działania, które nie są stałym prostokątem.
enum Specjalna: String, Codable {
    case wysrodkuj, maksWysokosc, wieksze, mniejsze, nastepnyEkran, poprzedniEkran, cofnij, ponow
}

/// Wbudowana akcja: albo lista kroków (prostokątów — kolejne naciśnięcia przechodzą
/// po nich w kółko), albo działanie specjalne.
struct AkcjaOkna: Identifiable, Hashable {
    let id: String
    let nazwa: String
    let grupa: String
    let kroki: [Prostokat]
    let specjalna: Specjalna?
    let symbol: String
    /// Cykl jest sensem tej akcji, więc działa także przy wyłączonym cyklu ½ → ⅔ → ⅓.
    let zawszeCykl: Bool

    init(_ id: String, _ nazwa: String, _ grupa: String, kroki: [Prostokat] = [],
         specjalna: Specjalna? = nil, symbol: String = "macwindow", zawszeCykl: Bool = false) {
        self.id = id; self.nazwa = nazwa; self.grupa = grupa
        self.kroki = kroki; self.specjalna = specjalna; self.symbol = symbol
        self.zawszeCykl = zawszeCykl
    }
}

enum Uklady {
    private static let t = 1.0 / 3, dt = 2.0 / 3

    /// Kolejność grup w edytorze.
    static let grupy = ["Główne", "Połowy", "Ćwiartki", "Trzecie", "Rozmiar i położenie", "Monitory", "Historia"]

    /// Spectacle przy ponownym naciśnięciu zmienia szerokość połowy: ½ → ⅔ → ⅓.
    /// Wyłączenie cyklu w ustawieniach zostawia tylko pierwszy krok.
    static let wbudowane: [AkcjaOkna] = [
        // Dwa główne skróty: jedna strzałka, a kolejne naciśnięcia na tym samym oknie
        // przechodzą po podziałach tej strony ekranu: ½ → ¼ góra → ¼ dół → ⅓ → ⅓ środek.
        AkcjaOkna("wLewo", "W lewo: ½ → ¼ góra → ¼ dół → ⅓ → ⅓ środek", "Główne",
                  kroki: [.init(0, 0, 0.5, 1), .init(0, 0, 0.5, 0.5), .init(0, 0.5, 0.5, 0.5),
                          .init(0, 0, t, 1), .init(t, 0, t, 1)],
                  zawszeCykl: true),
        AkcjaOkna("wPrawo", "W prawo: ½ → ¼ góra → ¼ dół → ⅓ → ⅓ środek", "Główne",
                  kroki: [.init(0.5, 0, 0.5, 1), .init(0.5, 0, 0.5, 0.5), .init(0.5, 0.5, 0.5, 0.5),
                          .init(dt, 0, t, 1), .init(t, 0, t, 1)],
                  zawszeCykl: true),

        AkcjaOkna("lewaPolowa", "Lewa połowa", "Połowy",
                  kroki: [.init(0, 0, 0.5, 1), .init(0, 0, dt, 1), .init(0, 0, t, 1)]),
        AkcjaOkna("prawaPolowa", "Prawa połowa", "Połowy",
                  kroki: [.init(0.5, 0, 0.5, 1), .init(t, 0, dt, 1), .init(dt, 0, t, 1)]),
        AkcjaOkna("gornaPolowa", "Górna połowa", "Połowy",
                  kroki: [.init(0, 0, 1, 0.5), .init(0, 0, 1, dt), .init(0, 0, 1, t)]),
        AkcjaOkna("dolnaPolowa", "Dolna połowa", "Połowy",
                  kroki: [.init(0, 0.5, 1, 0.5), .init(0, t, 1, dt), .init(0, dt, 1, t)]),

        AkcjaOkna("lewaGorna", "Lewa górna ćwiartka", "Ćwiartki",
                  kroki: [.init(0, 0, 0.5, 0.5), .init(0, 0, dt, 0.5), .init(0, 0, t, 0.5)]),
        AkcjaOkna("prawaGorna", "Prawa górna ćwiartka", "Ćwiartki",
                  kroki: [.init(0.5, 0, 0.5, 0.5), .init(t, 0, dt, 0.5), .init(dt, 0, t, 0.5)]),
        AkcjaOkna("lewaDolna", "Lewa dolna ćwiartka", "Ćwiartki",
                  kroki: [.init(0, 0.5, 0.5, 0.5), .init(0, 0.5, dt, 0.5), .init(0, 0.5, t, 0.5)]),
        AkcjaOkna("prawaDolna", "Prawa dolna ćwiartka", "Ćwiartki",
                  kroki: [.init(0.5, 0.5, 0.5, 0.5), .init(t, 0.5, dt, 0.5), .init(dt, 0.5, t, 0.5)]),

        AkcjaOkna("lewaTrzecia", "Lewa trzecia", "Trzecie", kroki: [.init(0, 0, t, 1)]),
        AkcjaOkna("srodkowaTrzecia", "Środkowa trzecia", "Trzecie", kroki: [.init(t, 0, t, 1)]),
        AkcjaOkna("prawaTrzecia", "Prawa trzecia", "Trzecie", kroki: [.init(dt, 0, t, 1)]),
        AkcjaOkna("leweDwieTrzecie", "Lewe dwie trzecie", "Trzecie", kroki: [.init(0, 0, dt, 1)]),
        AkcjaOkna("praweDwieTrzecie", "Prawe dwie trzecie", "Trzecie", kroki: [.init(t, 0, dt, 1)]),
        // Jak w Spectacle: kolejne naciśnięcia przesuwają okno po trzecich ekranu.
        AkcjaOkna("nastepnaTrzecia", "Następna trzecia", "Trzecie",
                  kroki: [.init(0, 0, t, 1), .init(t, 0, t, 1), .init(dt, 0, t, 1)],
                  symbol: "arrow.right.to.line"),
        AkcjaOkna("poprzedniaTrzecia", "Poprzednia trzecia", "Trzecie",
                  kroki: [.init(dt, 0, t, 1), .init(t, 0, t, 1), .init(0, 0, t, 1)],
                  symbol: "arrow.left.to.line"),

        AkcjaOkna("maksymalizuj", "Maksymalizuj (bez pełnego ekranu)", "Rozmiar i położenie",
                  kroki: [.init(0, 0, 1, 1)]),
        AkcjaOkna("prawieCaly", "Prawie cały ekran", "Rozmiar i położenie",
                  kroki: [.init(0.05, 0.05, 0.9, 0.9)]),
        AkcjaOkna("wysrodkuj", "Wyśrodkuj", "Rozmiar i położenie", specjalna: .wysrodkuj,
                  symbol: "dot.squareshape"),
        AkcjaOkna("maksWysokosc", "Pełna wysokość", "Rozmiar i położenie", specjalna: .maksWysokosc,
                  symbol: "arrow.up.and.down"),
        AkcjaOkna("wieksze", "Powiększ", "Rozmiar i położenie", specjalna: .wieksze,
                  symbol: "plus.magnifyingglass"),
        AkcjaOkna("mniejsze", "Zmniejsz", "Rozmiar i położenie", specjalna: .mniejsze,
                  symbol: "minus.magnifyingglass"),

        AkcjaOkna("nastepnyEkran", "Na następny monitor", "Monitory", specjalna: .nastepnyEkran,
                  symbol: "arrow.right.square"),
        AkcjaOkna("poprzedniEkran", "Na poprzedni monitor", "Monitory", specjalna: .poprzedniEkran,
                  symbol: "arrow.left.square"),

        AkcjaOkna("cofnij", "Cofnij", "Historia", specjalna: .cofnij, symbol: "arrow.uturn.backward"),
        AkcjaOkna("ponow", "Ponów", "Historia", specjalna: .ponow, symbol: "arrow.uturn.forward"),
    ]

    static func akcja(_ id: String) -> AkcjaOkna? { wbudowane.first { $0.id == id } }
}

enum Geometria {
    /// Najwięcej kroków w jednym układzie (edytor nie pozwala dodać więcej).
    static let maksKrokow = 8

    /// Kroki układu wczytanego z pliku: poprawione, najwyżej `maksKrokow`. `nil` — układ
    /// bez kroków, którego edytor nie potrafi pokazać (wywracał Vartę); taki odpada.
    static func krokiZPliku(_ kroki: [Prostokat]) -> [Prostokat]? {
        guard !kroki.isEmpty else { return nil }
        return kroki.prefix(maksKrokow).map(\.poprawiony)
    }

    /// Obszar roboczy ekranu we współrzędnych AppKitu (y w górę) bez paska Varty.
    /// `visibleFrame` odejmuje tylko Docka, a ten rezerwuje miejsce wyłącznie na swoim
    /// ekranie — na pozostałych okno przyklejone do dołu wchodziło pod pasek Varty.
    /// `wysokoscPaska` — `nil`, gdy na tym ekranie paska nie ma.
    static func bezPaska(widoczny: CGRect, ekran: CGRect, wysokoscPaska: CGFloat?) -> CGRect {
        guard let h = wysokoscPaska else { return widoczny }
        let gornaKrawedzPaska = ekran.minY + h
        guard widoczny.minY < gornaKrawedzPaska else { return widoczny }
        return CGRect(x: widoczny.minX, y: gornaKrawedzPaska, width: widoczny.width,
                      height: max(0, widoczny.maxY - gornaKrawedzPaska))
    }

    /// Ramka okna dla układu w obszarze roboczym. Odstęp jest na krawędziach ekranu
    /// pełny, a między oknami dzielony na pół — dwa okna obok siebie mają między sobą
    /// dokładnie jeden odstęp, tak samo jak od krawędzi.
    static func ramka(_ u: Prostokat, w obszar: CGRect, odstep g: CGFloat = 0) -> CGRect {
        let e = 0.001
        let lewo = obszar.minX + CGFloat(u.x) * obszar.width + (u.x <= e ? g : g / 2)
        let prawo = obszar.minX + CGFloat(u.x + u.w) * obszar.width - (u.x + u.w >= 1 - e ? g : g / 2)
        let gora = obszar.minY + CGFloat(u.y) * obszar.height + (u.y <= e ? g : g / 2)
        let dol = obszar.minY + CGFloat(u.y + u.h) * obszar.height - (u.y + u.h >= 1 - e ? g : g / 2)
        return CGRect(x: lewo, y: gora, width: max(1, prawo - lewo), height: max(1, dol - gora)).integral
    }

    /// Czy okno stoi już (mniej więcej) w danej ramce. Tolerancja jest spora, bo część
    /// aplikacji (Terminal) zmienia rozmiar skokami po znaku — cykl i tak by ruszył.
    static func pasuje(_ a: CGRect, _ b: CGRect, tolerancja: CGFloat = 24) -> Bool {
        abs(a.minX - b.minX) <= tolerancja && abs(a.minY - b.minY) <= tolerancja
            && abs(a.width - b.width) <= tolerancja && abs(a.height - b.height) <= tolerancja
    }

    /// Co Varta zapamiętała po ostatnim użyciu tej samej akcji na tym samym oknie.
    struct Pamiec {
        let krok: Int
        /// Gdzie okno miało stanąć.
        let cel: CGRect
        /// Gdzie faktycznie stanęło — aplikacja mogła nie dać się zwęzić.
        let po: CGRect
    }

    /// Czy okno stoi tam, gdzie zostawiła je ostatnia akcja — czyli użytkownik go
    /// w międzyczasie nie ruszał. Wystarczy też, że stoi w tym samym miejscu: część
    /// aplikacji poprawia rozmiar dopiero po chwili.
    static func nieruszane(_ obecna: CGRect, _ p: Pamiec) -> Bool {
        pasuje(obecna, p.po) || pasuje(obecna, p.cel)
            || (abs(obecna.minX - p.cel.minX) <= 4 && abs(obecna.minY - p.cel.minY) <= 4)
    }

    /// Który krok cyklu zastosować.
    ///
    /// Najpierw pamięć: ten sam skrót na tym samym, nieruszanym oknie to następny krok.
    /// Sama geometria tu nie wystarcza — przeglądarka ma minimalną szerokość większą
    /// niż ⅓ ekranu, więc po kroku „⅓" stała szersza, nie pasowała do żadnego kroku
    /// i cykl wracał do połowy, pomijając „⅓ środek".
    /// Bez pamięci (inne okno, inny skrót, okno przesunięte) — następny po kroku,
    /// w którym okno już stoi, albo pierwszy.
    static func indeksKroku(_ kroki: [Prostokat], obecna: CGRect, obszar: CGRect,
                            odstep: CGFloat, cykl: Bool, pamiec: Pamiec? = nil) -> Int? {
        guard !kroki.isEmpty else { return nil }
        guard cykl, kroki.count > 1 else { return 0 }
        if let p = pamiec, nieruszane(obecna, p) { return (p.krok + 1) % kroki.count }
        if let i = kroki.firstIndex(where: { pasuje(ramka($0, w: obszar, odstep: odstep), obecna) }) {
            return (i + 1) % kroki.count
        }
        return 0
    }

    static func nastepnyKrok(_ kroki: [Prostokat], obecna: CGRect, obszar: CGRect,
                             odstep: CGFloat, cykl: Bool) -> Prostokat? {
        indeksKroku(kroki, obecna: obecna, obszar: obszar, odstep: odstep, cykl: cykl).map { kroki[$0] }
    }

    /// Przesuwa ramkę tak, żeby mieściła się w obszarze; za duża dostaje rozmiar obszaru.
    static func wObszarze(_ r: CGRect, _ obszar: CGRect) -> CGRect {
        let w = min(r.width, obszar.width), h = min(r.height, obszar.height)
        let x = min(max(r.minX, obszar.minX), obszar.maxX - w)
        let y = min(max(r.minY, obszar.minY), obszar.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h).integral
    }

    static func wysrodkuj(_ r: CGRect, w obszar: CGRect) -> CGRect {
        let w = min(r.width, obszar.width), h = min(r.height, obszar.height)
        return CGRect(x: obszar.midX - w / 2, y: obszar.midY - h / 2, width: w, height: h).integral
    }

    static func pelnaWysokosc(_ r: CGRect, w obszar: CGRect, odstep g: CGFloat) -> CGRect {
        wObszarze(CGRect(x: r.minX, y: obszar.minY + g, width: r.width, height: obszar.height - 2 * g), obszar)
    }

    /// Większe/mniejsze o krok (ułamek obszaru) — rośnie symetrycznie wokół środka
    /// i nie wychodzi poza ekran; maleje najwyżej do rozsądnego minimum.
    static func zmienRozmiar(_ r: CGRect, w obszar: CGRect, wieksze: Bool, krok: CGFloat = 0.05) -> CGRect {
        let dx = obszar.width * krok / 2, dy = obszar.height * krok / 2
        var n = wieksze ? r.insetBy(dx: -dx, dy: -dy) : r.insetBy(dx: dx, dy: dy)
        if !wieksze {
            let minW = min(r.width, 240), minH = min(r.height, 160)
            if n.width < minW { n = n.insetBy(dx: (n.width - minW) / 2, dy: 0) }
            if n.height < minH { n = n.insetBy(dx: 0, dy: (n.height - minH) / 2) }
        }
        return wObszarze(n, obszar)
    }

    /// Ta sama pozycja i rozmiar względem obszaru — na innym monitorze.
    static func przeniesNaEkran(_ r: CGRect, z: CGRect, na: CGRect) -> CGRect {
        let sx = na.width / z.width, sy = na.height / z.height
        let n = CGRect(x: na.minX + (r.minX - z.minX) * sx, y: na.minY + (r.minY - z.minY) * sy,
                       width: r.width * sx, height: r.height * sy)
        return wObszarze(n, na)
    }

    /// Kolejność monitorów dla „następny/poprzedni": od lewej, potem od góry.
    static func sasiedniEkran(_ obecny: CGRect, ekrany: [CGRect], nastepny: Bool) -> CGRect? {
        let kolejne = ekrany.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard kolejne.count > 1, let i = kolejne.firstIndex(of: obecny) else { return nil }
        return kolejne[(i + (nastepny ? 1 : kolejne.count - 1)) % kolejne.count]
    }
}
