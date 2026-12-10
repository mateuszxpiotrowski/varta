import Foundation

// MARK: - Grono: podgląd okien nad paskiem jako pływające koła (lampa lava)
//
// Czysta logika, bez SwiftUI: gdzie leżą koła i jak się ruszają. Obraz — PodgladGrona.swift.
//
// Każde okno aplikacji to koło z miniaturą, wszystkie na wspólnej „cieczy" w barwie
// aplikacji. Koła ciasno upakowane: okno na wierzchu największe, w środku, reszta wokół.
// Każde powoli dryfuje wokół swojego miejsca, każde w swoim rytmie — sąsiedzi raz się
// zbliżają i ciecz łączy ich mostkiem, raz oddalają i mostek pęka. Na otwarcie koła
// wypływają z ikony na pasku; gdy kursor jest nad gronem, dryf przycicha (łatwiej trafić),
// a koło pod kursorem staje i rośnie.

/// Punkt w układzie grona: x w prawo, y w górę, początek na środku dolnej krawędzi
/// prostokąta obejmującego koła w spoczynku.
struct PunktGrona: Equatable {
    var x: Double
    var y: Double
}

enum GronoOkien {
    /// Odstęp między brzegami kół w spoczynku — mniej więcej tyle, przy ilu ciecz zaczyna
    /// łączyć koła, więc w dryfie mostki raz powstają, raz pękają.
    static let odstep = 24.0
    /// Jak daleko koło odpływa od swojego miejsca.
    static let dryf = 7.0
    /// O ile rośnie koło pod kursorem.
    static let wzrost = 6.0

    /// Koło rozmowy z nieprzeczytanymi (Wiadomości) — mniejsze od kół okien.
    static let promienRozmowy = 25.0
    /// Przy małym kole ciecz słabiej sięga do sąsiada — przy kółeczku rozmowy odstęp
    /// mniejszy, żeby i ono wisiało na cieczy.
    static let odstepRozmowy = 14.0

    /// Odstęp między brzegami dwóch kół o promieniach `a` i `b`.
    static func przerwa(_ a: Double, _ b: Double, odstep g: Double = odstep) -> Double {
        min(a, b) <= promienRozmowy + 1e-9 ? min(g, odstepRozmowy) : g
    }

    /// Promienie: najpierw okna, za nimi mniejsze koła rozmów.
    static func promienie(okien: Int, rozmow: Int) -> [Double] {
        promienie(liczba: okien) + Array(repeating: promienRozmowy, count: max(0, rozmow))
    }

    /// Promienie kół w kolejności okien: pierwsze (okno na wierzchu) większe. Im więcej
    /// okien, tym mniejsze koła — grono ma się mieścić nad paskiem.
    static func promienie(liczba n: Int) -> [Double] {
        guard n > 0 else { return [] }
        let (pierwszy, reszta): (Double, Double)
        switch n {
        case ...3: (pierwszy, reszta) = (62, 50)
        case ...6: (pierwszy, reszta) = (56, 44)
        case ...10: (pierwszy, reszta) = (50, 38)
        default: (pierwszy, reszta) = (44, 32)
        }
        return [pierwszy] + Array(repeating: reszta, count: n - 1)
    }

