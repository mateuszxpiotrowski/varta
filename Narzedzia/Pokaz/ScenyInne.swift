import AppKit
import SwiftUI

// MARK: - Sceny: kalendarz, zasobnik, menu aplikacji, okna nad paskiem, rozmieszczanie,
// koło menu w Finderze, kursory

/// Menu przyklejone dołem do paska (popUpAboveBar): prawa albo lewa krawędź podana.
func ramkaMenuNadPaskiem(_ pozycje: [PozycjaMenu], szerokosc: CGFloat, lewo: CGFloat? = nil, prawo: CGFloat? = nil) -> CGRect {
    let h = MakietaMenu.wysokosc(pozycje)
    let x = lewo ?? ((prawo ?? PokazEkran.szerokosc) - szerokosc)
    return CGRect(x: x, y: PokazEkran.gora - 2 - h, width: szerokosc, height: h)
}

/// Indeks pozycji menu pod punktem (tylko zwykłe pozycje).
func pozycjaMenu(_ p: CGPoint, _ pozycje: [PozycjaMenu], _ ramka: CGRect) -> Int? {
    guard ramka.contains(p) else { return nil }
    var y = ramka.minY + 5
    for (i, m) in pozycje.enumerated() {
        if p.y >= y && p.y < y + m.wysokosc {
            if case .pozycja = m { return i }
            return nil
        }
        y += m.wysokosc
    }
    return nil
}

/// Środek pozycji menu o danym indeksie.
func srodekPozycji(_ i: Int, _ pozycje: [PozycjaMenu], _ ramka: CGRect, x: CGFloat = 70) -> CGPoint {
    let y = ramka.minY + 5 + pozycje.prefix(i).reduce(0) { $0 + $1.wysokosc } + pozycje[i].wysokosc / 2
    return CGPoint(x: ramka.minX + x, y: y)
}

// MARK: Kalendarz pod zegarem

final class TerminyPokazowe: ZrodloTerminow {
    let dane: [Termin]
    init(_ dane: [Termin]) { self.dane = dane }
    var dostep: DostepTerminow { .jest }
    func nadajZgode() {}
    func otworz(_ d: Dzien) {}
    func wczytaj(od: Dzien, do koniec: Dzien, gotowe: @escaping ([Dzien: [Termin]], [String: NSColor]) -> Void) {
        gotowe(Terminy.wedlugDni(dane, od: od, do: koniec, kalendarz: .current),
               ["praca": .systemBlue, "dom": .systemOrange, "urodziny": .systemPurple])
    }
}

@MainActor
final class ScenaKalendarz: PokazScena {
    let nazwa = "kalendarz"
    let kadr = CGRect(x: 900, y: 240, width: 540, height: 660)
    let czas = 6.6
    let szerokoscGif = 900

    private let klik = 1.2
    private let widok: WidokMiesiaca
    private var obrazy: [String: NSImage] = [:]
    private let stan = Wspolne.pasek()
    private lazy var menu: [PozycjaMenu] = [
        .widok(AnyView(EmptyView()), widok.frame.height), .separator,
        .pozycja("Otwórz Kalendarz", symbol: "calendar"), .pozycja("Data i godzina…", symbol: "clock"),
    ]
    private lazy var ramka = ramkaMenuNadPaskiem(menu, szerokosc: widok.frame.width + 10, prawo: PokazEkran.szerokosc - 4)

    init() {
        let k = Calendar.current
        func d(_ dzien: Int, _ h: Int, _ m: Int = 0) -> Date {
            k.date(from: DateComponents(year: 2026, month: 12, day: dzien, hour: h, minute: m))!
        }
        let terminy = [
            Termin(tytul: "Team stand-up", poczatek: d(9, 9, 30), koniec: d(9, 10), calyDzien: false, kalendarz: "praca"),
            Termin(tytul: "Project review", poczatek: d(9, 16), koniec: d(9, 17), calyDzien: false, kalendarz: "praca"),
            Termin(tytul: "Emma's birthday", poczatek: d(10, 0), koniec: d(11, 0), calyDzien: true, kalendarz: "urodziny"),
            Termin(tytul: "Dentist", poczatek: d(10, 8), koniec: d(10, 9), calyDzien: false, kalendarz: "dom"),
            Termin(tytul: "Sprint planning", poczatek: d(10, 14), koniec: d(10, 15), calyDzien: false, kalendarz: "praca"),
            Termin(tytul: "Gym", poczatek: d(10, 18), koniec: d(10, 19), calyDzien: false, kalendarz: "dom"),
            Termin(tytul: "Christmas Eve dinner", poczatek: d(24, 17), koniec: d(24, 21), calyDzien: false, kalendarz: "dom"),
            Termin(tytul: "Movie night", poczatek: d(18, 19), koniec: d(18, 21), calyDzien: false, kalendarz: "dom"),
        ]
        widok = WidokMiesiaca(dzis: Dzien(2026, 12, 9), zrodlo: TerminyPokazowe(terminy))
        // Godzina z zegara na pasku (14:25): poranne spotkanie minęło, popołudniowe jeszcze nie.
        let teraz = d(9, 14, 25)
        widok.zegar = { teraz }
    }

