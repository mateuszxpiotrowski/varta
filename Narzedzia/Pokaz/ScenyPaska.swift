import AppKit
import SwiftUI

// MARK: - Sceny: pasek, podgląd okien, pył, Wiadomości, ⌘Tab, pełny ekran

/// Cały ekran: tapeta, okna, pasek, warstwy nad nim, klawisze i kursor.
@MainActor
func ekran(okna: [(MakietaOkna, CGRect)] = [], pasek: StanPaska? = nil, pasekY: CGFloat = 0,
           pod: [AnyView] = [], nad: [AnyView] = [], kursor: WarstwaKursora? = nil,
           klawisze: [PokazKlawisz] = [], klawiszeW: CGPoint = CGPoint(x: 720, y: 780), t: Double = 0) -> AnyView {
    ZStack(alignment: .topLeading) {
        Tapeta()
        ForEach(okna.indices, id: \.self) { i in OknoNaBiurku(okno: okna[i].0, ramka: okna[i].1) }
        // Warstwy między oknami a paskiem.
        ForEach(pod.indices, id: \.self) { pod[$0] }
        if let pasek {
            MakietaPaska(stan: pasek).position(x: PokazEkran.szerokosc / 2, y: MakietaPaska.srodekY + pasekY)
        }
        ForEach(nad.indices, id: \.self) { nad[$0] }
        WarstwaKlawiszy(klawisze: klawisze, t: t).position(klawiszeW)
        if let kursor { kursor }
    }
    .frame(width: PokazEkran.szerokosc, height: PokazEkran.wysokosc)
    .doAny()
}

enum Wspolne {
    static func pasek() -> StanPaska {
        StanPaska(pozycje: [
            PozycjaPaska(apka: Apki.finder, dziala: true, okien: 1),
            PozycjaPaska(apka: Apki.safari, dziala: true, okien: 4),
            PozycjaPaska(apka: Apki.poczta, dziala: true, okien: 1, plakietka: "3"),
            PozycjaPaska(apka: Apki.wiadomosci, dziala: true, okien: 1, plakietka: "5"),
            PozycjaPaska(apka: Apki.kalendarz),
            PozycjaPaska(apka: Apki.notatki, dziala: true, okien: 1),
            PozycjaPaska(apka: Apki.muzyka),
            PozycjaPaska(apka: Apki.zdjecia),
            PozycjaPaska(apka: Apki.terminal, dziala: true, okien: 2, przypieta: false),
        ], aktywna: Apki.safari)
    }

    static let safari = MakietaOkna(tytul: "Weather — Warsaw", rodzaj: .pogoda)
    static let notatki = MakietaOkna(tytul: "Shopping List", rodzaj: .notatki, aktywne: false)
    static let ramkaSafari = CGRect(x: 430, y: 120, width: 880, height: 600)
    static let ramkaNotatek = CGRect(x: 120, y: 70, width: 760, height: 520)

    static var okna: [(MakietaOkna, CGRect)] { [(notatki, ramkaNotatek), (safari, ramkaSafari)] }

    static let szerokosciPrawej: [String: CGFloat] = [
        "pobrane": 44, "kosz": 44, "strzalka": 32, "tabletka": 38, "siec": 36, "glosnosc": 38,
        "bateria": 64, "zegar": MakietaPaska.zegar, "zasilanie": MakietaPaska.zasilanie,
    ]

    /// Co na pasku jest pod kursorem — dla podświetlenia jak w HoverBox.
    static func pod(_ p: CGPoint, _ s: StanPaska) -> String? {
        guard p.y >= PokazEkran.gora else { return nil }
        if abs(p.x - MakietaPaska.srodekStartu(s).x) <= MakietaPaska.bok / 2 { return "start" }
        let w = MakietaPaska.szerokoscIkony(s)
        for poz in s.pozycje where abs(p.x - MakietaPaska.srodek(poz.id, s).x) <= w * poz.udzial / 2 { return poz.id }
        var prawe = ["pobrane", "kosz", "zegar", "zasilanie"]
        if !s.schowane.isEmpty { prawe.append("strzalka") }
        let zasobnik: [IkonaZasobnika: String] = [.nieUsypiaj: "tabletka", .siec: "siec", .glosnosc: "glosnosc", .bateria: "bateria"]
        prawe += s.naPasku.compactMap { zasobnik[$0] }
        for id in prawe where abs(p.x - MakietaPaska.srodekPrawej(id, s).x) <= szerokosciPrawej[id]! / 2 { return id }
        let m = MakietaPaska.srodekMenuApki(s)
        if abs(p.x - m.x) <= MakietaPaska.szerokoscMenuApki(s.aktywna?.nazwa ?? "Finder") / 2 { return "menuApki" }
        return nil
    }
}

