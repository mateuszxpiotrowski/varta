import Foundation
import CoreGraphics

// MARK: - Strzałki w menu Start (tryb przeglądania, puste pole szukania)
//
// Czysta logika bez widoków — testowana w Tests/PasekTests.swift.

/// Jedna pozycja do zaznaczania: kafelek przypiętej aplikacji albo wiersz listy.
/// `wiersz` i `kolumna` to miejsce w układzie na ekranie — każda sekcja zaczyna
/// nowy wiersz, siatki mają po kilka kolumn.
struct ElementSiatki: Equatable {
    let id: String
    let wiersz: Int
    let kolumna: Int
}

enum NawigacjaPrzegladania {
    struct Sekcja {
        let ids: [String]
        let kolumny: Int
    }

    /// Układa sekcje jedna pod drugą, tak jak menu Start: przypięte (siatka),
    /// najczęściej używane, ostatnio dodane, potem litery A–Z (każda od nowego wiersza).
    static func uloz(_ sekcje: [Sekcja]) -> [ElementSiatki] {
        var out: [ElementSiatki] = []
        var wiersz = 0
        for s in sekcje where !s.ids.isEmpty {
            let k = max(1, s.kolumny)
            for (i, id) in s.ids.enumerated() {
                out.append(ElementSiatki(id: id, wiersz: wiersz + i / k, kolumna: i % k))
            }
            wiersz += (s.ids.count + k - 1) / k
        }
        return out
    }

    /// ↑/↓: wiersz wyżej/niżej, w nim pozycja w najbliższej kolumnie. Z siatki
    /// czterech kafelków na listę jednokolumnową trafia się więc w jej jedyny wiersz,
    /// a z listy w siatkę — w pierwszy kafelek. Na końcu listy zostaje na miejscu.
    static func pion(_ e: [ElementSiatki], od id: String, krok: Int) -> String? {
        guard let teraz = e.first(where: { $0.id == id }) else { return nil }
        let kandydaci = e.filter { $0.wiersz == teraz.wiersz + krok }
        return kandydaci.min {
            let a = abs($0.kolumna - teraz.kolumna), b = abs($1.kolumna - teraz.kolumna)
            return a != b ? a < b : $0.kolumna < $1.kolumna
        }?.id ?? id
    }

    /// ←/→: poprzednia/następna pozycja w kolejności czytania.
    static func poziom(_ e: [ElementSiatki], od id: String, krok: Int) -> String? {
        guard let i = e.firstIndex(where: { $0.id == id }) else { return nil }
        return e[min(max(i + krok, 0), e.count - 1)].id
    }

    /// Pierwsze naciśnięcie strzałki: najwyższa pozycja, którą teraz widać (co najmniej
    /// w połowie). Przy menu otwartym od góry to pierwszy przypięty kafelek, a po
    /// przewinięciu listy — pierwszy wiersz na ekranie, a nie litera A gdzieś wyżej.
    /// `ramki` — położenie pozycji względem góry widocznego obszaru listy.
    static func najwyzejWidoczny(_ e: [ElementSiatki], ramki: [String: CGRect], wysokoscWidoku: CGFloat) -> String? {
        let kolejnosc = Dictionary(uniqueKeysWithValues: e.enumerated().map { ($1.id, $0) })
        let widoczne = ramki.filter { id, r in
            kolejnosc[id] != nil && r.midY >= 0 && (wysokoscWidoku <= 0 || r.midY <= wysokoscWidoku)
        }
        return widoczne.min { a, b in
            let ya = a.value.minY.rounded(), yb = b.value.minY.rounded()
            return ya != yb ? ya < yb : kolejnosc[a.key]! < kolejnosc[b.key]!
        }?.key ?? e.first?.id
    }
}

// MARK: - Przełącznik okien ⌥Tab (czysta logika)

enum NawigacjaPrzelacznika {
    struct Okno: Equatable {
        let id: UInt32
        let pid: Int32
        /// Miejsce na liście okien aplikacji (Dostępność podaje je od leżącego najwyżej).
        let indeksWAplikacji: Int
    }