    /// Środek dnia w widoku miesiąca (współrzędne widoku, y w dół) — jak WidokMiesiaca.srodek.
    private func srodekDnia(_ d: Dzien) -> CGPoint {
        let siatka = KalendarzPolski.siatka(rok: 2026, miesiac: 12)
        for (w, rzad) in siatka.enumerated() {
            if let k = rzad.firstIndex(of: d) {
                return CGPoint(x: 14 + CGFloat(k) * 34 + (k >= 5 ? 12 : 0) + 17, y: 10 + 30 + 22 + CGFloat(w) * 30 + 15)
            }
        }
        return .zero
    }

    private func naEkranie(_ d: Dzien) -> CGPoint {
        let s = srodekDnia(d)
        return CGPoint(x: ramka.minX + 5 + s.x, y: ramka.minY + 5 + s.y)
    }

    private func obrazMiesiaca(_ najechany: Dzien?) -> NSImage {
        let klucz = najechany.map { "\($0.dzien)" } ?? "-"
        if let o = obrazy[klucz] { return o }
        widok.najechany = najechany
        let o = obraz(widoku: widok)
        obrazy[klucz] = o
        return o
    }

    private lazy var trasa: Trasa = {
        let zegar = MakietaPaska.srodekPrawej("zegar", stan)
        return Trasa([(0, CGPoint(x: 1100, y: 640)), (0.3, CGPoint(x: 1100, y: 640)), (1.0, zegar), (1.4, zegar),
                      (2.0, naEkranie(Dzien(2026, 12, 25))), (3.2, naEkranie(Dzien(2026, 12, 25))),
                      (3.7, naEkranie(Dzien(2026, 12, 10))), (4.9, naEkranie(Dzien(2026, 12, 10))),
                      (5.4, naEkranie(Dzien(2026, 12, 20))), (czas, naEkranie(Dzien(2026, 12, 20)))])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = stan
        var nad: [AnyView] = []
        if t >= klik {
            let dni = [Dzien(2026, 12, 25), Dzien(2026, 12, 10), Dzien(2026, 12, 20)]
            let najechany = dni.first { hypot(naEkranie($0).x - p.x, naEkranie($0).y - p.y) < 14 }
            var pozycje = menu
            pozycje[0] = .widok(Image(nsImage: obrazMiesiaca(najechany)).doAny(), widok.frame.height)
            nad.append(MakietaMenu(pozycje: pozycje, szerokosc: ramka.width, widocznosc: Czas.postep(t, klik, 0.08))
                .position(x: ramka.midX, y: ramka.midY).doAny())
            s.najechane = "zegar"
        } else {
            s.najechane = Wspolne.pod(p, s)
        }
        return ekran(okna: Wspolne.okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: [(klik, p)], wcisniety: abs(t - klik) < 0.08, t: t), t: t)
    }
}

// MARK: Zasobnik i „Nie usypiaj"

@MainActor
final class ScenaZasobnik: PokazScena {
    let nazwa = "zasobnik"
    let kadr = CGRect(x: 880, y: 560, width: 560, height: 340)
    let czas = 7.6
    let szerokoscGif = 900

    private let stan: StanPaska = {
        var s = Wspolne.pasek()
        s.schowane = [.glosnosc, .bateria]
        return s
    }()
    private let klikStrzalki = 1.0, zamknijStrzalke = 2.6
    private let klikTabletki = 3.4, wlacz = 4.7, ponownie = 5.8