// MARK: Pasek — przegląd

@MainActor
final class ScenaPasek: PokazScena {
    let nazwa = "pasek"
    let kadr = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let czas = 6.4
    let szerokoscGif = 1200

    private lazy var trasa: Trasa = {
        let s = Wspolne.pasek()
        let x = { (a: Apka) in MakietaPaska.srodek(a.id, s).x }
        let y = MakietaPaska.srodekY
        return Trasa([(0, CGPoint(x: 760, y: 520)), (0.5, CGPoint(x: 760, y: 520)),
                      (1.3, CGPoint(x: x(Apki.finder), y: y)), (1.6, CGPoint(x: x(Apki.safari), y: y)),
                      (1.9, CGPoint(x: x(Apki.poczta), y: y)), (2.2, CGPoint(x: x(Apki.wiadomosci), y: y)),
                      (2.5, CGPoint(x: x(Apki.kalendarz), y: y)), (2.9, CGPoint(x: x(Apki.notatki), y: y)),
                      (3.4, CGPoint(x: x(Apki.notatki), y: y)),
                      (4.4, MakietaPaska.srodekPrawej("zegar", s)), (4.9, MakietaPaska.srodekPrawej("zegar", s)),
                      (5.7, MakietaPaska.srodekMenuApki(s)), (6.4, MakietaPaska.srodekMenuApki(s))])
    }()
    private let klik = 3.1

    func klatka(_ t: Double) -> AnyView {
        var s = Wspolne.pasek()
        let p = trasa.w(t)
        var okna = Wspolne.okna
        if t >= klik {
            s.aktywna = Apki.notatki
            okna = [(MakietaOkna(tytul: "Weather — Warsaw", rodzaj: .pogoda, aktywne: false), Wspolne.ramkaSafari),
                    (MakietaOkna(tytul: "Shopping List", rodzaj: .notatki), Wspolne.ramkaNotatek)]
        }
        s.najechane = Wspolne.pod(p, s)
        return ekran(okna: okna, pasek: s,
                     kursor: WarstwaKursora(punkt: p, klikniecia: [(klik, p)], wcisniety: abs(t - klik) < 0.08, t: t), t: t)
    }
}

// MARK: Podgląd okien

@MainActor
final class ScenaPodglad: PokazScena {
    let nazwa = "podglad-okien"
    let kadr = CGRect(x: 360, y: 440, width: 760, height: 460)
    let czas = 8.2
    let szerokoscGif = 960

    private let stan = Wspolne.pasek()
    private let pokazanie = 1.55
    private let zamkniecie = 5.0
    private let wybor = 6.9
    private var grono: GronoPokaz!
    private var pyl: PylPokaz?
    private lazy var trasa: TrasaZywa = budujTrase()
    /// Gdzie padło kliknięcie — fala zostaje w miejscu, choć koło pod kursorem dryfuje.
    private var miejscaKlikniec: [Double: CGPoint] = [:]

    private static let okna: [(String, RodzajOkna, Bool)] = [
        ("Weather — Warsaw", .pogoda, false), ("Pierogi — Recipe", .przepis, false),
        ("Views and Modifiers — Documentation", .dokumentacja, false), ("10-Day Forecast", .pogoda, true),
    ]

    init() {
        let ikona = MakietaPaska.srodek(Apki.safari.id, stan)
        grono = GronoPokaz(apka: Apki.safari, okna: Self.okna.enumerated().map { i, o in
            OknoGrona(id: i + 1, tytul: o.0, obraz: Miniaturki.dla(MakietaOkna(tytul: o.0, rodzaj: o.1)), zminimalizowane: o.2)
        }, ikonaX: ikona.x, teraz: pokazanie)
    }

