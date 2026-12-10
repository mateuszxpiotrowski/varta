import AppKit

// MARK: - Kalendarz w menu pod zegarem
//
// Własny widok zamiast NSDatePicker: polskie święta wolne od pracy w niebieskich kółkach
// (kilka pod rząd — jedna kapsuła), niedziele handlowe w zielonych, weekend odsunięty
// od dni roboczych i podłożony tłem. Wydarzenia z aplikacji Kalendarz — kropki pod dniem
// w kolorach kalendarzy. Bez legendy: po najechaniu na dzień dymek mówi, co to za dzień
// i co się w nim dzieje; klik otwiera ten dzień w Kalendarzu. Daty i reguły — Swieta.swift,
// wydarzenia — Terminy.swift i Wydarzenia.swift.
//
// AppKit, nie SwiftUI: widok żyje w NSMenu, które ma własną pętlę śledzenia myszy —
// zwykły NSView dostaje w niej kliknięcia, ruchy i przewijanie, i odświeża się od razu.

/// Skąd kalendarz bierze wydarzenia (aplikacja Kalendarz — Wydarzenia.swift).
protocol ZrodloTerminow: AnyObject {
    /// Wydarzenia dni od `od` do `do`, z kolorami kalendarzy; `gotowe` na głównym wątku.
    func wczytaj(od: Dzien, do: Dzien, gotowe: @escaping ([Dzien: [Termin]], [String: NSColor]) -> Void)
    /// Pokazuje dzień w aplikacji Kalendarz.
    func otworz(_ d: Dzien)
    /// Czy pod miesiącem pokazać listę „Dziś i jutro" (albo podpowiedź o zgodzie).
    var dostep: DostepTerminow { get }
    /// Klik w podpowiedź o zgodzie: pytanie macOS albo Ustawienia systemowe.
    func nadajZgode()
}

final class WidokMiesiaca: NSView {
    private(set) var rok: Int
    private(set) var miesiac: Int
    let dzis: Dzien
    /// Bieżąca chwila — od niej zależy, które wydarzenia „Dziś” są już zakończone (przygaszone).
    var zegar: () -> Date = { Date() }
    /// Dzień pod kursorem — kółko i dymek z opisem.
    var najechany: Dzien? { didSet { if najechany != oldValue { needsDisplay = true } } }
    private var przewiniecie: CGFloat = 0
    private let zrodlo: ZrodloTerminow?
    private var terminy: [Dzien: [Termin]] = [:]
    private var kolory: [String: NSColor] = [:]
    /// Lista „Dziś i jutro" pod siatką — niezależna od pokazywanego miesiąca.
    private var agenda: [WierszAgendy] = []
    private var koloryAgendy: [String: NSColor] = [:]
    /// Wiersz listy pod kursorem (indeks w `agenda`) — podświetlony, klikalny.
    private var najechanyWiersz: Int? { didSet { if najechanyWiersz != oldValue { needsDisplay = true } } }
    /// Ostatnia lista z tego dnia: następne otwarcie menu ma od razu właściwą wysokość,
    /// zamiast urosnąć, gdy wydarzenia przyjdą z Kalendarza.
    private static var pamiecAgendy: (dzis: Dzien, wiersze: [WierszAgendy], kolory: [String: NSColor])?

    // Wymiary (pt).
    private static let bok: CGFloat = 14
    private static let kolumna: CGFloat = 34
    private static let wiersz: CGFloat = 30
    /// Odstęp między piątkiem a sobotą — weekend osobno.
    private static let przerwa: CGFloat = 12
    private static let gora: CGFloat = 10
    private static let naglowek: CGFloat = 30
    private static let dniTygodnia: CGFloat = 22
    private static let stopka: CGFloat = 8
    /// Promień kółka dnia.
    private static let promien: CGFloat = 13