    /// Środki kół w kolejności okien. Pierwsze na środku, każde następne tam, gdzie mieści
    /// się najbliżej środka (z odstępem od wszystkich), przy czym odległość w pionie liczy
    /// się mocniej — grono wychodzi szerokie, nie wysokie, bo nad paskiem więcej miejsca
    /// jest w poziomie. Za każdym razem to samo dla tych samych promieni.
    static func uklad(_ r: [Double], odstep g: Double = odstep) -> [PunktGrona] {
        guard !r.isEmpty else { return [] }
        var s: [(x: Double, y: Double)] = [(0, 0)]
        for i in r.indices.dropFirst() {
            let ri = r[i]
            let sumaX = s.reduce(0) { $0 + $1.x }
            var najlepszy: (x: Double, y: Double, ocena: Double)?
            func sprobuj(_ x: Double, _ y: Double) {
                for (j, p) in s.enumerated() where hypot(x - p.x, y - p.y) < r[j] + ri + przerwa(r[j], ri, odstep: g) - 1e-6 { return }
                // W dół (ku paskowi) drożej niż w górę — grono rośnie w górę jak piramida.
                let ocena = x * x + (y > 0 ? 3 : 5) * y * y
                guard let b = najlepszy else { najlepszy = (x, y, ocena); return }
                if ocena < b.ocena - 1e-6 * max(1, b.ocena) { najlepszy = (x, y, ocena); return }
                guard ocena <= b.ocena + 1e-6 * max(1, b.ocena) else { return }
                // Remis (układ jest symetryczny): to miejsce, które lepiej równoważy grono
                // na boki, a przy dalszym remisie — wyższe.
                let rownowaga = abs(sumaX + x), rownowagaB = abs(sumaX + b.x)
                if rownowaga < rownowagaB - 1e-6 || (abs(rownowaga - rownowagaB) <= 1e-6 && y > b.y + 1e-6) {
                    najlepszy = (x, y, ocena)
                }
            }
            for (j, p) in s.enumerated() {
                let dj = r[j] + ri + przerwa(r[j], ri, odstep: g)
                // Dookoła jednego koła…
                for k in 0..<72 {
                    let a = Double(k) * .pi / 36
                    sprobuj(p.x + dj * cos(a), p.y + dj * sin(a))
                }
                // …i w szczelinach styku z dwoma naraz — tam grono jest najciaśniejsze.
                for (m, q) in s.enumerated() where m > j {
                    let dm = r[m] + ri + przerwa(r[m], ri, odstep: g)
                    let dx = q.x - p.x, dy = q.y - p.y, d = hypot(dx, dy)
                    guard d > 1e-9, d <= dj + dm, d >= abs(dj - dm) else { continue }
                    let a = (dj * dj - dm * dm + d * d) / (2 * d)
                    let h = sqrt(max(0, dj * dj - a * a))
                    let sx = p.x + a * dx / d, sy = p.y + a * dy / d
                    sprobuj(sx - h * dy / d, sy + h * dx / d)
                    sprobuj(sx + h * dy / d, sy - h * dx / d)
                }
            }
            // Dookoła ostatniego koła zawsze jest wolne miejsce, więc `najlepszy` jest.
            s.append(najlepszy.map { ($0.x, $0.y) } ?? (0, 0))
        }
        let lewo = s.indices.map { s[$0].x - r[$0] }.min()!
        let prawo = s.indices.map { s[$0].x + r[$0] }.max()!
        let dol = s.indices.map { s[$0].y - r[$0] }.min()!
        return s.map { PunktGrona(x: $0.x - (lewo + prawo) / 2, y: $0.y - dol) }
    }

    /// Wymiary prostokąta obejmującego koła w spoczynku.
    static func obrys(liczba n: Int, rozmow: Int = 0) -> (szerokosc: Double, wysokosc: Double) {
        let r = promienie(okien: n, rozmow: rozmow)
        let s = uklad(r)
        guard !s.isEmpty else { return (0, 0) }
        let prawo = s.indices.map { s[$0].x + r[$0] }.max()!
        let gora = s.indices.map { s[$0].y + r[$0] }.max()!
        return (2 * prawo, gora)
    }

    /// „1 rozmowa", „3 rozmowy", „5 rozmów".
    static func opisRozmow(liczba n: Int) -> String {
        let reszta10 = n % 10, reszta100 = n % 100
        if n == 1 { return "1 rozmowa" }
        if (2...4).contains(reszta10) && !(12...14).contains(reszta100) { return "\(n) rozmowy" }
        return "\(n) rozmów"
    }

    /// „1 okno", „3 okna", „5 okien", „22 okna".
    static func opis(liczba n: Int) -> String {
        let reszta10 = n % 10, reszta100 = n % 100
        if n == 1 { return "1 okno" }
        if (2...4).contains(reszta10) && !(12...14).contains(reszta100) { return "\(n) okna" }
        return "\(n) okien"
    }
}

/// Ruch kół grona: sprężyna do miejsca z układu, a na niej powolny dryf.
final class RuchGrona {
    struct Polozenie: Equatable {
        let id: Int
        let x: Double
        let y: Double
        let r: Double
        /// 0…1: na ile to koło pod kursorem (obwódka, krzyżyk).
        let najechanie: Double
        /// 0…1: widoczność miniatury. Przy wypływaniu z ikony płynie sama ciecz — miniatury
        /// w drodze wchodziłyby jedna na drugą — a miniatura pojawia się u celu.
        let miniatura: Double
    }

    private struct Kolo {
        var x, y, r: Double
        var vx = 0.0, vy = 0.0, vr = 0.0
        var cx, cy, cr: Double
        var ruszaO: Double
        /// Kolejny numer koła — od niego rytm i faza dryfu, różne dla każdego.
        let numer: Int
        var wzrost = 0.0
        var znika = false
        /// Jeszcze w drodze od ikony na pasku.
        var wyplywa = false
    }

    /// Sprężyna miejsc: wypłynięcie z ikony trwa ok. pół sekundy, z lekkim dobiciem.
    static let sztywnosc = 70.0
    static let tlumienie = 13.0
    /// Na otwarcie koła wypływają z ikony po kolei, co tyle sekund.
    static let opoznienie = 0.04

    private var kola: [Int: Kolo] = [:]
    private var licznik = 0
    private var ostatni: Double?
    /// 0 — pełny dryf, 1 — przycichły (kursor nad gronem). Zmienia się płynnie.
    private var spokoj = 0.0

