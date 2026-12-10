import SwiftUI

// MARK: - Scena karuzeli przełącznika okien: koła i „ciecz" między nimi
//
// Sam obraz, bez danych o oknach — treść kół podaje Przelacznik.swift. Położenia kół
// liczy RuchKaruzeli (Nawigacja.swift), tu zamieniają się na punkty i promienie.
//
// Efekt cieczy (gooey, metaballs): pod każdym kołem leży nieco większy krążek, a za dawnym
// głównym w ruchu ciągnie się kropla (dwa mniejsze krążki). Warstwa krążków jest rozmyta,
// a potem progowana po przezroczystości — gdzie rozmyte brzegi dwóch krążków nakładają się
// dość mocno, próg przepuszcza też przestrzeń między nimi i powstaje wklęsły mostek. Łączą
// się tylko nowe główne i dawne (RuchKaruzeli): nowe dojeżdża do dawnego, kropla trzyma
// mostek, a gdy dociąga do swojego koła — mostek cienieje i pęka, a koła wracają do
// okrągłości. Pozostałe jadą równo, w odstępie za dużym na mostek.
// Kształt cieczy jest maską dla barw: każde koło w barwie swojej aplikacji, w mostkach
// barwy sąsiadów przechodzą jedna w drugą.

/// Koło w chwili rysowania.
struct KoloKaruzeli: Identifiable {
    /// Miejsce wirtualne (rośnie z każdym Tab) — tożsamość koła na czas ruchu.
    let v: Int
    /// Pozycja na liście przełącznika.
    let indeks: Int
    /// Przesunięcie od środka w miejscach (0 — wybrane).
    let p: Double
    let srodek: CGPoint
    let promien: CGFloat
    /// Środek kropli cieczy ciągnącej się za kołem (poziomo, w punktach sceny).
    let ogon: CGFloat
    /// 1 w widocznym zakresie, ku zeru poza nim (koło wjeżdżające albo wyjeżdżające);
    /// `promien` już jest o nią pomniejszony.
    let widocznosc: Double
    var id: Int { v }

    /// 1 dla koła na środku, 0 od pół miejsca dalej — obwódka wyboru przechodzi płynnie.
    var wybranie: Double { max(0, 1 - abs(p) * 2) }
}

enum ScenaKaruzeli {
    /// O tyle krążek cieczy wystaje spod koła — obrzeże widoczne także w spoczynku.
    static let obrzeze: CGFloat = 10
    /// Rozmycie przed progiem. Mostek powstaje, gdy odstęp między krążkami spada poniżej
    /// ok. 1,35 tej wartości (12 pt); w spoczynku — i między kołami jadącymi równo — odstęp
    /// to `odstep − 2·obrzeze` = 16 pt.
    static let rozmycie: CGFloat = 9
    /// Kropla za kołem: krążki od koła do jej środka — w połowie drogi i na końcu —
    /// coraz mniejsze, względem krążka pod kołem. Rozmycie i próg zlewają je w kształt
    /// kropli z przewężeniem.
    static let kropla: [(droga: CGFloat, promien: CGFloat)] = [(0.55, 0.72), (1, 0.5)]
    /// Nad środkowym kołem i pod nim — miejsce na cień.
    static let gora: CGFloat = 24
    static let dol: CGFloat = 18

    private static var r0: CGFloat { CGFloat(KaruzelaPrzelacznika.promienie[0]) }
    static var szerokosc: CGFloat { CGFloat(2 * KaruzelaPrzelacznika.polowaSzerokosci) }
    static var wysokosc: CGFloat { gora + 2 * (r0 + obrzeze) + dol }
    static var srodekY: CGFloat { gora + obrzeze + r0 }

    static func kola(_ polozenia: [PolozenieKola], liczba: Int, zakres: ClosedRange<Int>) -> [KoloKaruzeli] {
        guard liczba > 0 else { return [] }
        return polozenia.compactMap { k in
            let w = KaruzelaPrzelacznika.widocznosc(k.p, zakres: zakres)
            guard w > 0.001 else { return nil }
            return KoloKaruzeli(v: k.v, indeks: KaruzelaPrzelacznika.indeks(k.v, liczba: liczba), p: k.p,
                                srodek: CGPoint(x: szerokosc / 2 + CGFloat(KaruzelaPrzelacznika.x(k.p)), y: srodekY),
                                promien: CGFloat(KaruzelaPrzelacznika.promien(k.p, zakres: zakres)),
                                ogon: szerokosc / 2 + CGFloat(KaruzelaPrzelacznika.x(k.ogon)), widocznosc: w)
        }
    }

    /// Krążki cieczy jednego koła: pod nim i w kropli za nim (środek poziomo, promień).
    /// Wjeżdżające i wyjeżdżające maleją razem z kołem — próg nie zna półprzezroczystości.
    static func krazki(_ k: KoloKaruzeli) -> [(x: CGFloat, r: CGFloat)] {
        let r = k.promien + obrzeze * CGFloat(k.widocznosc)
        guard r > 0.5 else { return [] }
        return [(k.srodek.x, r)] + kropla.map { (k.srodek.x + (k.ogon - k.srodek.x) * $0.droga, r * $0.promien) }
    }