    private var menuStrzalki: [PozycjaMenu] {
        let rzad = HStack(spacing: 0) {
            MakietaPaska(stan: stan).ikonaZasobnika(.glosnosc)
            MakietaPaska(stan: stan).ikonaZasobnika(.bateria)
        }.padding(.horizontal, 6)
        return [.widok(rzad.doAny(), 48), .separator, .pozycja("Wybierz ikony na pasku…", symbol: "slider.horizontal.3")]
    }
    private func menuTabletki(_ wlaczona: Bool) -> [PozycjaMenu] {
        [.naglowek(NieUsypiajReguly.opis(wlaczony: wlaczona, klapa: false, ekranGasnie: false)), .separator,
         .pozycja("Nie usypiaj", symbol: "pill", zaznaczona: wlaczona),
         .pozycja("Ekran może gasnąć", symbol: "display"),
         .pozycja("Także po zamknięciu klapy…", symbol: "laptopcomputer")]
    }

    private lazy var strzalka = MakietaPaska.srodekPrawej("strzalka", stan)
    private lazy var tabletka = MakietaPaska.srodekPrawej("tabletka", stan)
    private lazy var ramkaStrzalki = ramkaMenuNadPaskiem(menuStrzalki, szerokosc: 250, lewo: strzalka.x - 16)
    private lazy var ramkaTabletki = ramkaMenuNadPaskiem(menuTabletki(false), szerokosc: 400, prawo: PokazEkran.szerokosc - 4)
    private lazy var trasa: Trasa = {
        let bateria = CGPoint(x: ramkaStrzalki.minX + 5 + 6 + 38 + 32, y: ramkaStrzalki.minY + 5 + 24)
        let nieUsypiaj = srodekPozycji(2, menuTabletki(false), ramkaTabletki)
        return Trasa([(0, CGPoint(x: 1100, y: 660)), (0.3, CGPoint(x: 1100, y: 660)), (0.9, strzalka), (1.4, strzalka),
                      (1.9, bateria), (2.3, bateria), (2.5, strzalka), (2.9, strzalka), (klikTabletki - 0.1, tabletka),
                      (3.8, tabletka), (4.4, nieUsypiaj), (4.9, nieUsypiaj), (5.6, tabletka), (czas, tabletka)])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = stan
        s.tabletka = t >= wlacz
        var nad: [AnyView] = []
        if t >= klikStrzalki && t < zamknijStrzalke {
            nad.append(MakietaMenu(pozycje: menuStrzalki, szerokosc: ramkaStrzalki.width, widocznosc: Czas.postep(t, klikStrzalki, 0.08))
                .position(x: ramkaStrzalki.midX, y: ramkaStrzalki.midY).doAny())
            s.najechane = "strzalka"
            // Najechana bateria w rzędzie schowanych ikon.
            if p.y < PokazEkran.gora - 10 {
                nad.append(Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 64, height: 48)
                    .position(x: ramkaStrzalki.minX + 5 + 6 + 38 + 32, y: ramkaStrzalki.minY + 5 + 24).doAny())
            }
        } else if (t >= klikTabletki && t < wlacz) || t >= ponownie {
            let pozycje = menuTabletki(t >= wlacz)
            let od = t >= ponownie ? ponownie : klikTabletki
            nad.append(MakietaMenu(pozycje: pozycje, szerokosc: ramkaTabletki.width,
                                   podswietlona: pozycjaMenu(p, pozycje, ramkaTabletki), widocznosc: Czas.postep(t, od, 0.08))
                .position(x: ramkaTabletki.midX, y: ramkaTabletki.midY).doAny())
            s.najechane = "tabletka"
        } else {
            s.najechane = Wspolne.pod(p, s)
        }
        let kliki = [klikStrzalki, zamknijStrzalke, klikTabletki, wlacz, ponownie]
        return ekran(okna: Wspolne.okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: kliki.map { ($0, trasa.w($0)) },
                                            wcisniety: kliki.contains { abs(t - $0) < 0.08 }, t: t), t: t)
    }
}

// MARK: Menu aplikacji i „Rozmieść okno"

@MainActor
final class ScenaMenuAplikacji: PokazScena {
    let nazwa = "menu-aplikacji"
    let kadr = CGRect(x: 0, y: 220, width: 1080, height: 680)
    let czas = 7.4
    let szerokoscGif = 1080

