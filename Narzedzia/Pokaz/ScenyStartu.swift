import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Sceny: menu Start, wyszukiwanie, przeciąganie, wyszukiwanie zaawansowane

extension MakietaStartu {
    func naEkranie() -> AnyView {
        position(x: Self.ramka.midX, y: Self.ramka.midY).doAny()
    }
}

/// Tekst wpisywany znak po znaku od chwili `od`, co `tempo` sekund; potem kasowanie.
struct Pisanie {
    let tekst: String
    let od: Double
    var tempo = 0.11
    var kasowanieOd: Double?

    func w(_ t: Double) -> String {
        guard t >= od else { return "" }
        let n = min(tekst.count, Int((t - od) / tempo) + 1)
        var s = String(tekst.prefix(n))
        if let k = kasowanieOd, t >= k {
            let usun = Int((t - k) / 0.04) + 1
            s = String(s.dropLast(min(s.count, usun)))
        }
        return s
    }

    var koniec: Double { od + Double(tekst.count) * tempo }
}

// MARK: Menu Start

@MainActor
final class ScenaStart: PokazScena {
    let nazwa = "menu-start"
    let kadr = CGRect(x: 320, y: 50, width: 800, height: 850)
    let czas = 7.6
    let szerokoscGif = 1000

    private let stan = Wspolne.pasek()
    private let otwarcie = 1.2
    private let litera = "N"
    private let cel = Apki.notatki
    private let klikLitery = 4.9
    private let zamkniecie = 6.6

    private lazy var celLitery = MakietaStartu.przewiniecieDoLitery(litera)
    /// Wiersz aplikacji docelowej w liście „Wszystkie aplikacje" po skoku do litery.
    private lazy var wierszCelu: CGPoint = {
        var kolumna = 0
        let i = MakietaStartu.elementy.firstIndex {
            if case .wiersz("az-", let a) = $0, let k = a.firstIndex(of: cel) { kolumna = k; return true }
            return false
        }!
        let kol = (MakietaStartu.listaSzer - 4) / 2
        return CGPoint(x: MakietaStartu.listaX + kol * (CGFloat(kolumna) + 0.4),
                       y: MakietaStartu.y(elementu: i) + 20 - celLitery)
    }()
    private lazy var trasa: Trasa = {
        let start = MakietaPaska.srodekStartu(stan)
        let poczta = MakietaStartu.srodekKafla(Apki.poczta), mapy = MakietaStartu.srodekKafla(Apki.mapy)
        let lista = CGPoint(x: MakietaStartu.listaX + 300, y: 520)
        return Trasa([(0, CGPoint(x: 900, y: 560)), (0.3, CGPoint(x: 900, y: 560)), (1.0, start), (1.3, start),
                      (1.9, poczta), (2.3, poczta), (2.6, mapy), (2.9, mapy), (3.2, lista), (4.0, lista),
                      (4.6, MakietaStartu.srodekLitery(litera)), (5.1, MakietaStartu.srodekLitery(litera)),
                      (5.8, wierszCelu), (czas, wierszCelu)])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = stan
        var nad: [AnyView] = []
        if t >= otwarcie && t < zamkniecie + 0.15 {
            var m = StanStartu()
            m.kursorTekstu = Int(t * 2) % 2 == 0
            m.otwarcie = Czas.wyjscie(Czas.postep(t, otwarcie, 0.18)) * (1 - Czas.postep(t, zamkniecie, 0.15))
            // Przewijanie kółkiem, potem skok do litery.
            let przewiniete = 380 * Czas.plynnie(Czas.postep(t, 3.2, 0.8))
            m.przewiniecie = t < klikLitery ? przewiniete
                : Czas.miedzy(przewiniete, celLitery, Czas.wyjscie(Czas.postep(t, klikLitery, 0.15)))
            m.najechane = najechaneWStarcie(p, m.przewiniecie)
            nad.append(MakietaStartu(stan: m).naEkranie())
        } else {
            s.najechane = Wspolne.pod(p, s)
        }
        var okna = Wspolne.okna
        if t >= zamkniecie {
            s.aktywna = cel
            okna = [(MakietaOkna(tytul: "Weather — Warsaw", rodzaj: .pogoda, aktywne: false), Wspolne.ramkaSafari),
                    (MakietaOkna(tytul: "Shopping List", rodzaj: .notatki), Wspolne.ramkaNotatek)]
        }
        return ekran(okna: okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, klikniecia: [(otwarcie, p), (klikLitery, p), (zamkniecie, p)],
                                            wcisniety: [otwarcie, klikLitery, zamkniecie].contains { abs(t - $0) < 0.08 }, t: t),
                     t: t)
    }

    private func najechaneWStarcie(_ p: CGPoint, _ przewiniecie: CGFloat) -> String? {
        let szer = (MakietaStartu.listaSzer - 20) / 6
        for a in MakietaStartu.przypiete {
            let c = MakietaStartu.srodekKafla(a, przewiniecie: przewiniecie)
            if abs(p.x - c.x) < szer / 2 && abs(p.y - c.y) < 33 && p.y > MakietaStartu.listaY { return "kafel-" + a.nazwa }
        }
        let l = MakietaStartu.srodekLitery(litera)
        if abs(p.x - l.x) < 9 && abs(p.y - l.y) < 8 { return "litera-" + litera }
        if abs(p.x - wierszCelu.x) < 150 && abs(p.y - wierszCelu.y) < 20 && przewiniecie > celLitery - 1 {
            return "wiersz-az-" + cel.nazwa
        }
        return nil
    }
}

