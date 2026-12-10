import AppKit
import SwiftUI

// MARK: - Makiety paska, menu Start i menu macOS
//
// Pasek i menu Start w Varcie czytają stan systemu (uruchomione aplikacje, przypięcia,
// zdjęcie konta), więc tu są odwzorowane z ich kodu (WidokPaska.swift, WidokStart.swift):
// te same wymiary, czcionki, podświetlenia i wskaźniki, ale na wymyślonych danych.
// Materiały macOS (rozmycie tła) zastępują półprzezroczyste wypełnienia — ImageRenderer
// nie rysuje NSVisualEffectView.

enum Szklo {
    /// Materiał paska (`.menu`).
    static let pasek = Color(red: 0.13, green: 0.13, blue: 0.15).opacity(0.86)
    /// Materiał paneli i dymków (`.popover`).
    static let panel = Color(red: 0.17, green: 0.17, blue: 0.19).opacity(0.95)
    static let menu = Color(red: 0.16, green: 0.16, blue: 0.18).opacity(0.97)
}

/// Podświetlenie po najechaniu z HoverBox: kwadratowe, na całą ramkę przycisku.
struct Podswietlenie: ViewModifier {
    var najechane = false
    var aktywne = false
    func body(content: Content) -> some View {
        content.background(Rectangle().fill(Color.primary.opacity(najechane ? 0.10 : (aktywne ? 0.07 : 0))))
    }
}

extension View {
    func podswietlenie(_ najechane: Bool, aktywne: Bool = false) -> some View {
        modifier(Podswietlenie(najechane: najechane, aktywne: aktywne))
    }
}

func szerokoscTekstu(_ s: String, _ rozmiar: CGFloat, _ waga: NSFont.Weight = .regular) -> CGFloat {
    (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: rozmiar, weight: waga)]).width.rounded(.up)
}

// MARK: Pasek

struct PozycjaPaska: Identifiable {
    let apka: Apka
    var dziala = false
    var okien = 0
    var plakietka: String?
    var przypieta = true
    /// 0…1 — miejsce na pasku (wsuwanie nowej ikony, zamykanie luki po pyle).
    var udzial: CGFloat = 1
    /// Ikonę rysuje akurat co innego (pył, przeciąganie) — tu zostaje puste miejsce.
    var ikonaWidoczna = true
    var id: String { apka.id }
}

struct StanPaska {
    var pozycje: [PozycjaPaska]
    var aktywna: Apka? = Apki.finder
    /// „start", „menuApki", „pobrane", „kosz", „strzalka", „tabletka", „siec", „glosnosc",
    /// „bateria", „zegar", „zasilanie" albo identyfikator pozycji.
    var najechane: String?
    var tabletka = false
    var schowane: [IkonaZasobnika] = []
    /// Kreska wstawienia przed tą pozycją (przeciąganie).
    var kreskaPrzed: String?
    var godzina = "14:25"
    var data = "09.12.2026"

    var naPasku: [IkonaZasobnika] { [.nieUsypiaj, .siec, .glosnosc, .bateria].filter { !schowane.contains($0) } }
}

struct MakietaPaska: View {
    let stan: StanPaska
    var szerokosc: CGFloat = PokazEkran.szerokosc

    static let bok = PokazEkran.pasek
    static let prawe: [(id: String, szer: CGFloat)] = [("pobrane", 44), ("kosz", 44)]
    static let szerokosciZasobnika: [IkonaZasobnika: CGFloat] = [.nieUsypiaj: 38, .siec: 36, .glosnosc: 38, .bateria: 64]
    static let zegar: CGFloat = 86
    static let zasilanie: CGFloat = 40
    static let pulpit: CGFloat = 10