    private let stan = Wspolne.pasek()
    private let klik = 1.0, wybor = 5.4
    private let menu: [PozycjaMenu] = ["Safari", "File", "Edit", "View", "History", "Bookmarks", "Window", "Help"]
        .map { .pozycja($0, symbol: nil, podmenu: true) } + [.separator, .pozycja("Rozmieść okno", symbol: nil, podmenu: true)]
    private let plik: [PozycjaMenu] = [
        .pozycja("New Window", symbol: nil, skrot: "⌘N"), .pozycja("New Private Window", symbol: nil, skrot: "⇧⌘N"),
        .pozycja("New Tab", symbol: nil, skrot: "⌘T"), .pozycja("Open File…", symbol: nil, skrot: "⌘O"), .separator,
        .pozycja("Close Window", symbol: nil, skrot: "⇧⌘W"), .pozycja("Close Tab", symbol: nil, skrot: "⌘W"),
        .pozycja("Save As…", symbol: nil, skrot: "⌘S"), .separator, .pozycja("Print…", symbol: nil, skrot: "⌘P"),
    ]
    private lazy var rozmiesc: [PozycjaMenu] = {
        var m: [PozycjaMenu] = []
        var grupa: String?
        for a in Uklady.wbudowane.prefix(11) {
            if let g = grupa, g != a.grupa { m.append(.separator) }
            grupa = a.grupa
            m.append(.pozycja(a.nazwa, symbol: nil, skrot: Self.skroty[a.id]))
        }
        m += [.separator, .pozycja("Ustawienia rozmieszczania…", symbol: "slider.horizontal.3")]
        return m
    }()
    private static let skroty = ["wLewo": "⌥⌘←", "wPrawo": "⌥⌘→", "lewaPolowa": "⌃⌥←", "prawaPolowa": "⌃⌥→",
                                 "gornaPolowa": "⌃⌥↑", "dolnaPolowa": "⌃⌥↓", "lewaGorna": "⌃⌥U", "prawaGorna": "⌃⌥I",
                                 "lewaDolna": "⌃⌥J", "prawaDolna": "⌃⌥K", "lewaTrzecia": "⌃⌥D"]

    private lazy var ramka = ramkaMenuNadPaskiem(menu, szerokosc: 200, lewo: 8)
    private func podmenu(_ pozycje: [PozycjaMenu], _ szer: CGFloat, przy i: Int) -> CGRect {
        let h = MakietaMenu.wysokosc(pozycje)
        let gora = min(srodekPozycji(i, menu, ramka).y - 17, PokazEkran.gora - 2 - h)
        return CGRect(x: ramka.maxX - 4, y: gora, width: szer, height: h)
    }
    private lazy var ramkaPliku = podmenu(plik, 260, przy: 1)
    private lazy var ramkaRozmiesc = podmenu(rozmiesc, 420, przy: 9)
    private lazy var trasa: Trasa = {
        let przycisk = MakietaPaska.srodekMenuApki(stan)
        let p1 = srodekPozycji(1, menu, ramka), p9 = srodekPozycji(9, menu, ramka)
        let nowe = srodekPozycji(0, plik, ramkaPliku, x: 90)
        let lewa = srodekPozycji(3, rozmiesc, ramkaRozmiesc, x: 120)
        return Trasa([(0, CGPoint(x: 420, y: 640)), (0.3, CGPoint(x: 420, y: 640)), (0.9, przycisk), (1.3, przycisk),
                      (1.8, p1), (2.4, nowe), (3.2, nowe),
                      (3.6, CGPoint(x: p9.x + 60, y: p1.y + 20)), (4.0, p9), (4.4, CGPoint(x: ramkaRozmiesc.minX + 60, y: p9.y)),
                      (5.1, lewa), (czas, lewa)])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = stan
        var nad: [AnyView] = []
        var okna = Wspolne.okna
        if t >= klik && t < wybor {
            s.najechane = "menuApki"
            var podswietlona = pozycjaMenu(p, menu, ramka)
            let wPliku = ramkaPliku.contains(p) && (t < 3.4)
            let wRozmiesc = ramkaRozmiesc.contains(p) && t > 4.2
            if wPliku { podswietlona = 1 }
            if wRozmiesc { podswietlona = 9 }
            nad.append(MakietaMenu(pozycje: menu, szerokosc: ramka.width, podswietlona: podswietlona,
                                   widocznosc: Czas.postep(t, klik, 0.08)).position(x: ramka.midX, y: ramka.midY).doAny())
            if podswietlona == 1 {
                nad.append(MakietaMenu(pozycje: plik, szerokosc: ramkaPliku.width, podswietlona: pozycjaMenu(p, plik, ramkaPliku))
                    .position(x: ramkaPliku.midX, y: ramkaPliku.midY).doAny())
            }
            if podswietlona == 9 {
                nad.append(MakietaMenu(pozycje: rozmiesc, szerokosc: ramkaRozmiesc.width,
                                       podswietlona: pozycjaMenu(p, rozmiesc, ramkaRozmiesc))
                    .position(x: ramkaRozmiesc.midX, y: ramkaRozmiesc.midY).doAny())
            }
        } else {
            s.najechane = Wspolne.pod(p, s)
        }
        if t >= wybor {
            // „Lewa połowa": okno Safari na lewej połowie obszaru nad paskiem.
            let r = Geometria.ramka(Prostokat(0, 0, 0.5, 1), w: PokazEkran.roboczy)
            okna = [(Wspolne.notatki, Wspolne.ramkaNotatek), (Wspolne.safari, r)]
        }
        return ekran(okna: okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: [(klik, p), (wybor, p)],
                                            wcisniety: abs(t - klik) < 0.08 || abs(t - wybor) < 0.08, t: t), t: t)
    }
}