// MARK: Wyszukiwanie w menu Start

@MainActor
final class ScenaWyszukiwanie: PokazScena {
    let nazwa = "wyszukiwanie"
    let kadr = CGRect(x: 320, y: 50, width: 800, height: 850)
    let czas = 11.0
    let szerokoscGif = 1000

    private let otwarcie = 0.55
    private let wpisy = [Pisanie(tekst: "cal", od: 1.2, kasowanieOd: 3.1),
                         Pisanie(tekst: "12*7+3", od: 3.5, kasowanieOd: 5.5),
                         Pisanie(tekst: "bluetooth", od: 5.9, tempo: 0.08, kasowanieOd: 7.8),
                         Pisanie(tekst: "invoice", od: 8.2, tempo: 0.09)]

    private static let ikonaPdf = NSWorkspace.shared.icon(for: .pdf)
    private static let ikonaFolderu = NSWorkspace.shared.icon(for: .folder)

    private func wyniki(_ q: String, _ t: Double) -> [WynikStartu] {
        guard !q.isEmpty else { return [] }
        let n = q.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "pl_PL"))
        var w: [WynikStartu] = []
        // Rachunek liczy prawdziwy kalkulator Varty, panele — jej lista Ustawień systemowych.
        if let r = Calc.evaluate(q) { w.append(.rachunek(q, r)) }
        w += Apki.wszystkie.filter {
            $0.nazwa.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "pl_PL")).hasPrefix(n)
        }.map { .apka($0) }
        if q == "invoice", t > wpisy[3].koniec + 0.35 {
            w += [.plik("Invoice 11-2026.pdf", "~/Documents/Invoices · otwarte wczoraj", Self.ikonaPdf),
                  .plik("Invoice 10-2026.pdf", "~/Documents/Invoices · otwarte 3 tygodnie temu", Self.ikonaPdf),
                  .plik("Invoices", "~/Documents · otwarte wczoraj", Self.ikonaFolderu)]
        }
        let qc = n.replacingOccurrences(of: " ", with: "")
        w += SettingsPane.matching(n, qc: qc).prefix(4).map { .panel($0.title, $0.symbol) }
        w.append(.wZawartosci(q))
        w.append(.web(q))
        return w
    }

    func klatka(_ t: Double) -> AnyView {
        var nad: [AnyView] = []
        let q = wpisy.last { t >= $0.od }?.w(t) ?? ""
        var m = StanStartu()
        m.zapytanie = q
        m.kursorTekstu = Int(t * 2) % 2 == 0
        m.otwarcie = Czas.wyjscie(Czas.postep(t, otwarcie, 0.18))
        m.wyniki = wyniki(q, t)
        if t >= otwarcie { nad.append(MakietaStartu(stan: m).naEkranie()) }
        return ekran(okna: Wspolne.okna, pasek: Wspolne.pasek(), nad: nad,
                     klawisze: [PokazKlawisz("⌥", 0.3, 0.75), PokazKlawisz("Space", 0.45, 0.75)],
                     klawiszeW: CGPoint(x: 720, y: 120), t: t)
    }
}