    /// Ta sama reguła co TaskbarView.itemWidth: kwadrat, przy tłoku węższe, nie mniej niż 30 pt.
    static func szerokoscIkony(_ stan: StanPaska, szerokosc: CGFloat = PokazEkran.szerokosc) -> CGFloat {
        let dodatki = CGFloat(2) * 46 + 40 + (stan.naPasku.contains(.nieUsypiaj) ? 40 : 0)
            + (stan.schowane.isEmpty ? 0 : 32) + 24
        let budzet = max(220, szerokosc - 2 * (280 + dodatki))
        let n = stan.pozycje.count
        guard n > 0 else { return bok }
        return min(bok, max(30, (budzet - bok) / CGFloat(n)))
    }

    // MARK: położenia (punkty ekranu, y w dół) — cele kursora w scenach

    static var srodekY: CGFloat { PokazEkran.wysokosc - bok / 2 }

    static func szerokoscPaska(_ stan: StanPaska) -> CGFloat {
        let w = szerokoscIkony(stan)
        return bok + stan.pozycje.reduce(0) { $0 + w * $1.udzial } + 2 * CGFloat(stan.pozycje.count)
    }

    static func srodekStartu(_ stan: StanPaska) -> CGPoint {
        CGPoint(x: PokazEkran.szerokosc / 2 - szerokoscPaska(stan) / 2 + bok / 2, y: srodekY)
    }

    static func srodek(_ id: String, _ stan: StanPaska) -> CGPoint {
        let w = szerokoscIkony(stan)
        var x = PokazEkran.szerokosc / 2 - szerokoscPaska(stan) / 2 + bok + 2
        for p in stan.pozycje {
            let s = w * p.udzial
            if p.id == id { return CGPoint(x: x + s / 2, y: srodekY) }
            x += s + 2
        }
        return CGPoint(x: x, y: srodekY)
    }

    /// Lewa krawędź pozycji (kreska wstawienia, ramka ikony).
    static func ramkaIkony(_ id: String, _ stan: StanPaska) -> CGRect {
        let c = srodek(id, stan)
        let a: CGFloat = 28
        return CGRect(x: c.x - a / 2, y: c.y - (a + 6) / 2, width: a, height: a)
    }

    /// Prawa strona paska, od prawej krawędzi ekranu.
    static func srodekPrawej(_ id: String, _ stan: StanPaska) -> CGPoint {
        var elementy: [(String, CGFloat)] = prawe.map { ($0.id, $0.szer) }
        if !stan.schowane.isEmpty { elementy.append(("strzalka", 32)) }
        for i in stan.naPasku {
            let id: String
            switch i {
            case .nieUsypiaj: id = "tabletka"
            case .siec: id = "siec"
            case .glosnosc: id = "glosnosc"
            case .bateria: id = "bateria"
            }
            elementy.append((id, szerokosciZasobnika[i]!))
        }
        elementy += [("zegar", zegar), ("zasilanie", zasilanie), ("pulpit", pulpit)]
        var x = PokazEkran.szerokosc
        for (eid, w) in elementy.reversed() {
            if eid == id { return CGPoint(x: x - w / 2, y: srodekY) }
            // Zasobnik to jedna grupa bez odstępów; reszta ma odstęp 4.
            let wGrupie = ["strzalka", "tabletka", "siec", "glosnosc"].contains(eid)
            x -= w + (wGrupie ? 0 : 4)
        }
        return CGPoint(x: x, y: srodekY)
    }

    static func szerokoscMenuApki(_ nazwa: String) -> CGFloat {
        10 + 20 + 7 + szerokoscTekstu(nazwa, 13, .semibold) + 7 + 8 + 10
    }

    static func srodekMenuApki(_ stan: StanPaska) -> CGPoint {
        CGPoint(x: 8 + szerokoscMenuApki(stan.aktywna?.nazwa ?? "Finder") / 2, y: srodekY)
    }

    // MARK: widok