    var kursorNad = false
    var najechane: Int?
    /// „Ogranicz ruch" w macOS: koła od razu na miejscach, bez wypływania z ikony,
    /// dryfu i rośnięcia pod kursorem (zostaje obwódka); znikające znikają od razu.
    var bezRuchu = false

    /// Nowe miejsca kół (w kolejności okien). Nowe koła wypływają z `zrodla` (otwarcie:
    /// ikona na pasku) po kolei, a bez źródła rosną na swoim miejscu; koła, których
    /// zabrakło, maleją do zera i znikają.
    func ustaw(_ cele: [(id: Int, x: Double, y: Double, r: Double)], teraz: Double, zrodlo: PunktGrona? = nil) {
        for (i, c) in cele.enumerated() {
            if var k = kola[c.id] {
                (k.cx, k.cy, k.cr, k.znika) = (c.x, c.y, c.r, false)
                kola[c.id] = k
            } else if bezRuchu {
                kola[c.id] = Kolo(x: c.x, y: c.y, r: c.r, cx: c.x, cy: c.y, cr: c.r,
                                  ruszaO: teraz, numer: licznik)
                licznik += 1
            } else {
                let start = zrodlo ?? PunktGrona(x: c.x, y: c.y)
                kola[c.id] = Kolo(x: start.x, y: start.y, r: zrodlo == nil ? 0 : c.r * 0.3,
                                  cx: c.x, cy: c.y, cr: c.r,
                                  ruszaO: teraz + (zrodlo == nil ? 0 : Double(i) * Self.opoznienie),
                                  numer: licznik, wyplywa: zrodlo != nil)
                licznik += 1
            }
        }
        let zostaja = Set(cele.map(\.id))
        if bezRuchu { kola = kola.filter { zostaja.contains($0.key) } }
        for (id, var k) in kola where !zostaja.contains(id) {
            k.znika = true
            k.cr = 0
            k.ruszaO = teraz
            kola[id] = k
        }
    }

    /// Koła w chwili `teraz` (sekundy, ten sam zegar co w `ustaw`), w kolejności powstania.
    func krok(teraz: Double) -> [Polozenie] {
        let dt = min(1.0 / 30, max(0, teraz - (ostatni ?? teraz)))
        ostatni = teraz
        spokoj += ((kursorNad ? 1 : 0) - spokoj) * min(1, dt * 6)
        let podkroki = 4
        let h = dt / Double(podkroki)
        let k0 = Self.sztywnosc, c0 = Self.tlumienie
        for (id, var k) in kola {
            if bezRuchu {
                (k.x, k.y, k.r, k.vx, k.vy, k.vr) = (k.cx, k.cy, k.cr, 0, 0, 0)
            } else if teraz >= k.ruszaO {
                for _ in 0..<podkroki {
                    k.vx += (-k0 * (k.x - k.cx) - c0 * k.vx) * h
                    k.vy += (-k0 * (k.y - k.cy) - c0 * k.vy) * h
                    k.vr += (-k0 * (k.r - k.cr) - c0 * k.vr) * h
                    k.x += k.vx * h
                    k.y += k.vy * h
                    k.r += k.vr * h
                }
            }
            if k.wyplywa && hypot(k.x - k.cx, k.y - k.cy) < 1 { k.wyplywa = false }
            let cel: Double = id == najechane && !k.znika ? 1 : 0
            k.wzrost = bezRuchu ? cel : k.wzrost + (cel - k.wzrost) * min(1, dt * 10)
            kola[id] = k
        }
        kola = kola.filter { !$0.value.znika || $0.value.r > 0.5 }
        return kola.sorted { $0.value.numer < $1.value.numer }.map { id, k in
            // Koło pod kursorem stoi; reszta dryfuje, ciszej, gdy kursor jest nad gronem.
            let a = bezRuchu ? 0 : GronoOkien.dryf * (1 - 0.65 * spokoj) * (1 - k.wzrost)
            let n = Double(k.numer)
            let dx = a * sin(teraz * (0.55 + 0.13 * Double(k.numer % 3)) + n * 2.1)
            let dy = a * sin(teraz * (0.7 + 0.11 * Double(k.numer % 4)) + n * 1.7 + 1)
            // W drodze: miniatura widoczna od 40 pt przed celem, w pełni od 15 pt.
            let miniatura = k.wyplywa ? max(0, min(1, (40 - hypot(k.x - k.cx, k.y - k.cy)) / 25)) : 1
            return Polozenie(id: id, x: k.x + dx, y: k.y + dy,
                             r: max(0, k.r + (bezRuchu ? 0 : GronoOkien.wzrost * k.wzrost)), najechanie: k.wzrost,
                             miniatura: miniatura)
        }
    }

    /// Czy koła dojechały na swoje miejsca (dryf się nie liczy).
    var naMiejscach: Bool {
        kola.values.allSatisfy {
            abs($0.x - $0.cx) < 0.01 && abs($0.y - $0.cy) < 0.01 && abs($0.r - $0.cr) < 0.01
        }
    }
}