// MARK: Przeciąganie

@MainActor
final class ScenaPrzeciaganie: PokazScena {
    let nazwa = "przeciaganie"
    let kadr = CGRect(x: 320, y: 50, width: 800, height: 850)
    let czas = 9.2
    let szerokoscGif = 1000

    private let chwyt1 = 1.2, puszczenie1 = 2.9
    private let esc = 3.5
    private let chwyt2 = 4.8, puszczenie2 = 6.2
    private var pyl: PylPokaz?

    private let poczatek = Wspolne.pasek()
    private lazy var poWstawieniu: StanPaska = {
        var s = poczatek
        s.pozycje.insert(PozycjaPaska(apka: Apki.kalkulator), at: 2)
        return s
    }()
    private lazy var trasa: Trasa = {
        let kafel = MakietaStartu.srodekKafla(Apki.kalkulator)
        let poczta = MakietaPaska.srodek(Apki.poczta.id, poczatek)
        let muzyka = MakietaPaska.srodek(Apki.muzyka.id, poWstawieniu)
        return Trasa([(0, CGPoint(x: 880, y: 520)), (0.3, CGPoint(x: 880, y: 520)), (1.0, kafel), (chwyt1 + 0.1, kafel),
                      (2.6, CGPoint(x: poczta.x - 14, y: poczta.y - 6)), (puszczenie1, CGPoint(x: poczta.x - 14, y: poczta.y - 6)),
                      (3.4, CGPoint(x: poczta.x + 40, y: 760)), (4.0, CGPoint(x: poczta.x + 40, y: 760)),
                      (4.6, muzyka), (chwyt2 + 0.1, muzyka), (5.9, CGPoint(x: muzyka.x + 30, y: 700)),
                      (puszczenie2, CGPoint(x: muzyka.x + 30, y: 700)), (czas, CGPoint(x: muzyka.x + 30, y: 700))])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        var s = t < puszczenie1 ? poczatek : poWstawieniu
        var nad: [AnyView] = []
        // Nowa ikona wsuwa się na miejsce.
        if t >= puszczenie1 { s.pozycje[2].udzial = CGFloat(Czas.wyjscie(Czas.postep(t, puszczenie1, 0.2))) }
        // Menu Start otwarte do Esc.
        if t < esc + 0.15 {
            var m = StanStartu()
            m.kursorTekstu = false
            m.otwarcie = 1 - Czas.postep(t, esc, 0.15)
            if t >= chwyt1 && t < puszczenie1 { m.przeciagany = Apki.kalkulator.nazwa }
            if t < chwyt1 && hypot(p.x - MakietaStartu.srodekKafla(Apki.kalkulator).x, p.y - MakietaStartu.srodekKafla(Apki.kalkulator).y) < 30 {
                m.najechane = "kafel-" + Apki.kalkulator.nazwa
            }
            nad.append(MakietaStartu(stan: m).naEkranie())
        }
        // Pierwsze przeciągnięcie: kafelek z menu Start na pasek, kreska przed Pocztą.
        if t >= chwyt1 && t < puszczenie1 {
            if p.y > PokazEkran.gora - 4 { s.kreskaPrzed = Apki.poczta.id }
            nad.append(duszek(Apki.kalkulator, p))
        }
        // Drugie: przypięta Muzyka wyciągnięta nad pasek — „Odepnij z paska", puszczenie odpina.
        let muzyka = s.pozycje.firstIndex { $0.apka == Apki.muzyka }!
        if t >= chwyt2 && t < puszczenie2 {
            nad.append(duszek(Apki.muzyka, p))
            if p.y < PokazEkran.gora - 6 {
                nad.append(Kapsula(wysokosc: 24) {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.slash.fill")
                        Text("Odepnij z paska")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                }
                .fixedSize()
                .position(x: p.x + 20 + 62, y: p.y + 18 + 12).doAny())
            }
        }
        if t >= puszczenie2 {
            if pyl == nil {
                pyl = PylPokaz(obraz: Apki.muzyka.ikona, ramka: MakietaPaska.ramkaIkony(Apki.muzyka.id, s), start: puszczenie2 + 0.05)
            }
            s.pozycje[muzyka].ikonaWidoczna = false
            s.pozycje[muzyka].udzial = 1 - CGFloat(Czas.plynnie(Czas.postep(t, pyl!.koniec, 0.25)))
            nad.append(pyl!.widok(t))
        }
        if t >= esc + 0.15 && !(t >= chwyt2 && t < puszczenie2) { s.najechane = Wspolne.pod(p, s) }
        let przytrzymania = [(od: chwyt1, do: puszczenie1), (od: chwyt2, do: puszczenie2)]
        return ekran(okna: Wspolne.okna, pasek: s, nad: nad,
                     kursor: WarstwaKursora(punkt: p, wcisniety: wcisnietyMysz(t, przytrzymania), t: t),
                     klawisze: [PokazKlawisz("esc", esc, esc + 0.2)], klawiszeW: CGPoint(x: 720, y: 120), t: t)
    }