    var body: some View {
        ZStack {
            HStack(spacing: 4) {
                menuApki
                Spacer()
                przycisk("pobrane", 44) { Image(systemName: "arrow.down.circle").font(.system(size: 18, weight: .medium)) }
                przycisk("kosz", 44) { Image(systemName: "trash").font(.system(size: 18, weight: .medium)) }
                HStack(spacing: 0) {
                    if !stan.schowane.isEmpty {
                        przycisk("strzalka", 32) { Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold)) }
                    }
                    ForEach(stan.naPasku) { ikonaZasobnika($0) }
                }
                przycisk("zegar", Self.zegar) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(stan.godzina)
                        Text(stan.data)
                    }
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                }
                przycisk("zasilanie", Self.zasilanie) { Image(systemName: "power").font(.system(size: 16, weight: .medium)) }
                Rectangle().fill(Color.clear).frame(width: Self.pulpit)
                    .overlay(alignment: .leading) { Rectangle().fill(Color.primary.opacity(0.18)).frame(width: 1, height: 24) }
            }
            .padding(.leading, 8)
            pasekIkon
        }
        .frame(width: szerokosc, height: Self.bok)
        .background(Szklo.pasek)
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5) }
    }

    @ViewBuilder func ikonaZasobnika(_ i: IkonaZasobnika) -> some View {
        switch i {
        case .nieUsypiaj:
            przycisk("tabletka", 38) {
                Image(systemName: stan.tabletka ? "pill.fill" : "pill")
                    .foregroundStyle(stan.tabletka ? Color.accentColor : Color.primary)
            }
        case .siec: przycisk("siec", 36) { Image(systemName: "wifi") }
        case .glosnosc: przycisk("glosnosc", 38) { Image(systemName: "speaker.wave.2.fill") }
        case .bateria:
            przycisk("bateria", 64) {
                HStack(spacing: 3) {
                    Image(systemName: "battery.75percent")
                    Text("80%").font(.system(size: 11))
                }
            }
        }
    }

    private func przycisk<V: View>(_ id: String, _ szer: CGFloat, @ViewBuilder _ tresc: () -> V) -> some View {
        tresc()
            .font(.system(size: 13))
            .foregroundStyle(.primary)
            .frame(width: szer, height: Self.bok)
            .podswietlenie(stan.najechane == id)
    }

    private var menuApki: some View {
        let a = stan.aktywna ?? Apki.finder
        return HStack(spacing: 7) {
            AppIcon(image: a.ikona, size: 20)
            Text(a.nazwa).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: Self.bok)
        .podswietlenie(stan.najechane == "menuApki")
    }

    private var pasekIkon: some View {
        let w = Self.szerokoscIkony(stan)
        return HStack(spacing: 2) {
            Image(systemName: Settings.symbols[0])
                .font(.system(size: 18, weight: .medium))
                .frame(width: Self.bok, height: Self.bok)
                .podswietlenie(stan.najechane == "start")
            ForEach(stan.pozycje) { p in
                przyciskAplikacji(p, w)
                    .frame(width: w * p.udzial, height: Self.bok)
                    .clipped()
                    .overlay(alignment: .leading) { DropLine(active: stan.kreskaPrzed == p.id) }
            }
        }
    }

    private func przyciskAplikacji(_ p: PozycjaPaska, _ w: CGFloat) -> some View {
        let aktywna = p.dziala && stan.aktywna == p.apka
        return VStack(spacing: 3) {
            AppIcon(image: p.apka.ikona, size: max(16, min(28, min(w - 14, Self.bok - 14))))
                .overlay(alignment: .topTrailing) {
                    if let t = p.plakietka {
                        Text(t)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 14, minHeight: 14)
                            .background(Capsule().fill(Color.red))
                            .offset(x: 6, y: -4)
                    }
                }
                .opacity(p.ikonaWidoczna ? 1 : 0)
            HStack(spacing: 2) {
                Capsule().fill(aktywna ? Color.accentColor : Color.secondary).frame(width: aktywna ? 16 : 6, height: 3)
                if p.okien > 1 {
                    Capsule().fill(aktywna ? Color.accentColor.opacity(0.55) : Color.secondary).frame(width: 6, height: 3)
                }
            }
            .opacity(p.dziala && p.ikonaWidoczna ? 1 : 0)
        }
        .frame(width: w, height: Self.bok)
        .podswietlenie(stan.najechane == p.id, aktywne: aktywna)
    }
}