    /// Kursor jedzie do bieżącego położenia koła (z fizyki poprzedniej klatki).
    private func budujTrase() -> TrasaZywa {
        let ikona = MakietaPaska.srodek(Apki.safari.id, stan)
        let start = CGPoint(x: 900, y: 560)
        let kolo = { [unowned self] (id: Int) -> () -> CGPoint in { self.grono.kolo(id)?.srodek ?? ikona } }
        let krzyzyk = { [unowned self] in self.grono.krzyzyk(3) ?? ikona }
        return TrasaZywa([(0, { start }), (0.3, { start }), (1.1, { ikona }), (2.3, { ikona }),
                          (2.9, kolo(2)), (3.5, kolo(2)), (4.0, kolo(3)), (4.3, kolo(3)), (4.75, krzyzyk), (5.4, krzyzyk),
                          (6.3, kolo(2)), (czas, kolo(2))])
    }

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        for k in [zamkniecie, wybor] where t >= k && miejscaKlikniec[k] == nil { miejscaKlikniec[k] = p }
        var s = stan
        s.najechane = Wspolne.pod(p, s)
        var nad: [AnyView] = []
        var okna = Wspolne.okna
        if t >= pokazanie && t < wybor {
            if t >= zamkniecie && pyl == nil { pyl = grono.rozsyp(3, teraz: t) }
            nad.append(grono.klatka(t, kursor: p))
        }
        if let pyl { nad.append(pyl.widok(t)) }
        if t >= wybor {
            // Klik w koło „Pierogi ruskie" podnosi to okno.
            okna = [(Wspolne.notatki, Wspolne.ramkaNotatek),
                    (MakietaOkna(tytul: "Pierogi — Recipe", rodzaj: .przepis), Wspolne.ramkaSafari)]
        }
        return ekran(okna: okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: miejscaKlikniec.map { ($0.key, $0.value) },
                                            wcisniety: abs(t - zamkniecie) < 0.08 || abs(t - wybor) < 0.08, t: t), t: t)
    }
}

// MARK: Pył — ikona zamkniętej aplikacji

@MainActor
final class ScenaPyl: PokazScena {
    let nazwa = "pyl"
    let kadr = CGRect(x: 600, y: 560, width: 640, height: 340)
    let czas = 4.6
    let szerokoscGif = 1000

    private let stan: StanPaska = {
        var s = Wspolne.pasek()
        s.pozycje[s.pozycje.count - 1] = PozycjaPaska(apka: Apki.mapy, dziala: true, okien: 1, przypieta: false)
        return s
    }()
    private let prawyKlik = 0.9
    private let zakoncz = 2.0
    private let pylOd = 2.15
    private var pyl: PylPokaz?
    private lazy var ikona = MakietaPaska.srodek(Apki.mapy.id, stan)
    private lazy var menu: [PozycjaMenu] = [
        .naglowek("Maps"), .separator,
        .pozycja("Pokaż", symbol: nil), .pozycja("Przypnij do menu Start", symbol: nil),
        .pozycja("Przypnij do paska zadań", symbol: nil), .pozycja("Pokaż w Finderze", symbol: nil), .separator,
        .pozycja("Ukryj", symbol: nil), .pozycja("Zakończ", symbol: nil),
    ]
    private lazy var ramkaMenu: CGRect = {
        let h = MakietaMenu.wysokosc(menu)
        return CGRect(x: ikona.x, y: ikona.y - h, width: 220, height: h)
    }()
    private lazy var trasa: Trasa = {
        let zak = CGPoint(x: ramkaMenu.minX + 60, y: ramkaMenu.maxY - 5 - 12)
        return Trasa([(0, CGPoint(x: 820, y: 640)), (0.2, CGPoint(x: 820, y: 640)), (prawyKlik - 0.1, ikona),
                      (1.2, ikona), (1.7, zak), (czas, zak)])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = stan
        var nad: [AnyView] = []
        let ostatnia = s.pozycje.count - 1
        if t >= prawyKlik && t < zakoncz {
            let pod = Int(((p.y - ramkaMenu.minY - 5) / 24).rounded(.down))
            let podswietlona = ramkaMenu.contains(p) && pod >= 0 && pod < menu.count ? podIndeks(p) : nil
            nad.append(MakietaMenu(pozycje: menu, szerokosc: ramkaMenu.width, podswietlona: podswietlona,
                                   widocznosc: Czas.postep(t, prawyKlik, 0.08))
                .position(x: ramkaMenu.midX, y: ramkaMenu.midY).doAny())
        } else {
            s.najechane = Wspolne.pod(p, s)
        }
        if t >= pylOd {
            if pyl == nil {
                pyl = PylPokaz(obraz: Apki.mapy.ikona, ramka: MakietaPaska.ramkaIkony(Apki.mapy.id, stan), start: pylOd)
            }
            s.pozycje[ostatnia].ikonaWidoczna = false
            s.pozycje[ostatnia].dziala = false
            // Miejsce zamyka się, gdy pył odleci.
            let zamykanie = Czas.postep(t, pyl!.koniec, 0.25)
            s.pozycje[ostatnia].udzial = 1 - CGFloat(Czas.plynnie(zamykanie))
            s.najechane = nil
            nad.append(pyl!.widok(t))
        }
        return ekran(okna: Wspolne.okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: [(prawyKlik, ikona), (zakoncz, p)],
                                            wcisniety: abs(t - prawyKlik) < 0.08 || abs(t - zakoncz) < 0.08, t: t), t: t)
    }

    private func podIndeks(_ p: CGPoint) -> Int? {
        var y = ramkaMenu.minY + 5
        for (i, m) in menu.enumerated() {
            if p.y >= y && p.y < y + m.wysokosc {
                if case .pozycja = m { return i }
                return nil
            }
            y += m.wysokosc
        }
        return nil
    }
}