    static var szerokosc: CGFloat { 2 * bok + 7 * kolumna + przerwa }
    static var wysokosc: CGFloat { gora + naglowek + dniTygodnia + 6 * wiersz + stopka }
    private static var siatkaY: CGFloat { gora + naglowek + dniTygodnia }
    /// Lista „Dziś i jutro": od kreski pod siatką.
    private static var agendaY: CGFloat { siatkaY + 6 * wiersz + 8 }
    private static let odstepAgendy: CGFloat = 8

    private static func wysokosc(_ w: WierszAgendy) -> CGFloat {
        switch w {
        case .naglowek: return 22
        case .termin: return 22
        case .brak, .wiecej: return 20
        case .pusto: return 26
        case .zgoda: return 30
        }
    }

    /// Wysokość widoku z listą pod siatką (bez listy — sam miesiąc).
    static func wysokosc(agenda: [WierszAgendy]) -> CGFloat {
        guard !agenda.isEmpty else { return wysokosc }
        return agendaY + odstepAgendy + agenda.reduce(0) { $0 + wysokosc($1) } + 6
    }

    private static let swieto = NSColor.systemBlue
    private static let handlowa = NSColor.systemGreen

    init(dzis: Dzien = KalendarzPolski.dzis(), zrodlo: ZrodloTerminow? = nil) {
        self.dzis = dzis
        self.zrodlo = zrodlo
        rok = dzis.rok
        miesiac = dzis.miesiac
        switch zrodlo?.dostep {
        case .jest?:
            if let p = Self.pamiecAgendy, p.dzis == dzis { (agenda, koloryAgendy) = (p.wiersze, p.kolory) }
            else { agenda = [.pusto] }
        case .brakZgody?: agenda = [.zgoda]
        case .wylaczone?, nil: agenda = []
        }
        super.init(frame: NSRect(x: 0, y: 0, width: Self.szerokosc, height: Self.wysokosc(agenda: agenda)))
        wczytajTerminy()
        wczytajAgende()
    }

    /// Wydarzenia dziś i jutro. Gdy lista ma inną wysokość niż dotąd, widok (i menu) rośnie
    /// albo maleje.
    private func wczytajAgende() {
        guard let zrodlo, zrodlo.dostep == .jest else { return }
        let jutro = KalendarzPolski.przesun(dzis, o: 1)
        let d = dzis
        zrodlo.wczytaj(od: dzis, do: jutro) { [weak self] t, k in
            guard let self else { return }
            let wiersze = Terminy.agenda(t, dzis: d, jutro: jutro)
            Self.pamiecAgendy = (d, wiersze, k)
            (self.agenda, self.koloryAgendy) = (wiersze, k)
            self.najechanyWiersz = nil
            let h = Self.wysokosc(agenda: wiersze)
            if h != self.frame.height { self.setFrameSize(NSSize(width: Self.szerokosc, height: h)) }
            self.needsDisplay = true
        }
    }

    /// Ramki wierszy listy (współrzędne widoku).
    private var ramkiAgendy: [NSRect] {
        var y = Self.agendaY + Self.odstepAgendy
        return agenda.map { w in
            let h = Self.wysokosc(w)
            defer { y += h }
            return NSRect(x: Self.bok - 6, y: y, width: Self.szerokosc - 2 * Self.bok + 12, height: h)
        }
    }