// MARK: Okna kończą się nad paskiem (Dock schowany całkiem)

@MainActor
final class ScenaNadPaskiem: PokazScena {
    let nazwa = "okna-nad-paskiem"
    let kadr = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let czas = 4.6
    let szerokoscGif = 1200

    private let start = CGRect(x: 300, y: 140, width: 760, height: 500)
    private let klik = 1.4
    /// macOS „Wypełnij" rozciąga okno do dolnej krawędzi (przy schowanym Docku zostawia 4 pt).
    private let wypelnione = CGRect(x: 0, y: 0, width: 1440, height: 896)
    private let poprawka = 1.4 + 0.3 + 0.25 + 0.08
    private lazy var zielony = CGPoint(x: start.minX + 14 + 2 * 20 + 6, y: start.minY + 22)
    private lazy var trasa = Trasa([(0, CGPoint(x: 820, y: 720)), (0.3, CGPoint(x: 820, y: 720)), (1.2, zielony),
                                    (1.6, zielony), (2.4, CGPoint(x: 760, y: 420)), (czas, CGPoint(x: 760, y: 420))])

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var r = start
        if t >= klik { r = Czas.miedzy(start, wypelnione, Czas.plynnie(Czas.postep(t, klik, 0.3))) }
        if t >= poprawka {
            // Varta skraca okno do górnej krawędzi paska (DolEkranu.poprawka).
            let cel = DolEkranu.poprawka(okno: wypelnione, ekran: CGRect(origin: .zero, size: PokazEkran.rozmiar),
                                         wysokoscPaska: PokazEkran.pasek, mozeZmienicRozmiar: true) ?? wypelnione
            r = cel
        }
        var s = Wspolne.pasek()
        s.aktywna = Apki.notatki
        let okno = MakietaOkna(tytul: "Shopping List", rodzaj: .notatki)
        // Stopka okna (liczba notatek, „Nowa notatka") — widać, czy dół okna jest pod paskiem.
        let stopka = HStack(spacing: 10) {
            Text("6 items · 2 checked").font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Image(systemName: "square.and.pencil").font(.system(size: 14))
            Text("New Note").font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 16)
        .frame(width: r.width, height: 34)
        .background(Color(white: 0.19))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .clipShape(DolneRogi(promien: 14))
        .position(x: r.midX, y: r.maxY - 17)
        var nad: [AnyView] = []
        if t >= poprawka {
            nad.append(Kapsula(wysokosc: 30) {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("The window now ends above the bar")
                }
                .font(.system(size: 13, weight: .medium))
            }
            .fixedSize()
            .opacity(Czas.postep(t, poprawka + 0.2, 0.2))
            .position(x: 720, y: 760).doAny())
        }
        return ekran(okna: [(MakietaOkna(tytul: "Weather — Warsaw", rodzaj: .pogoda, aktywne: false), Wspolne.ramkaSafari), (okno, r)],
                     pasek: s, pod: [stopka.doAny()], nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: [(klik, p)], wcisniety: abs(t - klik) < 0.08, t: t),
                     klawisze: [PokazKlawisz("⌥", 1.1, 1.6)], klawiszeW: CGPoint(x: 720, y: 70), t: t)
    }
}