    /// Maska: pierwsze i piąte koło gasną ku zewnętrznym brzegom — od prawie
    /// przezroczystego skraju do pełnego koła po stronie środka.
    static var zanikanie: LinearGradient {
        let s = KaruzelaPrzelacznika.srodki[2], r = KaruzelaPrzelacznika.promienie[2]
        let pol = KaruzelaPrzelacznika.polowaSzerokosci
        func u(_ x: Double) -> Double { (pol - x) / (2 * pol) }   // od lewej krawędzi, 0…1
        let skraj = u(s + r + 10), srodek = u(s), wnetrze = u(s - r - 6)
        return LinearGradient(stops: [
            .init(color: .clear, location: skraj),
            .init(color: .black.opacity(0.5), location: srodek),
            .init(color: .black, location: wnetrze),
            .init(color: .black, location: 1 - wnetrze),
            .init(color: .black.opacity(0.5), location: 1 - srodek),
            .init(color: .clear, location: 1 - skraj),
        ], startPoint: .leading, endPoint: .trailing)
    }
}

/// Krążek cieczy: środek w punktach widoku (y w dół) i promień.
struct Krazek {
    let x: CGFloat
    let y: CGFloat
    let r: CGFloat
}

/// Kształt cieczy: krążki rozmyte i progowane — tam, gdzie rozmyte brzegi dwóch krążków
/// dość mocno na siebie zachodzą, próg przepuszcza też przestrzeń między nimi. Wspólny
/// dla przełącznika ⌘Tab i podglądu okien nad paskiem.
struct KsztaltKrazkow: View {
    let krazki: [Krazek]
    let rozmycie: CGFloat

    var body: some View {
        Canvas { c, _ in
            // Filtry działają od ostatnio dodanego: rozmycie, próg, a na końcu lekkie
            // wygładzenie — sam próg daje schodkowy brzeg.
            c.addFilter(.blur(radius: 0.7))
            c.addFilter(.alphaThreshold(min: 0.5, color: .black))
            c.addFilter(.blur(radius: rozmycie))
            c.drawLayer { w in
                for k in krazki where k.r > 0.5 {
                    w.fill(Path(ellipseIn: CGRect(x: k.x - k.r, y: k.y - k.r, width: 2 * k.r, height: 2 * k.r)),
                           with: .color(.black))
                }
            }
        }
    }
}

/// Ciecz pod kołami: każde koło w barwie swojej aplikacji, w mostkach i kroplach barwy
/// sąsiadów przechodzą jedna w drugą. Do tego połysk — jaśniej u góry, ciemniej u dołu.
struct CieczKaruzeli: View {
    let kola: [KoloKaruzeli]
    let barwy: [Color]

    private var przejscia: [Gradient.Stop] {
        let s = ScenaKaruzeli.szerokosc
        var stopy: [Gradient.Stop] = []
        for (k, barwa) in zip(kola, barwy) {
            // Własna barwa na środkowej części koła, przejście dopiero bliżej sąsiada.
            let pol = (k.promien + ScenaKaruzeli.obrzeze) * 0.6
            stopy.append(.init(color: barwa, location: min(1, max(0, (k.srodek.x - pol) / s))))
            stopy.append(.init(color: barwa, location: min(1, max(0, (k.srodek.x + pol) / s))))
        }
        return stopy.sorted { $0.location < $1.location }
    }

    var body: some View {
        ZStack {
            if kola.isEmpty { Color.clear } else {
                LinearGradient(stops: przejscia, startPoint: .leading, endPoint: .trailing)
            }
            LinearGradient(stops: [.init(color: .white.opacity(0.3), location: 0.1),
                                   .init(color: .white.opacity(0), location: 0.5),
                                   .init(color: .black.opacity(0.2), location: 0.95)],
                           startPoint: .top, endPoint: .bottom)
        }
        .mask(KsztaltKrazkow(krazki: kola.flatMap { k in
            ScenaKaruzeli.krazki(k).map { Krazek(x: $0.x, y: k.srodek.y, r: $0.r) }
        }, rozmycie: ScenaKaruzeli.rozmycie))
    }
}

/// Koła na cieczy. `tresc` wypełnia koło (przycięta do okręgu), `nakladka` leży na nim
/// bez przycięcia (plakietka z ikoną aplikacji), `barwa` to barwa cieczy pod kołem.
struct ScenaKol<Tresc: View, Nakladka: View>: View {
    let kola: [KoloKaruzeli]
    let barwa: (KoloKaruzeli) -> Color
    @ViewBuilder let tresc: (KoloKaruzeli) -> Tresc
    @ViewBuilder let nakladka: (KoloKaruzeli) -> Nakladka
    var wybierz: (KoloKaruzeli) -> Void = { _ in }

    var body: some View {
        ZStack(alignment: .topLeading) {
            CieczKaruzeli(kola: kola, barwy: kola.map(barwa))
                .shadow(color: .black.opacity(0.3), radius: 12, y: 5)
            ForEach(kola) { k in
                tresc(k)
                    .frame(width: 2 * k.promien, height: 2 * k.promien)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 3).opacity(k.wybranie))
                    .overlay(nakladka(k))
                    .contentShape(Circle())
                    .onTapGesture { wybierz(k) }
                    .opacity(k.widocznosc)
                    .position(k.srodek)
            }
        }
        .frame(width: ScenaKaruzeli.szerokosc, height: ScenaKaruzeli.wysokosc)
        .mask(ScenaKaruzeli.zanikanie)
    }
}