    /// Kolejność jak w Alt+Tab: najpierw okna bieżącego biurka od leżącego najwyżej
    /// (`warstwy` — numery okien na ekranie od wierzchu), więc pierwsze jest okno, w którym
    /// się pracuje, a drugie poprzednie. Potem okna z innych biurek i zminimalizowane —
    /// według ostatnio używanych aplikacji (`aplikacje`, od ostatnio aktywnej).
    static func uloz(_ okna: [Okno], warstwy: [UInt32], aplikacje: [Int32]) -> [UInt32] {
        let z = Dictionary(warstwy.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let ranga = Dictionary(aplikacje.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return okna.sorted { a, b in
            switch (z[a.id], z[b.id]) {
            case let (x?, y?): return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil):
                let ra = ranga[a.pid] ?? Int.max, rb = ranga[b.pid] ?? Int.max
                if ra != rb { return ra < rb }
                if a.pid != b.pid { return a.pid < b.pid }
                return a.indeksWAplikacji < b.indeksWAplikacji
            }
        }.map(\.id)
    }

    /// Lista okien z `AppModel` odświeża się co 3 s, więc tuż po otwarciu albo zamknięciu
    /// okna jest nieaktualna. Uzupełniamy ją ze świeżej listy serwera okien: okna, których
    /// już nie ma, wypadają, a nowe okna na ekranie (`naEkranie`, tylko aplikacji z paska)
    /// dochodzą na koniec listy swojej aplikacji. Bez tego szybkie ⌘Tab zaraz po ⌘N
    /// przełączało do przypadkowego okna — nowego, wierzchniego, nie było na liście.
    static func uzupelnij(znane: [Int32: [UInt32]], istniejace: Set<UInt32>,
                          naEkranie: [(id: UInt32, pid: Int32)], aplikacje: Set<Int32>) -> [Int32: [UInt32]] {
        var wynik = znane.mapValues { $0.filter(istniejace.contains) }
        let wszystkieZnane = Set(znane.values.joined())
        for o in naEkranie where aplikacje.contains(o.pid) && !wszystkieZnane.contains(o.id) {
            wynik[o.pid, default: []].append(o.id)
        }
        return wynik.filter { !$0.value.isEmpty }
    }

    /// Aplikacje bez okien (Finder, Safari po zamknięciu ostatniego okna) też dostają kartę —
    /// inaczej przy ⌘Tab zamiast systemowego nie dałoby się do nich przejść z klawiatury.
    /// Aktywna idzie na początek (to „tu jesteś", jak w systemowym ⌘Tab), pozostałe
    /// na koniec, od ostatnio używanej.
    static func bezOkien(_ pidy: [Int32], aktywna: Int32?, aplikacje: [Int32]) -> (przed: [Int32], po: [Int32]) {
        let ranga = Dictionary(aplikacje.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let przed = pidy.filter { $0 == aktywna }
        let po = pidy.filter { $0 != aktywna }.enumerated().sorted { a, b in
            let ra = ranga[a.element] ?? Int.max, rb = ranga[b.element] ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
        return (przed, po)
    }

    /// Pierwsze zaznaczenie: poprzednie okno (⌥Tab) albo ostatnie na liście (⌥⇧Tab).
    /// Pierwsza karta to zwykle okno, w którym się pracuje — wtedy start od drugiej. Gdy
    /// aktywna aplikacja nie ma okna na wierzchu (klik w pulpit: Finder bez okien),
    /// pierwsza karta to już inne okno i do niego ma prowadzić szybkie ⌘Tab.
    static func start(liczba: Int, wstecz: Bool, pierwszaZAktywnej: Bool = true) -> Int {
        guard liczba > 1 else { return 0 }
        if wstecz { return liczba - 1 }
        return pierwszaZAktywnej ? 1 : 0
    }

    /// Tab i ←/→: następne/poprzednie okno, z zawinięciem na końcach.
    static func krok(_ i: Int, o d: Int, z liczba: Int) -> Int {
        guard liczba > 0 else { return 0 }
        return ((i + d) % liczba + liczba) % liczba
    }
}

// MARK: - Karuzela przełącznika okien

/// Koła przełącznika: wybrane zawsze na środku, po bokach po dwa sąsiednie. Tab przesuwa
/// wszystkie o jedno miejsce w lewo, ⇧Tab w prawo. Miejsca są „wirtualne": numer rośnie
/// z każdym Tab bez końca, a okno w miejscu v to v mod liczba okien — karuzela kręci się
/// w kółko bez przeskoku na końcu listy.
enum KaruzelaPrzelacznika {
    /// Promienie kół: na środku, obok, na skraju i tuż za skrajem (wjeżdżające i wyjeżdżające).
    static let promienie: [Double] = [96, 70, 52, 40]
    /// Odstęp między brzegami sąsiednich kół w spoczynku. Na tyle duży, że „ciecz" między
    /// nimi się nie łączy (brzegi tylko lekko się ku sobie wyciągają); mostek pojawia się
    /// dopiero w ruchu.
    static let odstep: Double = 36

    /// Przesunięcia od środka, które widać przy `liczba` oknach: pięć (−2…2), a przy mniejszej
    /// liczbie każde okno raz — przewaga po prawej, bo stamtąd przyjeżdża następne.
    static func zakres(liczba: Int) -> ClosedRange<Int> {
        guard liczba < 5 else { return -2...2 }
        let n = max(1, liczba)
        let lewo = (n - 1) / 2
        return -lewo...(n - 1 - lewo)
    }

    /// Okno w miejscu `v`.
    static func indeks(_ v: Int, liczba: Int) -> Int {
        guard liczba > 0 else { return 0 }
        return ((v % liczba) + liczba) % liczba
    }

    private static func miedzy(_ tablica: [Double], _ p: Double) -> Double {
        let a = abs(p)
        let i = min(Int(a), tablica.count - 2)
        return tablica[i] + (tablica[i + 1] - tablica[i]) * (a - Double(i))
    }

    /// Promień koła w położeniu `p` (0 = środek) — płynnie między miejscami.
    static func promien(_ p: Double) -> Double { max(0, miedzy(promienie, min(abs(p), 3))) }

    /// Środki kół w spoczynku: odstępy między brzegami równe.
    static let srodki: [Double] = {
        var s = [0.0]
        for i in 0..<3 { s.append(s[i] + promienie[i] + odstep + promienie[i + 1]) }
        return s
    }()

    /// Środek koła w położeniu `p` względem środka karuzeli, poziomo.
    static func x(_ p: Double) -> Double {
        let v = miedzy(srodki, min(abs(p), 4))
        return p < 0 ? -v : v
    }

    /// Promień z uwzględnieniem widoczności: koło wjeżdżające rośnie od zera, wyjeżdżające
    /// maleje do zera — jak kropla, nie jak blednący pierścień.
    static func promien(_ p: Double, zakres: ClosedRange<Int>) -> Double {
        promien(p) * widocznosc(p, zakres: zakres)
    }

    /// Połowa szerokości okna karuzeli — z miejscem na skrajne koła i ich zanikanie.
    static var polowaSzerokosci: Double { srodki[2] + promienie[2] + 40 }

    /// Widoczność koła w położeniu `p` przy widocznym `zakres`: 1 w zakresie, do zera
    /// w ciągu jednego miejsca poza nim (koło wjeżdżające albo wyjeżdżające).
    static func widocznosc(_ p: Double, zakres: ClosedRange<Int>) -> Double {
        let poza = max(0, Double(zakres.lowerBound) - p, p - Double(zakres.upperBound))
        return max(0, min(1, 1 - poza))
    }
}

/// Położenie koła w chwili rysowania.
struct PolozenieKola: Equatable {
    /// Miejsce wirtualne (rośnie z każdym Tab).
    let v: Int
    /// Przesunięcie od środka w miejscach (0 — wybrane).
    let p: Double
    /// Gdzie jest kropla cieczy ciągnąca się za kołem — tam, gdzie koło, w spoczynku
    /// i u wszystkich kół poza dawnym głównym.
    let ogon: Double
}

/// Ruch kół: każde miejsce ma własną sprężynę; sprężyny lekko przestrzeliwują, więc koła
/// dobijają na miejsce z odbiciem.
///
/// „Ciecz" łączy tylko dwa koła: nowe główne i to, które było główne przed nim (po Tab —
/// główne z następnym, po ← — z poprzednim). Wszystkie inne ruszają razem, więc odstępy
/// między nimi się nie zmieniają i mostków nie ma. Dawne główne rusza chwilę później —
/// nowe dojeżdża do niego, ciecz je łączy — a za nim ciągnie się kropla: uwiązana sprężyną
/// i hamowana jak w gęstym płynie, więc w biegu zostaje z tyłu i trzyma mostek do nowego
/// głównego. Gdy koło staje, kropla dociąga do niego, mostek się przewęża i pęka.
final class RuchKaruzeli {
    private struct Sprezyna {
        var p: Double
        var predkosc = 0.0
        var cel: Double
        var nowyCel: Double
        var ruszaO: Double
        var ogon: Double
        var predkoscOgona = 0.0
        /// Ile kropli widać: 1 za dawnym głównym, 0 za resztą. Zmienia się płynnie, żeby
        /// przy szybkim Tab, Tab kropla nie znikała skokiem.
        var udzial = 0.0

        init(p: Double, ruszaO: Double) {
            self.p = p
            cel = p
            nowyCel = p
            self.ruszaO = ruszaO
            ogon = p
        }
    }

    /// Sprężyny dość miękkie, żeby ruch i ciecz było widać: środkowe koło jest w połowie
    /// drogi po ok. 0,2 s, a dobija z lekkim odbiciem (tłumienie ok. 0,7 krytycznego).
    static let sztywnosc = 80.0
    static let tlumienie = 12.3
    /// O tyle później rusza dawne główne, dobrane do sprężyn: nowe główne zbliża się do
    /// niego na kilka punktów (obrzeża cieczy się zlewają), ale miniatury nie nachodzą na
    /// siebie — przy 0,035 s już nachodzą.
    static let opoznienie = 0.03
    /// Kropla za kołem: sprężyna i opór płynu. Przy tych wartościach zostaje w tyle o pół
    /// miejsca po ok. 0,25 s, a po zatrzymaniu koła przeskakuje je o kilka punktów i wraca.
    static let sztywnoscOgona = 100.0
    static let oporOgona = 14.0
    /// Dalej kropla nie zostaje — przy szybkim Tab, Tab, Tab nie odrywa się na dobre.
    static let najdluzszyOgon = 0.7

    private var kola: [Int: Sprezyna] = [:]
    private var ostatni: Double?
    private(set) var cel = 0
    /// Koło, które ciecz łączy z głównym: przed chwilą główne (przy skoku o kilka —
    /// sąsiad nowego głównego od strony, z której ono przyjechało).
    private(set) var poprzednie: Int?
    private(set) var zakres: ClosedRange<Int> = -2...2
    /// Klatki, w których coś się ruszało, od ostatniego `resetuj` — do dziennika.
    private(set) var klatkiRuchu = 0
    /// „Ogranicz ruch" w macOS: zaznaczenie przeskakuje, koła stają od razu na miejscach.
    var bezRuchu = false

    /// Nowe przełączanie albo zmiana listy: koła od razu na miejscach, bez ruchu.
    func resetuj(cel: Int, zakres: ClosedRange<Int>) {
        self.cel = cel
        self.zakres = zakres
        ostatni = nil
        klatkiRuchu = 0
        poprzednie = nil
        kola = [:]
        for k in zakres {
            kola[cel + k] = Sprezyna(p: Double(k), ruszaO: 0)
        }
    }

    /// Zaznaczenie przeszło na miejsce `nowy` (Tab: +1, ⇧Tab: −1).
    func przesun(na nowy: Int, teraz: Double) {
        let stary = cel
        guard nowy != stary else { return }
        if bezRuchu { resetuj(cel: nowy, zakres: zakres); return }
        cel = nowy
        // Wjeżdżające startują tam, gdzie były „przed" zmianą — tuż za skrajem.
        for k in zakres where kola[nowy + k] == nil {
            kola[nowy + k] = Sprezyna(p: Double(nowy + k - stary), ruszaO: teraz)
        }
        let dawne = nowy > stary ? nowy - 1 : nowy + 1
        poprzednie = dawne
        for (v, var s) in kola {
            s.nowyCel = Double(v - nowy)
            s.ruszaO = v == dawne ? teraz + Self.opoznienie : teraz
            kola[v] = s
        }
    }

    /// Położenia w chwili `teraz` (sekundy, ten sam zegar co w `przesun`), od lewej.
    func krok(teraz: Double) -> [PolozenieKola] {
        let dt = min(1.0 / 30, max(0, teraz - (ostatni ?? teraz)))
        ostatni = teraz
        if dt > 0 && trwa { klatkiRuchu += 1 }
        let podkroki = 4
        let h = dt / Double(podkroki)
        for (v, var s) in kola {
            if teraz >= s.ruszaO { s.cel = s.nowyCel }
            let udzial: Double = v == poprzednie ? 1 : 0
            for _ in 0..<podkroki {
                s.udzial += (udzial - s.udzial) * min(1, h * 15)
                let a = -Self.sztywnosc * (s.p - s.cel) - Self.tlumienie * s.predkosc
                s.predkosc += a * h
                s.p += s.predkosc * h
                let aOgona = Self.sztywnoscOgona * (s.p - s.ogon) - Self.oporOgona * s.predkoscOgona
                s.predkoscOgona += aOgona * h
                s.ogon += s.predkoscOgona * h
                s.ogon = min(s.p + Self.najdluzszyOgon, max(s.p - Self.najdluzszyOgon, s.ogon))
            }
            kola[v] = s
        }
        // Koła, które wyjechały poza zakres i już stoją, znikają.
        kola = kola.filter { _, s in
            zakres.contains(Int(s.nowyCel.rounded())) || abs(s.p - s.nowyCel) > 0.02 || abs(s.predkosc) > 0.05
        }
        return kola.sorted { $0.key < $1.key }.map { v, s in
            PolozenieKola(v: v, p: s.p, ogon: s.p + (s.ogon - s.p) * s.udzial)
        }
    }

    /// Czy coś się jeszcze rusza.
    var trwa: Bool {
        kola.values.contains {
            abs($0.p - $0.nowyCel) > 0.001 || abs($0.predkosc) > 0.001
                || abs($0.ogon - $0.p) > 0.001 || abs($0.predkoscOgona) > 0.001
        }
    }
}