/// Prostokąt zaokrąglony tylko u dołu — stopka okna (UnevenRoundedRectangle jest dopiero od macOS 14).
struct DolneRogi: Shape {
    let promien: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - promien))
        p.addQuadCurve(to: CGPoint(x: r.maxX - promien, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + promien, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - promien), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: Rozmieszczanie okien

@MainActor
final class ScenaRozmieszczanie: PokazScena {
    let nazwa = "rozmieszczanie"
    let kadr = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let czas = 8.6
    let szerokoscGif = 1200

    private let start = CGRect(x: 360, y: 130, width: 820, height: 560)
    /// Kolejne kroki „W lewo" (½ → ¼ góra → ¼ dół → ⅓ → ⅓ środek), potem „W prawo" i maksymalizacja.
    private static let podpisy = ["Left: ½", "Left: top ¼", "Left: bottom ¼", "Left: ⅓", "Left: middle ⅓",
                                  "Right: ½", "Maximize"]
    private lazy var kroki: [(Double, [String], CGRect)] = {
        let wLewo = Uklady.akcja("wLewo")!.kroki, wPrawo = Uklady.akcja("wPrawo")!.kroki
        let obszar = PokazEkran.roboczy
        func r(_ u: Prostokat) -> CGRect { Geometria.ramka(u, w: obszar) }
        return [(0.7, ["⌥", "⌘", "←"], r(wLewo[0])), (1.7, ["⌥", "⌘", "←"], r(wLewo[1])), (2.7, ["⌥", "⌘", "←"], r(wLewo[2])),
                (3.7, ["⌥", "⌘", "←"], r(wLewo[3])), (4.7, ["⌥", "⌘", "←"], r(wLewo[4])), (5.8, ["⌥", "⌘", "→"], r(wPrawo[0])),
                (6.9, ["⌃", "⌥", "↩"], r(Prostokat(0, 0, 1, 1)))]
    }()

    func klatka(_ t: Double) -> AnyView {
        let r = kroki.last { t >= $0.0 }?.2 ?? start
        var klawisze: [PokazKlawisz] = []
        for k in kroki { klawisze += k.1.map { PokazKlawisz($0, k.0 - 0.12, k.0 + 0.25) } }
        // Tylko klawisze ostatniego skrótu — kolejne zastępują poprzednie.
        let biezace = kroki.last { t >= $0.0 - 0.12 }
        let widoczne = klawisze.filter { k in biezace.map { abs(k.od - ($0.0 - 0.12)) < 0.001 } ?? false }
        var s = Wspolne.pasek()
        s.aktywna = Apki.safari
        var nad: [AnyView] = []
        if let i = kroki.lastIndex(where: { t >= $0.0 }) {
            nad.append(Kapsula(wysokosc: 30) {
                Text(Self.podpisy[i]).font(.system(size: 13, weight: .medium))
            }
            .fixedSize()
            .position(x: 1180, y: 740).doAny())
        }
        return ekran(okna: [(Wspolne.notatki, Wspolne.ramkaNotatek), (Wspolne.safari, r)], pasek: s, nad: nad,
                     klawisze: widoczne, klawiszeW: CGPoint(x: 1180, y: 790), t: t)
    }
}

// MARK: Koło menu w Finderze

/// Wycinek pierścienia koła — ta sama geometria co RadialMenuView.sector.
struct WycinekKola: Shape {
    let indeks: Int
    let liczba: Int
    let promien: CGFloat
    let dziura: CGFloat

    func path(in _: CGRect) -> Path {
        let origin = CGPoint(x: promien, y: promien)
        let zew = Double(promien - 4), wew = Double(dziura + 10)
        let span = 2 * Double.pi / Double(liczba)
        let middle = Double(indeks) * span - Double.pi / 2
        let polowa = 4.0
        func rog(_ r: Double, _ granica: Double, _ strona: Double) -> (CGPoint, Double) {
            let kat = granica + strona * asin(polowa / r)
            return (CGPoint(x: origin.x + r * cos(kat), y: origin.y + r * sin(kat)), kat)
        }
        let (w1, kw1) = rog(wew, middle - span / 2, 1)
        let (z1, kz1) = rog(zew, middle - span / 2, 1)
        let (w2, kw2) = rog(wew, middle + span / 2, -1)
        let (_, kz2) = rog(zew, middle + span / 2, -1)
        var p = Path()
        p.move(to: w1)
        p.addLine(to: z1)
        p.addArc(center: origin, radius: zew, startAngle: .radians(kz1), endAngle: .radians(kz2), clockwise: false)
        p.addLine(to: w2)
        p.addArc(center: origin, radius: wew, startAngle: .radians(kw2), endAngle: .radians(kw1), clockwise: true)
        p.closeSubpath()
        return p
    }
}

struct MakietaKola: View {
    let pozycje: [WheelAction]
    let wybrany: Int?
    let pojawienie: Double
    private let r = RadialMenuController.defaultRadius
    private let dziura = RadialMenuController.deadZone

    var body: some View {
        ZStack {
            ForEach(pozycje.indices, id: \.self) { i in
                let wyb = wybrany == i
                WycinekKola(indeks: i, liczba: pozycje.count, promien: r, dziura: dziura)
                    .fill(wyb ? Color.accentColor.opacity(0.85) : Szklo.panel)
                    .overlay(WycinekKola(indeks: i, liczba: pozycje.count, promien: r, dziura: dziura)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1))
                let kat = (Double(i) * 360 / Double(pozycje.count) - 90) * .pi / 180
                let d = (r - 4 + dziura + 10) / 2
                Image(systemName: pozycje[i].symbol)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(wyb ? Color.white : Color.primary)
                    .frame(width: 60, height: 60)
                    .position(x: r + cos(kat) * d, y: r + sin(kat) * d)
            }
            ZStack {
                Circle().fill(Szklo.panel).frame(width: dziura * 2, height: dziura * 2)
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1).frame(width: dziura * 2, height: dziura * 2)
                Text(wybrany == nil ? "Anuluj" : "Puść").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .position(x: r, y: r)
        }
        .frame(width: 2 * r, height: 2 * r)
        .scaleEffect(0.82 + 0.18 * pojawienie)
        .opacity(pojawienie)
    }
}