// MARK: Menu Start

enum WynikStartu: Identifiable {
    case apka(Apka)
    case rachunek(String, String)
    case panel(String, String)
    case plik(String, String, NSImage)
    case wZawartosci(String)
    case web(String)

    var id: String {
        switch self {
        case .apka(let a): return "a" + a.id
        case .rachunek(let w, _): return "r" + w
        case .panel(let t, _): return "p" + t
        case .plik(let n, _, _): return "f" + n
        case .wZawartosci(let q): return "z" + q
        case .web(let q): return "w" + q
        }
    }
}

struct StanStartu {
    var zapytanie = ""
    var kursorTekstu = true
    var przewiniecie: CGFloat = 0
    /// „kafel-…", „wiersz-…", „litera-X", „konto", „ustawienia", „zasilanie".
    var najechane: String?
    var wyniki: [WynikStartu] = []
    var zaznaczony = 0
    /// 0…1 — otwieranie: wjazd o 28 pt i przenikanie (StartMenu.show, 0,18 s).
    var otwarcie: Double = 1
    /// Przeciągany kafelek — na swoim miejscu blednie.
    var przeciagany: String?
}

struct MakietaStartu: View {
    let stan: StanStartu

    static let szerokosc: CGFloat = 720
    /// Config.startSize dla ekranu 900 pt i paska 48 pt.
    static let wysokosc: CGFloat = 762
    static var ramka: CGRect {
        CGRect(x: PokazEkran.szerokosc / 2 - szerokosc / 2, y: PokazEkran.gora - 10 - wysokosc,
               width: szerokosc, height: wysokosc)
    }
    /// Lista: od lewej krawędzi listy, góra obszaru przeglądania.
    static var listaX: CGFloat { ramka.minX + 22 + 17 + 8 }
    static var listaY: CGFloat { ramka.minY + 22 + 38 + 14 }
    static let listaSzer: CGFloat = 720 - 44 - 17 - 8 - 4
    static let listaWys: CGFloat = 597

    static let przypiete: [Apka] = [Apki.safari, Apki.poczta, Apki.kalendarz, Apki.notatki, Apki.zdjecia, Apki.muzyka,
                                    Apki.mapy, Apki.wiadomosci, Apki.kalkulator, Apki.ustawienia, Apki.appStore, Apki.terminal]
    static let czeste: [Apka] = [Apki.safari, Apki.terminal, Apki.notatki, Apki.poczta]
    static let nowe: [Apka] = [Apki.varta, Apki.freeform]

    static var grupy: [(litera: String, apki: [Apka])] {
        var d: [String: [Apka]] = [:]
        for a in Apki.wszystkie { d[String(a.nazwa.prefix(1)).uppercased(), default: []].append(a) }
        return d.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { ($0, d[$0]!) }
    }

    // Elementy listy o stałych wysokościach — scena zna położenie każdego.
    enum Element {
        case naglowek(String, Int?)
        case kafle([Apka])
        case przerwa
        case wiersz(String, [Apka])
        case litera(String)

        var wysokosc: CGFloat {
            switch self {
            case .naglowek: return 27
            case .kafle: return 66
            case .przerwa: return 13
            case .wiersz: return 40
            case .litera: return 26
            }
        }
    }