// MARK: Wiadomości

@MainActor
final class ScenaWiadomosci: PokazScena {
    let nazwa = "wiadomosci"
    let kadr = CGRect(x: 380, y: 480, width: 720, height: 420)
    let czas = 6.0
    let szerokoscGif = 1100

    private let stan = Wspolne.pasek()
    private let pokazanie = 1.45
    private var grono: GronoPokaz!
    private lazy var trasa: Trasa = budujTrase()

    private func budujTrase() -> Trasa {
        let ikona = MakietaPaska.srodek(Apki.wiadomosci.id, stan)
        let r = GronoOkien.promienie(okien: 1, rozmow: 3)
        let s = GronoOkien.uklad(r)
        let ramka = grono.ramka
        let dno = CGPoint(x: ramka.width / 2, y: ramka.height - WindowPeek.margines)
        let k = { (i: Int) in
            CGPoint(x: ramka.minX + dno.x + CGFloat(s[i].x), y: ramka.minY + dno.y - CGFloat(s[i].y))
        }
        return Trasa([(0, CGPoint(x: 900, y: 560)), (0.3, CGPoint(x: 900, y: 560)), (1.0, ikona), (2.1, ikona),
                      (2.6, k(1)), (3.7, k(1)), (4.2, k(3)), (czas, k(3))])
    }

    init() {
        let ikona = MakietaPaska.srodek(Apki.wiadomosci.id, stan)
        grono = GronoPokaz(apka: Apki.wiadomosci,
                           okna: [OknoGrona(id: 1, tytul: "Messages",
                                            obraz: Miniaturki.dla(MakietaOkna(tytul: "Messages", rodzaj: .wiadomosci)))],
                           rozmowy: [RozmowaGrona(id: -1, nazwa: "Emma Clark", inicjaly: "EC", nieprzeczytane: 2, opis: "See you at 6?"),
                                     RozmowaGrona(id: -2, nazwa: "Tom", inicjaly: "T", nieprzeczytane: 1, opis: "I'll call you back tonight"),
                                     RozmowaGrona(id: -3, nazwa: "Family", inicjaly: nil, nieprzeczytane: 2,
                                                  opis: "Mom: Dinner on Sunday at 5?")],
                           ikonaX: ikona.x, teraz: pokazanie)
    }

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = stan
        s.najechane = Wspolne.pod(p, s)
        var nad: [AnyView] = []
        if t >= pokazanie { nad.append(grono.klatka(t, kursor: p)) }
        return ekran(okna: Wspolne.okna, pasek: s, nad: nad, kursor: WarstwaKursora(punkt: p, t: t), t: t)
    }
}

// MARK: ⌘Tab

@MainActor
final class ScenaPrzelacznik: PokazScena {
    let nazwa = "przelacznik"
    let kadr = CGRect(x: 228, y: 250, width: 984, height: 450)
    let czas = 6.4
    let szerokoscGif = 984

    private let karuzela: KaruzelaPokaz
    private let taby: [(Double, Int, String)] = [(0.7, 1, "Tab"), (1.5, 1, "Tab"), (2.3, 1, "Tab"), (3.1, 1, "Tab"), (3.9, -1, "←")]
    private let puszczenie = 4.8
    private var wykonane = 0

    private static let pozycje: [(Apka, String?, RodzajOkna?)] = [
        (Apki.safari, "Weather — Warsaw", .pogoda), (Apki.notatki, "Shopping List", .notatki),
        (Apki.terminal, "website — zsh", .terminal), (Apki.poczta, "Inbox", .poczta),
        (Apki.finder, "Documents", .finder), (Apki.muzyka, nil, nil), (Apki.zdjecia, "Library", .zdjecia),
    ]