    /// Obraz przeciąganej aplikacji przy kursorze, jak systemowy obraz przeciągania.
    private func duszek(_ a: Apka, _ p: CGPoint) -> AnyView {
        AppIcon(image: a.ikona, size: 34).opacity(0.75).position(x: p.x - 4, y: p.y - 6).doAny()
    }
}

// MARK: Wyszukiwanie zaawansowane

struct PlikWyniku {
    let nazwa: String
    let folder: String
    let ikona: NSImage
    let trafienia: [(Int, String)]
}

/// Okno wyszukiwania zaawansowanego odtworzone z WidokWyszukiwania (Okno.swift): te same
/// paski i wiersze, kontrolki narysowane (ImageRenderer nie rysuje natywnych).
struct MakietaWyszukiwania: View {
    /// Szerzej niż domyślne 920 pt, żeby wszystkie opcje zmieściły się w jednym rzędzie.
    static let rozmiar = CGSize(width: 1180, height: 640)
    var tekst: String
    var kursorTekstu: Bool
    var trwa: Bool
    var stan: String
    var pliki: [PlikWyniku]
    var szukane: String
    var najechany: Int?
    var obrot: Double

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Wyszukiwanie zaawansowane").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18),
                                       Color(red: 0.16, green: 0.78, blue: 0.25)][i]).frame(width: 12, height: 12)
                    }
                    Spacer()
                }
                .padding(.leading, 14)
            }
            .frame(height: 32)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text.magnifyingglass").foregroundStyle(.secondary)
                        HStack(spacing: 1) {
                            Text(tekst)
                            Rectangle().fill(Color.primary).frame(width: 1.5, height: 17).opacity(kursorTekstu ? 1 : 0)
                        }
                        .font(.system(size: 14))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)))
                    przycisk(trwa ? "Zatrzymaj" : "Szukaj", glowny: !trwa)
                }
                HStack(spacing: 8) {
                    Text("W folderze").foregroundStyle(.secondary)
                    Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(width: 16, height: 16)
                    Text("~/Documents")
                    przycisk("Zmień", menu: true)
                    Spacer()
                    Text("Pliki:").foregroundStyle(.secondary)
                    Text("wszystkie (np. *.swift, *.txt)").foregroundStyle(Color.secondary.opacity(0.7))
                        .padding(.horizontal, 6).frame(width: 200, height: 22, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                }
                .font(.system(size: 12))
                HStack(spacing: 9) {
                    HStack(spacing: 0) {
                        Text("Dokumenty").padding(.horizontal, 10).frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.22)))
                        Text("Wszystkie pliki").padding(.horizontal, 10).frame(height: 22)
                    }
                    .padding(1)
                    .fixedSize()
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
                    pole("Wielkość liter", false)
                    pole("Całe wyrazy", false)
                    pole("Wyrażenie regularne", false)
                    pole("Bez polskich znaków", true)
                    pole("PDF i Word", true)
                    pole("Skany (OCR)", true)
                    pole("Zdjęcia (OCR)", false)
                    pole("Ukryte", false)
                    Spacer(minLength: 0)
                    przycisk("Więcej", menu: true).fixedSize()
                }
                .font(.system(size: 12))
            }
            .padding(14)
            Divider()
            HStack(spacing: 8) {
                if trwa {
                    Circle().trim(from: 0, to: 0.7).stroke(Color.secondary, lineWidth: 2)
                        .frame(width: 12, height: 12).rotationEffect(.degrees(obrot))
                }
                Text(stan).font(.system(size: 11.5)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 28)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(pliki.enumerated()), id: \.offset) { i, plik in
                    naglowek(plik)
                    ForEach(Array(plik.trafienia.enumerated()), id: \.offset) { j, tr in
                        wiersz(tr.0, tr.1, najechany: najechany == i * 100 + j)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        .frame(width: MakietaWyszukiwania.rozmiar.width, height: MakietaWyszukiwania.rozmiar.height)
        .background(Color(white: 0.15))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.13), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
    }

    private func przycisk(_ t: String, glowny: Bool = false, menu: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(t)
            if menu { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 6).fill(glowny ? Color.accentColor : Color.white.opacity(0.16)))
    }

    private func pole(_ t: String, _ zaznaczone: Bool) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3.5)
                .fill(zaznaczone ? Color.accentColor : Color.white.opacity(0.1))
                .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(Color.white.opacity(zaznaczone ? 0 : 0.25), lineWidth: 0.5))
                .overlay { if zaznaczone { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) } }
                .frame(width: 14, height: 14)
            Text(t).fixedSize()
        }
    }

    private func naglowek(_ p: PlikWyniku) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: p.ikona).resizable().frame(width: 18, height: 18)
            Text(p.nazwa).font(.system(size: 12.5, weight: .semibold))
            Text(p.folder).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Text("\(p.trafienia.count)")
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.05))
    }

    private func wiersz(_ nr: Int, _ tekst: String, najechany: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(nr)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                .frame(width: 54, alignment: .trailing)
            Text(podswietlony(tekst)).font(.system(size: 12, design: .monospaced)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2.5)
        .background(najechany ? Color.primary.opacity(0.06) : .clear)
    }

    /// Trafienie podświetlone jak w WierszTrafienia: żółte tło i pogrubienie.
    private func podswietlony(_ tekst: String) -> AttributedString {
        var a = AttributedString(tekst)
        var od = a.startIndex
        while let r = a[od...].range(of: szukane, options: .caseInsensitive) {
            a[r].backgroundColor = Color.yellow.opacity(0.45)
            a[r].font = .system(size: 12, weight: .bold, design: .monospaced)
            od = r.upperBound
        }
        return a
    }
}