/// Kółko ładowania przytrzymania (LoadingRing).
struct MakietaLadowania: View {
    let pojawienie: Double
    let postep: Double

    var body: some View {
        ZStack {
            Circle().fill(Szklo.panel)
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 4)
            Circle().trim(from: 0, to: postep)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(2)
        }
        .frame(width: 46, height: 46)
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .scaleEffect(0.6 + 0.4 * pojawienie)
        .opacity(pojawienie)
    }
}

/// Ikona na biurku Findera.
struct IkonaBiurka: View {
    let nazwa: String
    let ikona: NSImage
    var zaznaczona = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: ikona).resizable().frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(zaznaczona ? 0.2 : 0)).padding(-3))
            Text(nazwa).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(zaznaczona ? Color.accentColor : .clear))
                .shadow(color: .black.opacity(zaznaczona ? 0 : 0.6), radius: 2, y: 1)
        }
        .frame(width: 110)
    }
}

@MainActor
final class ScenaKoloMenu: PokazScena {
    let nazwa = "kolo-menu"
    let kadr = CGRect(x: 300, y: 110, width: 840, height: 580)
    let czas = 7.2
    let szerokoscGif = 1000

    private let puste = CGPoint(x: 600, y: 400)
    private let raport = CGPoint(x: 980, y: 290)
    private let wcisniecie1 = 1.0, puszczenie1 = 2.1
    private let wcisniecie2 = 3.7, puszczenie2 = 5.0
    private let naPustym = WheelAction.standard.filter { $0.scope == .emptySpace }
    private let naPliku = WheelAction.standard.filter { $0.scope == .item }

    private lazy var trasa: Trasa = {
        let gora = CGPoint(x: puste.x, y: puste.y - 92)
        // Trzecia pozycja (Przenieś do kosza) — sektor na dole po lewej.
        let kat = (2.0 * 120 - 90) * Double.pi / 180
        let kosz = CGPoint(x: raport.x + 86 * cos(kat), y: raport.y + 86 * sin(kat))
        return Trasa([(0, CGPoint(x: 540, y: 540)), (0.3, CGPoint(x: 540, y: 540)), (0.9, puste), (1.5, puste),
                      (1.9, gora), (2.3, gora), (3.0, raport), (4.2, raport), (4.7, kosz), (5.3, kosz),
                      (6.0, CGPoint(x: 780, y: 520)), (czas, CGPoint(x: 780, y: 520))])
    }()

    private func sektor(_ p: CGPoint, srodek: CGPoint, liczba: Int) -> Int? {
        RadialMenuController.sector(pointer: CGPoint(x: p.x, y: -p.y), origin: CGPoint(x: srodek.x, y: -srodek.y),
                                    count: liczba, current: nil)
    }