    static var elementy: [Element] {
        var e: [Element] = [.naglowek("Przypięte", nil)]
        for i in stride(from: 0, to: przypiete.count, by: 6) { e.append(.kafle(Array(przypiete[i..<min(i + 6, przypiete.count)]))) }
        e.append(.przerwa)
        e.append(.naglowek("Najczęściej używane", nil))
        e += czeste.map { .wiersz("czeste-", [$0]) }
        e.append(.naglowek("Ostatnio dodane", nil))
        e += nowe.map { .wiersz("nowe-", [$0]) }
        e.append(.naglowek("Wszystkie aplikacje", Apki.wszystkie.count))
        for g in grupy {
            e.append(.litera(g.litera))
            for i in stride(from: 0, to: g.apki.count, by: 2) { e.append(.wiersz("az-", Array(g.apki[i..<min(i + 2, g.apki.count)]))) }
        }
        return e
    }

    /// Górna krawędź elementu listy na ekranie, przy przewinięciu 0.
    static func y(elementu i: Int) -> CGFloat {
        listaY + elementy.prefix(i).reduce(0) { $0 + $1.wysokosc + 2 }
    }

    static func przewiniecieDoLitery(_ l: String) -> CGFloat {
        guard let i = elementy.firstIndex(where: { if case .litera(let x) = $0 { return x == l } else { return false } })
        else { return 0 }
        // scrollTo(anchor: .top) nie przewinie dalej niż do końca listy.
        let doKonca = y(elementu: elementy.count) - listaY - listaWys
        return min(y(elementu: i) - listaY, max(0, doKonca))
    }

    /// Środek kafelka przypiętej aplikacji.
    static func srodekKafla(_ a: Apka, przewiniecie: CGFloat = 0) -> CGPoint {
        let k = przypiete.firstIndex(of: a)!
        let szer = (listaSzer - 20) / 6
        return CGPoint(x: listaX + CGFloat(k % 6) * (szer + 4) + szer / 2,
                       y: y(elementu: 1 + k / 6) + 33 - przewiniecie)
    }

    static func srodekLitery(_ l: String) -> CGPoint {
        let i = grupy.firstIndex { $0.litera == l } ?? 0
        return CGPoint(x: ramka.minX + 22 + 8.5, y: listaY + 2 + CGFloat(i) * 17 + 8)
    }

    /// Środek wiersza wyniku wyszukiwania (bez nagłówków plików).
    static func srodekWyniku(_ i: Int, _ wyniki: [WynikStartu]) -> CGPoint {
        var y = listaY + 17 + 8
        for (j, w) in wyniki.enumerated() {
            if case .plik = w, j == wyniki.firstIndex(where: { if case .plik = $0 { return true } else { return false } }) {
                y += 23 + 2
            }
            if j == i { return CGPoint(x: ramka.minX + 22 + 200, y: y + 20) }
            y += 42
        }
        return CGPoint(x: ramka.minX + 22 + 200, y: y)
    }

    static var srodekUstawien: CGPoint { CGPoint(x: ramka.maxX - 22 - 44 - 22, y: ramka.maxY - 22 - 20) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            poleSzukania
            Group {
                if stan.zapytanie.isEmpty { przegladanie } else { wynikiSzukania }
            }
            .frame(height: Self.listaWys, alignment: .top)
            .clipped()
            Divider()
            stopka
        }
        .padding(22)
        .frame(width: Self.szerokosc, height: Self.wysokosc)
        .background(Szklo.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
        .opacity(stan.otwarcie)
        .offset(y: 28 * (1 - stan.otwarcie))
    }