@MainActor
final class ScenaWyszukiwanieZaawansowane: PokazScena {
    let nazwa = "wyszukiwanie-zaawansowane"
    let kadr = CGRect(x: 100, y: 50, width: 1240, height: 740)
    let czas = 6.2
    let szerokoscGif = 1200

    private let pisanie = Pisanie(tekst: "contract", od: 0.6, tempo: 0.12)
    private let enter = 1.5
    private let koniecSzukania = 3.6

    private static let pdf = NSWorkspace.shared.icon(for: .pdf)
    private static let docx = NSWorkspace.shared.icon(for: UTType("org.openxmlformats.wordprocessingml.document") ?? .data)
    private static let md = NSWorkspace.shared.icon(for: UTType("net.daringfireball.markdown") ?? .plainText)
    private static let txt = NSWorkspace.shared.icon(for: .plainText)

    private let pliki: [(Double, PlikWyniku)] = [
        (1.8, PlikWyniku(nazwa: "Apartment lease.pdf", folder: "~/Documents/Contracts", ikona: pdf, trafienia: [
            (3, "RESIDENTIAL LEASE CONTRACT"),
            (12, "§ 2. This contract is concluded for a fixed term of 12 months."),
            (41, "Either party may terminate the contract with one month's notice."),
        ])),
        (2.2, PlikWyniku(nazwa: "Freelance work 2026.docx", folder: "~/Documents/Contracts", ikona: docx, trafienia: [
            (1, "Freelance Contract No. 7/2026"),
            (18, "The fee is set out in a supplementary contract dated 2 March."),
        ])),
        (2.7, PlikWyniku(nazwa: "scan-car-service.pdf", folder: "~/Documents/Scans", ikona: pdf, trafienia: [
            (5, "Service contract — passenger car, inspection every 15,000 km"),
        ])),
        (3.1, PlikWyniku(nazwa: "Meeting notes.md", folder: "~/Documents/Projects", ikona: md, trafienia: [
            (14, "- send the client the framework contract (version 2)"),
            (15, "- NDA contract signed by both parties"),
        ])),
        (3.4, PlikWyniku(nazwa: "Templates.txt", folder: "~/Documents", ikona: txt, trafienia: [
            (22, "contract for services — template to fill in"),
        ])),
    ]