    private func kolo(_ t: Double, srodek: CGPoint, od: Double, do koniec: Double, pozycje: [WheelAction], p: CGPoint) -> AnyView? {
        // Kółko ładowania po 0,1 s, koło po 0,4 s przytrzymania.
        guard t >= od + 0.1 && t < koniec else { return nil }
        if t < od + 0.4 {
            return MakietaLadowania(pojawienie: Czas.wyjscie(Czas.postep(t, od + 0.1, 0.1)),
                                    postep: Czas.postep(t, od + 0.1, 0.3)).position(srodek).doAny()
        }
        return MakietaKola(pozycje: pozycje, wybrany: sektor(p, srodek: srodek, liczba: pozycje.count),
                           pojawienie: Czas.wyjscie(Czas.postep(t, od + 0.4, 0.1))).position(srodek).doAny()
    }

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var nad: [AnyView] = []
        let folder = NSWorkspace.shared.icon(for: .folder)
        let pdf = NSWorkspace.shared.icon(for: .pdf)
        let txt = NSWorkspace.shared.icon(for: .plainText)
        var ikony: [(String, NSImage, CGPoint, Bool)] = [("Mountain Photos", folder, CGPoint(x: 980, y: 450), false),
                                                         ("notes.txt", txt, CGPoint(x: 980, y: 590), false)]
        if t < puszczenie2 + 0.05 {
            ikony.append(("Report.pdf", pdf, raport, t >= wcisniecie2))
        }
        if t >= puszczenie1 + 0.15 {
            ikony.append(("Nowy folder", folder, puste, t < wcisniecie2))
        }
        for i in ikony {
            nad.append(IkonaBiurka(nazwa: i.0, ikona: i.1, zaznaczona: i.3).position(x: i.2.x, y: i.2.y + 8).doAny())
        }
        if let k = kolo(t, srodek: puste, od: wcisniecie1, do: puszczenie1, pozycje: naPustym, p: p) { nad.append(k) }
        if let k = kolo(t, srodek: raport, od: wcisniecie2, do: puszczenie2, pozycje: naPliku, p: p) { nad.append(k) }
        let przytrzymania = [(od: wcisniecie1, do: puszczenie1), (od: wcisniecie2, do: puszczenie2)]
        return ekran(nad: nad, kursor: WarstwaKursora(punkt: p, wcisniety: wcisnietyMysz(t, przytrzymania), t: t), t: t)
    }
}

// MARK: Kursory

@MainActor
final class ScenaKursory: PokazScena {
    let nazwa = "kursory"
    let kadr = CGRect(x: 230, y: 150, width: 980, height: 600)
    let czas = 3.2
    let szerokoscGif = 1000

    private static let role: [(String, String)] = [
        ("com.apple.coregraphics.Arrow", "Arrow"), ("com.apple.coregraphics.IBeam", "Text"),
        ("com.apple.cursor.13", "Link"), ("com.apple.coregraphics.Wait", "Wait"), ("com.apple.cursor.12", "Hand"),
        ("com.apple.cursor.5", "Copy"), ("com.apple.cursor.19", "Resize ↔"), ("com.apple.cursor.25", "Poof"),
    ]
    private lazy var zasoby: [[CursorAsset?]] = CursorSet.all.map { z in Self.role.map { z.cursor(for: $0.0)?.makeAsset() } }

    func klatka(_ t: Double) -> AnyView {
        let siatka = VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Text("Built-in cursor sets").font(.system(size: 18, weight: .bold)).frame(width: 190, alignment: .leading)
                ForEach(Self.role.indices, id: \.self) { i in
                    Text(Self.role[i].1).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 86)
                }
            }
            ForEach(CursorSet.all.indices, id: \.self) { z in
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CursorSet.all[z].name).font(.system(size: 14, weight: .semibold))
                        Text(CursorSet.all[z].subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .frame(width: 190, alignment: .leading)
                    ForEach(Self.role.indices, id: \.self) { r in
                        self.komorka(self.zasoby[z][r], t)
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 940)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Szklo.panel))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
        .position(x: kadr.midX, y: kadr.midY)
        return ekran(nad: [siatka.doAny()], t: t)
    }

    private func komorka(_ a: CursorAsset?, _ t: Double) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.86))
            if let a {
                let i = a.frameDuration > 0 ? Int(t / a.frameDuration) % a.frames.count : 0
                Image(decorative: a.frames[i], scale: 1).resizable().interpolation(.high).frame(width: 40, height: 40)
            }
        }
        .frame(width: 70, height: 62)
        .frame(width: 86)
    }
}