    init() {
        karuzela = KaruzelaPokaz(Self.pozycje.map { a, tytul, rodzaj in
            PozycjaKaruzeli(apka: a, tytul: tytul, obraz: rodzaj.map { Miniaturki.dla(MakietaOkna(tytul: tytul ?? "", rodzaj: $0)) })
        })
    }

    func klatka(_ t: Double) -> AnyView {
        while wykonane < taby.count && t >= taby[wykonane].0 {
            karuzela.przesun(o: taby[wykonane].1, teraz: taby[wykonane].0)
            wykonane += 1
        }
        var klawisze = [PokazKlawisz("⌘", 0.4, puszczenie)]
        klawisze += taby.map { PokazKlawisz($0.2, $0.0, $0.0 + 0.16) }
        var nad: [AnyView] = []
        // Pusty pulpit — karuzela czytelna; po puszczeniu ⌘ wybrane okno wychodzi na wierzch.
        var okna: [(MakietaOkna, CGRect)] = []
        if t >= taby[0].0 && t < puszczenie + 0.1 {
            let o = 1 - Czas.postep(t, puszczenie, 0.1)
            nad.append(karuzela.klatka(t).opacity(o)
                .position(x: PokazEkran.szerokosc / 2, y: 250 + KaruzelaPokaz.rozmiar.height / 2 + 40).doAny())
        }
        if t >= puszczenie {
            // Wybrane w karuzeli okno (Poczta) wychodzi na wierzch.
            let o = CGRect(x: 330, y: 190, width: 780, height: 500)
            let w = Czas.wyjscie(Czas.postep(t, puszczenie, 0.2))
            okna = [(MakietaOkna(tytul: "Inbox", rodzaj: .poczta),
                     Czas.miedzy(o.insetBy(dx: 30, dy: 20), o, w))]
        }
        var s = Wspolne.pasek()
        if t >= puszczenie { s.aktywna = Apki.poczta }
        return ekran(okna: okna, pasek: s, nad: nad, klawisze: klawisze, klawiszeW: CGPoint(x: 720, y: 660), t: t)
    }
}

// MARK: Pełny ekran

@MainActor
final class ScenaPelnyEkran: PokazScena {
    let nazwa = "pelny-ekran"
    let kadr = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let czas = 6.2
    let szerokoscGif = 1200

    /// Pilnowanie krawędzi co 80 ms: wysunięcie przy kursorze na samym dole (≤ 1 pt),
    /// schowanie 1,5 s po tym, jak kursor jest wyżej niż pasek + 8 pt.
    private let wysuniecie = 1.45
    private let schowanie = 3.35 + 1.5
    private let trasa = Trasa([(0, CGPoint(x: 760, y: 560)), (0.4, CGPoint(x: 760, y: 560)), (1.3, CGPoint(x: 700, y: 899)),
                               (1.9, CGPoint(x: 700, y: 896)), (2.8, CGPoint(x: 640, y: 876)), (3.2, CGPoint(x: 640, y: 876)),
                               (3.9, CGPoint(x: 820, y: 620)), (6.2, CGPoint(x: 820, y: 620))])

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        // PasekEkranu.wysun/schowaj: wjazd spod krawędzi w 0,16 s.
        let w = Czas.wyjscie(Czas.postep(t, wysuniecie, 0.16)) * (1 - Czas.wyjscie(Czas.postep(t, schowanie, 0.16)))
        var s = Wspolne.pasek()
        s.pozycje[7].dziala = true
        s.pozycje[7].okien = 1
        s.aktywna = Apki.zdjecia
        s.najechane = w > 0.9 ? Wspolne.pod(p, s) : nil
        let pelne = MakietaOkna(tytul: "Library", rodzaj: .zdjecia)
        return ZStack(alignment: .topLeading) {
            Color.black
            pelne.clipShape(Rectangle()).frame(width: PokazEkran.szerokosc, height: PokazEkran.wysokosc)
            if w > 0 {
                MakietaPaska(stan: s)
                    .shadow(color: .black.opacity(0.3), radius: 10)
                    .position(x: PokazEkran.szerokosc / 2, y: MakietaPaska.srodekY + MakietaPaska.bok * CGFloat(1 - w))
            }
            WarstwaKursora(punkt: p, t: t)
        }
        .frame(width: PokazEkran.szerokosc, height: PokazEkran.wysokosc)
        .doAny()
    }
}