    private var poleSzukania: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            ZStack(alignment: .leading) {
                if stan.zapytanie.isEmpty {
                    Text("Szukaj aplikacji, plików i folderów").foregroundStyle(Color.secondary.opacity(0.7))
                }
                HStack(spacing: 1) {
                    Text(stan.zapytanie)
                    Rectangle().fill(Color.primary).frame(width: 1.5, height: 17).opacity(stan.kursorTekstu ? 1 : 0)
                }
            }
            .font(.system(size: 14))
            Spacer()
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 19).fill(Color.primary.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Color.accentColor.opacity(0.8), lineWidth: 1.5))
    }

    private var przegladanie: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 1) {
                ForEach(Self.grupy, id: \.litera) { g in
                    Text(g.litera)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 17, height: 16)
                        .podswietlenie(stan.najechane == "litera-" + g.litera)
                }
            }
            .padding(.top, 2)
            .frame(width: 17)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(Self.elementy.enumerated()), id: \.offset) { _, e in
                    element(e).frame(height: e.wysokosc)
                }
            }
            .frame(width: Self.listaSzer, alignment: .topLeading)
            .offset(y: -stan.przewiniecie)
            .frame(height: Self.listaWys, alignment: .top)
            .clipped()
        }
    }

    @ViewBuilder private func element(_ e: Element) -> some View {
        switch e {
        case .naglowek(let t, let n):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(t).font(.system(size: 14, weight: .semibold))
                if let n { Text("\(n)").font(.system(size: 12)).foregroundStyle(.secondary) }
                Spacer()
            }
        case .kafle(let apki):
            HStack(spacing: 4) {
                ForEach(apki) { a in kafel(a) }
                ForEach(0..<(6 - apki.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        case .przerwa:
            Divider()
        case .wiersz(let przedrostek, let apki):
            HStack(spacing: 4) {
                ForEach(apki) { a in
                    WierszApki(apka: a, najechany: stan.najechane == "wiersz-" + przedrostek + a.nazwa)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if przedrostek == "az-" && apki.count < 2 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        case .litera(let l):
            HStack(spacing: 8) {
                Text(l).font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 0.5)
            }
            .padding(.top, 10).padding(.bottom, 3).padding(.horizontal, 6)
        }
    }

    private func kafel(_ a: Apka) -> some View {
        VStack(spacing: 6) {
            AppIcon(image: a.ikona, size: 34)
            Text(a.nazwa).font(.system(size: 10.5)).lineLimit(1).truncationMode(.tail)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .podswietlenie(stan.najechane == "kafel-" + a.nazwa)
        .opacity(stan.przeciagany == a.nazwa ? 0.45 : 1)
    }

    private var wynikiSzukania: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(stan.wyniki.contains { if case .web = $0 { return false } else { return true } }
                 ? "Najlepsze dopasowania" : "Brak dopasowań")
                .font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(stan.wyniki.enumerated()), id: \.element.id) { i, w in
                    if case .plik = w, i == stan.wyniki.firstIndex(where: { if case .plik = $0 { return true } else { return false } }) {
                        Text("Pliki i foldery — najpierw ostatnio otwierane")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 8).padding(.leading, 8)
                            .frame(height: 23, alignment: .bottomLeading)
                    }
                    wiersz(w, zaznaczony: i == stan.zaznaczony)
                }
            }
        }
    }

    @ViewBuilder private func wiersz(_ w: WynikStartu, zaznaczony: Bool) -> some View {
        switch w {
        case .apka(let a):
            WierszApki(apka: a, zaznaczony: zaznaczony)
        case .rachunek(let wyr, let wynik):
            SymbolRow(symbol: "equal.square", title: wynik, subtitle: "\(wyr) · ↩ kopiuje wynik", highlighted: zaznaczony) {}
        case .panel(let tytul, let symbol):
            SymbolRow(symbol: symbol, title: tytul, subtitle: "Ustawienia systemowe", highlighted: zaznaczony) {}
        case .plik(let nazwa, let opis, let ikona):
            RowShell(highlighted: zaznaczony, action: {}) {
                Image(nsImage: ikona).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(nazwa).font(.system(size: 13)).lineLimit(1)
                    Text(opis).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        case .wZawartosci(let q):
            SymbolRow(symbol: "doc.text.magnifyingglass", title: "Szukaj w zawartości plików: „\(q)”",
                      subtitle: "Wyszukiwanie zaawansowane — w treści, jak grep", highlighted: zaznaczony) {}
        case .web(let q):
            SymbolRow(symbol: "globe", title: "Szukaj w internecie: „\(q)”", highlighted: zaznaczony) {}
        }
    }

    private var stopka: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                Text("Alex Morgan").font(.system(size: 13))
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
            .podswietlenie(stan.najechane == "konto")
            Spacer()
            Image(systemName: "gearshape").font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 40).podswietlenie(stan.najechane == "ustawienia")
            Image(systemName: "power").font(.system(size: 16, weight: .medium))
                .frame(width: 44, height: 40).podswietlenie(stan.najechane == "zasilanie")
        }
    }
}