    private static let okno = CGRect(x: 130, y: 90, width: MakietaWyszukiwania.rozmiar.width,
                                     height: MakietaWyszukiwania.rozmiar.height)

    private lazy var trasa: Trasa = {
        // Wiersz „§ 2. Umowa…" — drugi wiersz pierwszego pliku.
        let y = Self.okno.minY + 32 + 14 + 32 + 10 + 22 + 10 + 24 + 14 + 1 + 28 + 1 + 30 + 21 + 10
        let cel = CGPoint(x: Self.okno.minX + 420, y: y)
        return Trasa([(0, CGPoint(x: 1000, y: 770)), (3.8, CGPoint(x: 1000, y: 770)), (4.8, cel), (czas, cel)])
    }()

    func klatka(_ t: Double) -> AnyView {
        let p = trasa.w(t)
        let widoczne = t >= enter ? pliki.filter { t >= $0.0 }.map(\.1) : []
        let trwa = t >= enter && t < koniecSzukania
        let przejrzane = t < enter ? 0 : Int(1284 * min(1, (t - enter) / (koniecSzukania - enter)))
        let trafienia = widoczne.reduce(0) { $0 + $1.trafienia.count }
        var stan = "Wpisz tekst i naciśnij Enter"
        if t >= enter {
            stan = "Przejrzano \(przejrzane) plików · \(trafienia) trafień w \(widoczne.count) plikach"
            if t >= 2.7 { stan += " · rozpoznano tekst w 1 skanach (następnym razem od razu)" }
            stan += String(format: " · %.1f s", min(t, koniecSzukania) - enter)
        }
        let najechany = t >= 4.8 ? 1 : nil
        let okno = MakietaWyszukiwania(tekst: pisanie.w(t), kursorTekstu: Int(t * 2) % 2 == 0, trwa: trwa, stan: stan,
                                       pliki: widoczne, szukane: "contract", najechany: najechany, obrot: t * 360)
            .position(x: Self.okno.midX, y: Self.okno.midY).doAny()
        return ekran(okna: Wspolne.okna, pasek: Wspolne.pasek(), nad: [okno],
                     kursor: WarstwaKursora(punkt: p, t: t),
                     klawisze: [PokazKlawisz("↩", enter, enter + 0.2)], klawiszeW: CGPoint(x: 720, y: 770), t: t)
    }
}