    private func wierszAgendy(_ p: CGPoint) -> Int? {
        ramkiAgendy.firstIndex { $0.contains(p) }.flatMap { i in
            switch agenda[i] {
            case .naglowek, .pusto: return nil      // nie do klikania
            default: return i
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func pokaz(rok: Int, miesiac: Int) {
        (self.rok, self.miesiac) = (rok, miesiac)
        najechany = nil
        needsDisplay = true
        wczytajTerminy()
    }

    /// Wydarzenia z całej siatki (z dniami sąsiednich miesięcy). Odpowiedź dla miesiąca,
    /// z którego już przewinięto, przepada.
    private func wczytajTerminy() {
        guard let zrodlo else { return }
        let siatka = KalendarzPolski.siatka(rok: rok, miesiac: miesiac)
        let (r, m) = (rok, miesiac)
        zrodlo.wczytaj(od: siatka[0][0], do: siatka[5][6]) { [weak self] t, k in
            guard let self, self.rok == r, self.miesiac == m else { return }
            (self.terminy, self.kolory) = (t, k)
            self.needsDisplay = true
        }
    }

    private func przesun(o: Int) {
        let m = KalendarzPolski.miesiac(rok: rok, miesiac: miesiac, o: o)
        pokaz(rok: m.rok, miesiac: m.miesiac)
    }

    // MARK: Układ

    private static func x(kolumny k: Int) -> CGFloat {
        bok + CGFloat(k) * kolumna + (k >= 5 ? przerwa : 0)
    }

    private static func srodek(wiersz w: Int, kolumna k: Int) -> CGPoint {
        CGPoint(x: x(kolumny: k) + kolumna / 2, y: siatkaY + CGFloat(w) * wiersz + wiersz / 2)
    }

    /// Przyciski w nagłówku: poprzedni miesiąc, dziś, następny.
    private static var przyciski: [(symbol: String, ramka: NSRect, o: Int)] {
        let p = szerokosc - bok, y = gora + 3, b: CGFloat = 24
        return [("chevron.left", NSRect(x: p - 3 * b, y: y, width: b, height: b), -1),
                ("circle.fill", NSRect(x: p - 2 * b, y: y, width: b, height: b), 0),
                ("chevron.right", NSRect(x: p - b, y: y, width: b, height: b), 1)]
    }

    private func komorka(_ p: CGPoint) -> (wiersz: Int, kolumna: Int)? {
        let w = Int(((p.y - Self.siatkaY) / Self.wiersz).rounded(.down))
        guard (0..<6).contains(w) else { return nil }
        for k in 0..<7 where (Self.x(kolumny: k)..<Self.x(kolumny: k) + Self.kolumna).contains(p.x) {
            return (w, k)
        }
        return nil
    }

    // MARK: Rysowanie

    override func draw(_ dirtyRect: NSRect) {
        let siatka = KalendarzPolski.siatka(rok: rok, miesiac: miesiac)
        let wMiesiacu = { (d: Dzien) in d.miesiac == self.miesiac }
        let swieta = KalendarzPolski.swieta(rok - 1).merging(KalendarzPolski.swieta(rok)) { a, _ in a }
            .merging(KalendarzPolski.swieta(rok + 1)) { a, _ in a }
        let handlowe = KalendarzPolski.niedzieleHandlowe(rok - 1)
            .union(KalendarzPolski.niedzieleHandlowe(rok))
            .union(KalendarzPolski.niedzieleHandlowe(rok + 1))

        // Weekend: tło pod sobotą i niedzielą, od nagłówka dni po ostatni tydzień.
        let weekend = NSRect(x: Self.x(kolumny: 5) - 2, y: Self.gora + Self.naglowek - 1,
                             width: 2 * Self.kolumna + 4, height: Self.dniTygodnia + 6 * Self.wiersz + 3)
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        NSBezierPath(roundedRect: weekend, xRadius: 9, yRadius: 9).fill()

        rysujNaglowek()

        // Nazwy dni.
        let dniAtr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        for (k, nazwa) in KalendarzPolski.dniTygodniaKrotko.enumerated() {
            rysuj(nazwa, atrybuty: dniAtr, srodek: CGPoint(x: Self.x(kolumny: k) + Self.kolumna / 2,
                                                            y: Self.gora + Self.naglowek + Self.dniTygodnia / 2))
        }

        // Dzień pod kursorem — delikatne kółko (mieści się w kapsule świąt).
        if let n = najechany {
            for (w, tydzien) in siatka.enumerated() {
                if let k = tydzien.firstIndex(of: n) {
                    let s = Self.srodek(wiersz: w, kolumna: k), r = Self.promien
                    NSColor.labelColor.withAlphaComponent(0.12).setFill()
                    NSBezierPath(ovalIn: NSRect(x: s.x - r, y: s.y - r, width: 2 * r, height: 2 * r)).fill()
                }
            }
        }

        // Święta: kółka, a kilka pod rząd w jednym tygodniu — kapsuła. Dni z sąsiednich
        // miesięcy przygaszone, więc ich ciągi liczą się osobno.
        for wMies in [true, false] {
            for c in KalendarzPolski.ciagi(siatka, { swieta[$0] != nil && wMiesiacu($0) == wMies }) {
                znacznik(od: Self.srodek(wiersz: c.wiersz, kolumna: c.od), do: Self.srodek(wiersz: c.wiersz, kolumna: c.do),
                         barwa: Self.swieto, przygaszony: !wMies)
            }
        }
        for (w, tydzien) in siatka.enumerated() {
            for (k, d) in tydzien.enumerated() where handlowe.contains(d) {
                let s = Self.srodek(wiersz: w, kolumna: k)
                znacznik(od: s, do: s, barwa: Self.handlowa, przygaszony: !wMiesiacu(d))
            }
        }

        // Liczby; dziś — pełne kółko w kolorze akcentu.
        for (w, tydzien) in siatka.enumerated() {
            for (k, d) in tydzien.enumerated() {
                let s = Self.srodek(wiersz: w, kolumna: k)
                let jestDzis = d == dzis
                if jestDzis {
                    NSColor.controlAccentColor.setFill()
                    NSBezierPath(ovalIn: NSRect(x: s.x - 12, y: s.y - 12, width: 24, height: 24)).fill()
                }
                let kolor: NSColor = jestDzis ? .white : wMiesiacu(d) ? .labelColor : .tertiaryLabelColor
                rysuj("\(d.dzien)", atrybuty: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: jestDzis ? .semibold : .regular),
                    .foregroundColor: kolor,
                ], srodek: s)
                // Wydarzenia: kropki w kolorach kalendarzy (najwyżej trzy) pod liczbą.
                let kropki = Terminy.kropki(terminy[d] ?? [])
                for (i, id) in kropki.enumerated() {
                    let x = s.x + (CGFloat(i) - CGFloat(kropki.count - 1) / 2) * 6
                    let barwa = jestDzis ? NSColor.white : (kolory[id] ?? .systemGray)
                    barwa.withAlphaComponent(wMiesiacu(d) || jestDzis ? 1 : 0.4).setFill()
                    NSBezierPath(ovalIn: NSRect(x: x - 2, y: s.y + 8, width: 4, height: 4)).fill()
                }
            }
        }

        rysujAgende()
        rysujDymek(siatka)
    }

    /// Pod kreską: „Dziś" i „Jutro" z wydarzeniami (kropka w kolorze kalendarza, godzina,
    /// tytuł; zakończone przygaszone), albo podpowiedź o zgodzie na Kalendarze.
    private func rysujAgende() {
        guard !agenda.isEmpty else { return }
        NSColor.separatorColor.setFill()
        NSRect(x: Self.bok, y: Self.agendaY, width: Self.szerokosc - 2 * Self.bok, height: 1).fill()

        let teraz = zegar()
        let akapit = NSMutableParagraphStyle()
        akapit.lineBreakMode = .byTruncatingTail
        let poboczny: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: akapit,
        ]
        for (i, (w, r)) in zip(agenda, ramkiAgendy).enumerated() {
            if i == najechanyWiersz {
                NSColor.labelColor.withAlphaComponent(0.09).setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: 0, dy: 1), xRadius: 6, yRadius: 6).fill()
            }
            let lewo = r.minX + 6, prawo = r.maxX - 6
            func tekst(_ s: String, _ atr: [NSAttributedString.Key: Any], od x: CGFloat) {
                let a = NSAttributedString(string: s, attributes: atr)
                let h = ceil(a.size().height)
                a.draw(with: NSRect(x: x, y: r.midY - h / 2, width: prawo - x, height: h),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            switch w {
            case .naglowek(let tytul, let d):
                let t = NSMutableAttributedString(string: tytul, attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor,
                ])
                t.append(NSAttributedString(string: "  " + KalendarzPolski.opis(d, biezacyRok: dzis.rok), attributes: poboczny))
                t.addAttribute(.paragraphStyle, value: akapit, range: NSRange(location: 0, length: t.length))
                let h = ceil(t.size().height)
                t.draw(with: NSRect(x: lewo, y: r.maxY - h - 2, width: prawo - lewo, height: h),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            case .termin(let t, let d):
                let minelo = Terminy.minelo(t, teraz: teraz)
                let przygaszenie: CGFloat = minelo ? 0.45 : 1
                (koloryAgendy[t.kalendarz] ?? .systemGray).withAlphaComponent(przygaszenie).setFill()
                NSBezierPath(ovalIn: NSRect(x: lewo, y: r.midY - 3.5, width: 7, height: 7)).fill()
                tekst(Terminy.godzina(t, dzien: d, kalendarz: .current), [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: minelo ? NSColor.tertiaryLabelColor : NSColor.secondaryLabelColor,
                ], od: lewo + 14)
                tekst(t.tytul, [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: minelo ? NSColor.tertiaryLabelColor : NSColor.labelColor,
                    .paragraphStyle: akapit,
                ], od: lewo + 82)
            case .brak:
                tekst("Brak wydarzeń", poboczny, od: lewo + 14)
            case .wiecej(let n, _):
                tekst("i jeszcze \(n) — pokaż w Kalendarzu", poboczny, od: lewo + 14)
            case .pusto:
                tekst("Dziś i jutro bez wydarzeń", poboczny, od: lewo)
            case .zgoda:
                let konf = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [.secondaryLabelColor]))
                if let klodka = NSImage(systemSymbolName: "lock.open", accessibilityDescription: nil)?
                    .withSymbolConfiguration(konf) {
                    let s = klodka.size
                    klodka.draw(in: NSRect(x: lewo, y: r.midY - s.height / 2, width: s.width, height: s.height))
                }
                tekst("Kliknij, aby nadać zgodę na Kalendarze", poboczny, od: lewo + 20)
            }
        }
    }

    /// Kółko (od == do) albo kapsuła przez kilka dni: obwódka i lekkie wypełnienie.
    private func znacznik(od a: CGPoint, do b: CGPoint, barwa: NSColor, przygaszony: Bool) {
        let r = Self.promien
        let ksztalt = NSBezierPath(roundedRect: NSRect(x: a.x - r, y: a.y - r, width: b.x - a.x + 2 * r, height: 2 * r),
                                   xRadius: r, yRadius: r)
        let m: CGFloat = przygaszony ? 0.35 : 1
        barwa.withAlphaComponent(0.16 * m).setFill()
        ksztalt.fill()
        barwa.withAlphaComponent(0.95 * m).setStroke()
        ksztalt.lineWidth = 1.5
        ksztalt.stroke()
    }

    private func rysujNaglowek() {
        let tytul = "\(KalendarzPolski.miesiace[miesiac - 1]) \(rok)"
        let atr: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .bold),
            .foregroundColor: NSColor.labelColor,
        ]
        let rozmiar = (tytul as NSString).size(withAttributes: atr)
        (tytul as NSString).draw(at: CGPoint(x: Self.bok + 2, y: Self.gora + (Self.naglowek - rozmiar.height) / 2 - 1),
                                 withAttributes: atr)
        let kolor: NSColor = .secondaryLabelColor
        for p in Self.przyciski {
            let konf = NSImage.SymbolConfiguration(pointSize: p.o == 0 ? 7 : 12, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [kolor]))
            guard let obraz = NSImage(systemSymbolName: p.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(konf) else { continue }
            let s = obraz.size
            obraz.draw(in: NSRect(x: p.ramka.midX - s.width / 2, y: p.ramka.midY - s.height / 2,
                                  width: s.width, height: s.height))
        }
    }

    /// Dymek przy dniu pod kursorem: „Dzień wolny od pracy" z nazwą święta albo „Niedziela
    /// handlowa", a pod spodem wydarzenia z Kalendarza (godzina i tytuł, z kropką w kolorze
    /// kalendarza). Nad dniem bez niczego — nic. Nad dniem, a gdy brak miejsca — pod nim.
    private func rysujDymek(_ siatka: [[Dzien]]) {
        guard let n = najechany, let w = siatka.firstIndex(where: { $0.contains(n) }),
              let k = siatka[w].firstIndex(of: n) else { return }
        let info = KalendarzPolski.informacja(n, biezacyRok: dzis.rok)
        let lista = terminy[n] ?? []
        guard info != nil || !lista.isEmpty else { return }

        let gruby: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ]
        let poboczny: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let akapitTerminu = NSMutableParagraphStyle()
        akapitTerminu.tabStops = [NSTextTab(textAlignment: .left, location: 60)]
        akapitTerminu.lineBreakMode = .byTruncatingTail

        var wiersze: [(tekst: NSAttributedString, kropka: NSColor?, odstepPrzed: CGFloat)] = []
        if let info {
            wiersze.append((NSAttributedString(string: info.tytul, attributes: gruby), nil, 0))
            wiersze.append((NSAttributedString(string: info.opis, attributes: poboczny), nil, 1))
        } else {
            let opis = KalendarzPolski.opis(n, biezacyRok: dzis.rok)
            wiersze.append((NSAttributedString(string: opis.prefix(1).uppercased() + opis.dropFirst(), attributes: gruby), nil, 0))
        }
        for (i, t) in lista.prefix(Terminy.wDymku).enumerated() {
            let wiersz = NSMutableAttributedString(string: Terminy.godzina(t, dzien: n, kalendarz: .current) + "\t", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
            wiersz.append(NSAttributedString(string: t.tytul, attributes: [
                .font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor.labelColor,
            ]))
            wiersz.addAttribute(.paragraphStyle, value: akapitTerminu, range: NSRange(location: 0, length: wiersz.length))
            wiersze.append((wiersz, kolory[t.kalendarz] ?? .systemGray, i == 0 ? 6 : 2))
        }
        if lista.count > Terminy.wDymku {
            wiersze.append((NSAttributedString(string: "i jeszcze \(lista.count - Terminy.wDymku)", attributes: poboczny), nil, 2))
        }

        let margines: CGFloat = 9, wcieciePodKropke: CGFloat = 12, grot: CGFloat = 5
        let wysokosci = wiersze.map { ceil($0.tekst.size().height) }
        let szer = min(wiersze.map { $0.tekst.size().width + ($0.kropka == nil ? 0 : wcieciePodKropke) }.max()! + 2 * margines,
                       bounds.width - 8)
        let wys = zip(wiersze, wysokosci).reduce(0) { $0 + $1.0.odstepPrzed + $1.1 } + 2 * 6
        let s = Self.srodek(wiersz: w, kolumna: k)
        let x = min(max(s.x - szer / 2, 4), bounds.width - 4 - szer)
        // Nad dniem, a gdy się nie zmieści — pod nim; gdy nigdzie, przy krawędzi i bez strzałki.
        let nad = s.y - Self.promien - 3 - grot - wys, pod = s.y + Self.promien + 3 + grot
        let miesciSiePod = pod + wys <= bounds.height - 2
        let wDol = nad < 2 && (miesciSiePod || s.y < bounds.height / 2)
        let zeStrzalka = nad >= 2 || miesciSiePod
        let y0 = nad >= 2 ? nad : miesciSiePod ? pod : wDol ? bounds.height - 2 - wys : 2
        let ramka = NSRect(x: x, y: y0, width: szer, height: wys)

        let ksztalt = NSBezierPath(roundedRect: ramka, xRadius: 8, yRadius: 8)
        let strzalka = NSBezierPath()
        let (podstawa, czubek) = wDol ? (ramka.minY + 0.5, ramka.minY - grot) : (ramka.maxY - 0.5, ramka.maxY + grot)
        strzalka.move(to: CGPoint(x: s.x - grot, y: podstawa))
        strzalka.line(to: CGPoint(x: s.x, y: czubek))
        strzalka.line(to: CGPoint(x: s.x + grot, y: podstawa))
        strzalka.close()
        if zeStrzalka { ksztalt.append(strzalka) }

        NSGraphicsContext.saveGraphicsState()
        let cien = NSShadow()
        cien.shadowColor = NSColor.black.withAlphaComponent(0.3)
        cien.shadowBlurRadius = 8
        cien.shadowOffset = NSSize(width: 0, height: -2)
        cien.set()
        NSColor.windowBackgroundColor.setFill()
        ksztalt.fill()
        NSGraphicsContext.restoreGraphicsState()

        var y = ramka.minY + 6
        for (wiersz, h) in zip(wiersze, wysokosci) {
            y += wiersz.odstepPrzed
            var lewo = ramka.minX + margines
            if let kropka = wiersz.kropka {
                kropka.setFill()
                NSBezierPath(ovalIn: NSRect(x: lewo, y: y + h / 2 - 3, width: 6, height: 6)).fill()
                lewo += wcieciePodKropke
            }
            let t = NSMutableAttributedString(attributedString: wiersz.tekst)
            if wiersz.kropka == nil {
                let akapit = NSMutableParagraphStyle()
                akapit.lineBreakMode = .byTruncatingTail
                t.addAttribute(.paragraphStyle, value: akapit, range: NSRange(location: 0, length: t.length))
            }
            t.draw(with: NSRect(x: lewo, y: y, width: ramka.maxX - margines - lewo, height: h),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            y += h
        }
    }

    private func rysuj(_ tekst: String, atrybuty: [NSAttributedString.Key: Any], srodek s: CGPoint) {
        let r = (tekst as NSString).size(withAttributes: atrybuty)
        (tekst as NSString).draw(at: CGPoint(x: s.x - r.width / 2, y: s.y - r.height / 2), withAttributes: atrybuty)
    }

    // MARK: Mysz

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        najechany = komorka(p).map { KalendarzPolski.siatka(rok: rok, miesiac: miesiac)[$0.wiersz][$0.kolumna] }
        najechanyWiersz = wierszAgendy(p)
    }

    override func mouseExited(with event: NSEvent) {
        najechany = nil
        najechanyWiersz = nil
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = wierszAgendy(p), let zrodlo {
            // Wiersz listy: dzień w Kalendarzu, a podpowiedź — zgoda (menu się zamyka).
            enclosingMenuItem?.menu?.cancelTracking()
            if let d = agenda[i].dzien { zrodlo.otworz(d) } else { zrodlo.nadajZgode() }
        } else if let b = Self.przyciski.first(where: { $0.ramka.insetBy(dx: -2, dy: -2).contains(p) }) {
            if b.o == 0 { pokaz(rok: dzis.rok, miesiac: dzis.miesiac) } else { przesun(o: b.o) }
        } else if let k = komorka(p) {
            // Dzień z sąsiedniego miesiąca przenosi do jego miesiąca, a dzień tego miesiąca
            // otwiera się w aplikacji Kalendarz (menu się zamyka).
            let d = KalendarzPolski.siatka(rok: rok, miesiac: miesiac)[k.wiersz][k.kolumna]
            if d.miesiac != miesiac {
                pokaz(rok: d.rok, miesiac: d.miesiac)
                najechany = d
            } else if let zrodlo {
                enclosingMenuItem?.menu?.cancelTracking()
                zrodlo.otworz(d)
            }
        }
    }

    /// Kółko myszy i gładzik przewijają miesiące.
    override func scrollWheel(with event: NSEvent) {
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 20
        if event.phase == .began { przewiniecie = 0 }
        przewiniecie += dy
        if abs(przewiniecie) >= 40 {
            przesun(o: przewiniecie > 0 ? -1 : 1)
            przewiniecie = 0
        }
    }
}