/// Wiersz aplikacji (AppRow): ikona 28, nazwa i — gdy inna — nazwa pliku pod spodem.
struct WierszApki: View {
    let apka: Apka
    var najechany = false
    var zaznaczony = false

    var body: some View {
        RowShell(highlighted: zaznaczony, action: {}) {
            AppIcon(image: apka.ikona, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(apka.nazwa).font(.system(size: 13)).lineLimit(1)
                if apka.plik != apka.nazwa {
                    Text(apka.plik).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .podswietlenie(najechany)
    }
}

// MARK: Menu macOS

enum PozycjaMenu {
    case naglowek(String)
    case pozycja(String, symbol: String?, zaznaczona: Bool = false, skrot: String? = nil, podmenu: Bool = false)
    case separator
    case widok(AnyView, CGFloat)

    var wysokosc: CGFloat {
        switch self {
        case .naglowek, .pozycja: return 24
        case .separator: return 11
        case .widok(_, let h): return h
        }
    }
}

/// Menu w wyglądzie macOS (ciemne): to, co Varta pokazuje jako NSMenu nad paskiem.
struct MakietaMenu: View {
    let pozycje: [PozycjaMenu]
    var szerokosc: CGFloat = 250
    var podswietlona: Int?
    /// 0…1 — menu pojawia się przez przenikanie.
    var widocznosc: Double = 1

    static func wysokosc(_ p: [PozycjaMenu]) -> CGFloat { p.reduce(10) { $0 + $1.wysokosc } }
    var maZnaczniki: Bool {
        pozycje.contains { if case .pozycja(_, _, let z, _, _) = $0 { return z } else { return false } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(pozycje.enumerated()), id: \.offset) { i, p in
                wiersz(p, podswietlony: i == podswietlona).frame(height: p.wysokosc)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 5)
        .frame(width: szerokosc)
        .background(Szklo.menu)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
        .opacity(widocznosc)
    }

    @ViewBuilder private func wiersz(_ p: PozycjaMenu, podswietlony: Bool) -> some View {
        switch p {
        case .naglowek(let t):
            Text(t).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                .padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading)
        case .separator:
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1).padding(.horizontal, 10)
        case .widok(let v, _):
            v
        case .pozycja(let t, let symbol, let zaznaczona, let skrot, let podmenu):
            HStack(spacing: 6) {
                if maZnaczniki {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 12).opacity(zaznaczona ? 1 : 0)
                }
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 13)).frame(width: 18)
                }
                Text(t).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 8)
                if let skrot { Text(skrot).font(.system(size: 13)).foregroundStyle(podswietlony ? Color.white.opacity(0.8) : .secondary) }
                if podmenu { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }
            }
            .foregroundStyle(podswietlony ? Color.white : Color.primary)
            .padding(.horizontal, 9)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(podswietlony ? Color.accentColor : Color.clear))
        }
    }
}

/// Dymek-kapsuła (podpis nad gronem, podpis ⌘Tab, „Odepnij z paska").
struct Kapsula<V: View>: View {
    var wysokosc: CGFloat = 26
    @ViewBuilder let tresc: () -> V

    var body: some View {
        tresc()
            .padding(.horizontal, 12)
            .frame(height: wysokosc)
            .background(Capsule().fill(Szklo.panel))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
    }
}
