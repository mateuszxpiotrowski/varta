import AppKit
import SwiftUI

// MARK: - Ruch z prawdziwego kodu Varty: grono podglądu, karuzela ⌘Tab, pył
//
// Położenia kół liczą RuchGrona i RuchKaruzeli, ciecz rysują CieczGrona i ScenaKol,
// a drobiny pyłu — Pyl. Tu tylko podajemy im czas klatka po klatce i wymyślone okna.

/// Ruch Varty liczy się w krokach najwyżej 1/30 s (aplikacja rysuje 60 razy na sekundę).
/// Klatka GIF-a to 1/25 s, więc każdą dzielimy na mniejsze kroki — tempo jak w aplikacji.
private func podkroki(od: Double?, do t: Double, _ krok: (Double) -> Void) {
    guard let od, t > od else { krok(t); return }
    let n = Int(((t - od) * 60).rounded(.up))
    for i in 1...max(1, n) { krok(od + (t - od) * Double(i) / Double(n)) }
}

// MARK: Grono

struct OknoGrona {
    let id: Int
    let tytul: String
    let obraz: NSImage
    var zminimalizowane = false
}

struct RozmowaGrona {
    /// Ujemny — tak jak w Varcie koła rozmów mają ujemne identyfikatory.
    let id: Int
    let nazwa: String
    let inicjaly: String?
    let nieprzeczytane: Int
    let opis: String
}

@MainActor
final class GronoPokaz {
    let apka: Apka
    let okna: [OknoGrona]
    let rozmowy: [RozmowaGrona]
    let ruch = RuchGrona()
    private(set) var rozsypane: Set<Int> = []
    /// Panel podglądu w punktach ekranu.
    let ramka: CGRect
    private var ostatnie: [RuchGrona.Polozenie] = []
    private var czas: Double?
    private(set) var najechane: Int?

    init(apka: Apka, okna: [OknoGrona], rozmowy: [RozmowaGrona] = [], ikonaX: CGFloat, teraz: Double) {
        self.apka = apka
        self.okna = okna
        self.rozmowy = rozmowy
        // WindowPeek.ramka: szerokość grona z marginesem, nie węższy niż podpis, tuż nad paskiem.
        let o = GronoOkien.obrys(liczba: okna.count, rozmow: rozmowy.count)
        let szer = min(max(CGFloat(o.szerokosc) + 2 * WindowPeek.margines, 300), PokazEkran.szerokosc - 40)
        let lewo = min(max(ikonaX - szer / 2, 8), PokazEkran.szerokosc - szer - 8)
        let wys = WindowPeek.podpis + 2 * WindowPeek.margines + CGFloat(o.wysokosc)
        ramka = CGRect(x: lewo, y: PokazEkran.gora - 2 - wys, width: szer, height: wys)
        // Koła wypływają z ikony na pasku (PeekModel.init).
        przelicz(teraz, zrodlo: PunktGrona(x: Double(ikonaX - ramka.midX),
                                           y: -Double(WindowPeek.margines + WindowPeek.stopka) - 24))
    }

    private var dno: CGPoint { CGPoint(x: ramka.width / 2, y: ramka.height - WindowPeek.margines) }

    private func przelicz(_ teraz: Double, zrodlo: PunktGrona? = nil) {
        let ok = okna.filter { !rozsypane.contains($0.id) }
        let r = GronoOkien.promienie(okien: ok.count, rozmow: rozmowy.count)
        let s = GronoOkien.uklad(r)
        let id = ok.map(\.id) + rozmowy.map(\.id)
        ruch.ustaw(r.indices.map { (id: id[$0], x: s[$0].x, y: s[$0].y, r: r[$0]) }, teraz: teraz, zrodlo: zrodlo)
    }

    /// Środek koła na ekranie i promień (z ostatniej klatki).
    func kolo(_ id: Int) -> (srodek: CGPoint, r: CGFloat)? {
        guard let k = ostatnie.first(where: { $0.id == id }) else { return nil }
        return (CGPoint(x: ramka.minX + dno.x + k.x, y: ramka.minY + dno.y - k.y), k.r)
    }

    /// Krzyżyk zamykania przy kole pod kursorem.
    func krzyzyk(_ id: Int) -> CGPoint? {
        kolo(id).map { CGPoint(x: $0.srodek.x + $0.r * 0.72, y: $0.srodek.y - $0.r * 0.72) }
    }

    private func pod(_ p: CGPoint) -> Int? {
        ostatnie.first { k in
            hypot(ramka.minX + dno.x + k.x - p.x, ramka.minY + dno.y - k.y - p.y) < k.r + 2
        }?.id
    }

    /// Zamknięcie okna krzyżykiem: obraz koła razem z obrzeżem cieczy do rozsypania.
    func rozsyp(_ id: Int, teraz: Double) -> PylPokaz? {
        guard let (srodek, r) = kolo(id), let okno = okna.first(where: { $0.id == id }) else { return nil }
        let o = PodgladGrona.obrzeze
        let obrazKola = obraz(ZStack {
            Circle().fill(apka.barwa)
            Self.tresc(okno, r).frame(width: 2 * r, height: 2 * r).clipShape(Circle())
        }, CGSize(width: 2 * (r + o), height: 2 * (r + o)))
        rozsypane.insert(id)
        if najechane == id { najechane = nil }
        przelicz(teraz)
        return PylPokaz(obraz: obrazKola, ramka: CGRect(x: srodek.x - r - o, y: srodek.y - r - o,
                                                        width: 2 * (r + o), height: 2 * (r + o)), start: teraz)
    }

    func klatka(_ teraz: Double, kursor: CGPoint?) -> AnyView {
        ruch.kursorNad = kursor.map { ramka.contains($0) } ?? false
        najechane = kursor.flatMap { pod($0) }
        ruch.najechane = najechane
        var kola: [RuchGrona.Polozenie] = []
        podkroki(od: czas, do: teraz) { kola = ruch.krok(teraz: $0) }
        czas = teraz
        ostatnie = kola
        return widok(kola).frame(width: ramka.width, height: ramka.height)
            .position(x: ramka.midX, y: ramka.midY).doAny()
    }

    static func tresc(_ okno: OknoGrona, _ r: CGFloat) -> some View {
        Image(nsImage: okno.obraz)
            .resizable()
            .interpolation(.medium)
            .scaledToFill()
            .frame(width: 2 * r, height: 2 * r, alignment: .top)
            .opacity(okno.zminimalizowane ? 0.55 : 1)
    }

    private func widok(_ kola: [RuchGrona.Polozenie]) -> some View {
        let dno = self.dno
        let barwa = apka.barwa
        let rozmowy = self.rozmowy, okna = self.okna, rozsypane = self.rozsypane
        return ZStack(alignment: .topLeading) {
            CieczGrona(krazki: kola.map { k in
                Krazek(x: dno.x + k.x, y: dno.y - k.y, r: k.r + PodgladGrona.obrzeze * min(1, k.r / 12))
            }, barwa: barwa)
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            ForEach(kola, id: \.id) { k in
                if k.id < 0, let rozmowa = rozmowy.first(where: { $0.id == k.id }), k.r > 1 {
                    self.koloRozmowy(rozmowa, k)
                        .opacity(k.miniatura)
                        .position(x: dno.x + k.x, y: dno.y - k.y)
                } else if let okno = okna.first(where: { $0.id == k.id }), !rozsypane.contains(k.id), k.r > 1 {
                    self.koloOkna(okno, k)
                        .opacity(k.miniatura)
                        .position(x: dno.x + k.x, y: dno.y - k.y)
                }
            }
        }
        .frame(width: ramka.width, height: ramka.height)
        .overlay(alignment: .top) { podpis }
    }

    private func koloOkna(_ okno: OknoGrona, _ k: RuchGrona.Polozenie) -> some View {
        let r = k.r
        return Self.tresc(okno, r)
            .frame(width: 2 * r, height: 2 * r)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 3).opacity(k.najechanie))
            .overlay {
                if okno.zminimalizowane {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .offset(x: r * 0.72, y: r * 0.72)
                }
            }
            .overlay {
                if k.najechanie > 0.5 {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.black.opacity(0.7)))
                        .offset(x: r * 0.72, y: -r * 0.72)
                }
            }
    }

    private func koloRozmowy(_ rozmowa: RozmowaGrona, _ k: RuchGrona.Polozenie) -> some View {
        let r = k.r
        return ZStack {
            LinearGradient(colors: [Color(white: 0.66), Color(white: 0.48)], startPoint: .top, endPoint: .bottom)
            if let i = rozmowa.inicjaly {
                Text(i).font(.system(size: r * (i.count > 1 ? 0.66 : 0.8), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "person.2.fill").font(.system(size: r * 0.78)).foregroundStyle(.white)
            }
        }
        .frame(width: 2 * r, height: 2 * r)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).opacity(k.najechanie))
        .overlay {
            Text("\(rozmowa.nieprzeczytane)")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(minWidth: 17, minHeight: 17)
                .background(Capsule().fill(Color.red))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2))
                .position(x: r * 1.68, y: r * 0.32)
        }
    }

    private var podpis: some View {
        let okno = najechane.flatMap { id in okna.first { $0.id == id } }
        let rozmowa = najechane.flatMap { id in rozmowy.first { $0.id == id } }
        let zostalo = okna.filter { !rozsypane.contains($0.id) }.count
        let liczby = [zostalo == 0 ? nil : GronoOkien.opis(liczba: zostalo),
                      rozmowy.isEmpty ? nil : GronoOkien.opisRozmow(liczba: rozmowy.count)]
            .compactMap { $0 }.joined(separator: " · ")
        let apka = self.apka
        return Kapsula {
            HStack(spacing: 7) {
                AppIcon(image: apka.ikona, size: 16)
                if let rozmowa {
                    Text(rozmowa.nazwa).fontWeight(.semibold).layoutPriority(1)
                    Text("\(rozmowa.nieprzeczytane) · " + rozmowa.opis).foregroundStyle(.secondary)
                } else {
                    Text(apka.nazwa).fontWeight(.semibold).layoutPriority(1)
                    Text(okno?.tytul ?? liczby).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .truncationMode(rozmowa == nil ? .middle : .tail)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }
}

// MARK: Karuzela ⌘Tab

struct PozycjaKaruzeli {
    let apka: Apka
    /// Okno: tytuł i miniatura; bez okna — aplikacja z dużą ikoną.
    let tytul: String?
    let obraz: NSImage?
}

@MainActor
final class KaruzelaPokaz {
    let pozycje: [PozycjaKaruzeli]
    let ruch = RuchKaruzeli()
    private var czas: Double?

    init(_ pozycje: [PozycjaKaruzeli]) {
        self.pozycje = pozycje
        ruch.resetuj(cel: 0, zakres: KaruzelaPrzelacznika.zakres(liczba: pozycje.count))
    }

    var wybrany: Int { KaruzelaPrzelacznika.indeks(ruch.cel, liczba: pozycje.count) }

    func przesun(o krok: Int, teraz: Double) { ruch.przesun(na: ruch.cel + krok, teraz: teraz) }

    static var rozmiar: CGSize { WidokPrzelacznika.rozmiar }

    func klatka(_ teraz: Double) -> AnyView {
        var polozenia: [PolozenieKola] = []
        podkroki(od: czas, do: teraz) { polozenia = ruch.krok(teraz: $0) }
        czas = teraz
        let n = pozycje.count
        let kola = ScenaKaruzeli.kola(polozenia, liczba: n, zakres: KaruzelaPrzelacznika.zakres(liczba: n))
        return VStack(spacing: 0) {
            ScenaKol(kola: kola,
                     barwa: { [pozycje] k in pozycje[k.indeks].apka.barwa },
                     tresc: { [pozycje] k in Self.tresc(pozycje[k.indeks], k) },
                     nakladka: { [pozycje] k in Self.plakietka(pozycje[k.indeks], k) })
            podpis
            Spacer(minLength: 0)
        }
        .frame(width: Self.rozmiar.width, height: Self.rozmiar.height)
        .doAny()
    }

    @ViewBuilder static func tresc(_ p: PozycjaKaruzeli, _ k: KoloKaruzeli) -> some View {
        if let o = p.obraz {
            Image(nsImage: o).resizable().interpolation(.high).scaledToFill()
        } else {
            ZStack {
                Color.primary.opacity(0.08)
                AppIcon(image: p.apka.ikona, size: k.promien * 1.1)
            }
        }
    }

    @ViewBuilder static func plakietka(_ p: PozycjaKaruzeli, _ k: KoloKaruzeli) -> some View {
        if p.obraz != nil {
            AppIcon(image: p.apka.ikona, size: k.promien * 0.44)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .offset(x: k.promien * 0.68, y: k.promien * 0.68)
        }
    }

    private var podpis: some View {
        let p = pozycje[wybrany]
        return HStack(spacing: 7) {
            AppIcon(image: p.apka.ikona, size: 18)
            Text(p.apka.nazwa).fontWeight(.semibold).layoutPriority(1)
            if let t = p.tytul, t != p.apka.nazwa { Text(t).foregroundStyle(.secondary) }
        }
        .font(.system(size: 13))
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(Capsule().fill(Szklo.panel))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .frame(width: Self.rozmiar.width - 220)
    }
}

// MARK: Pył

/// Obraz rozsypujący się w pył: drobiny z Pyl (te same co w Varcie), rysowane jak WidokPylu.
final class PylPokaz {
    let obraz: NSImage
    /// Miejsce obrazu na ekranie (y w dół).
    let ramka: CGRect
    let start: Double
    private let drobiny: [Drobina]
    private let bok: CGFloat

    init(obraz: NSImage, ramka: CGRect, start: Double, ziarno: UInt64 = 7) {
        self.obraz = obraz
        self.ramka = ramka
        self.start = start
        bok = Pyl.bok(dla: ramka.size)
        let (szer, wys) = Pyl.siatka(dla: ramka.size, bok: bok)
        let rgba = Rozsypanie.piksele(obraz, szer, wys, rozmiar: CGSize(width: ramka.width / bok, height: ramka.height / bok)) ?? []
        var los = LosZZiarna(ziarno)
        drobiny = Pyl.drobiny(rgba: rgba, szerokosc: szer, wysokosc: wys, bok: bok, los: &los)
    }

    var koniec: Double { start + Pyl.czasTrwania(drobiny) }

    func widok(_ t: Double) -> AnyView {
        let e = t - start
        guard e < Pyl.czasTrwania(drobiny) + 0.05 else { return EmptyView().doAny() }
        let (ramka, bok, drobiny, obraz) = (self.ramka, self.bok, self.drobiny, self.obraz)
        return Canvas { ctx, _ in
            var cale = Path()
            var lecace: [(Drobina, KlatkaDrobiny)] = []
            for d in drobiny {
                guard let k = Pyl.klatka(d, t: max(0, e), bok: bok) else { continue }
                if k.oderwana {
                    lecace.append((d, k))
                } else {
                    cale.addRect(CGRect(x: ramka.minX + d.x - bok / 2, y: ramka.maxY - d.y - bok / 2, width: bok, height: bok))
                }
            }
            if !cale.isEmpty {
                ctx.drawLayer { c in
                    c.clip(to: cale)
                    c.draw(Image(nsImage: obraz), in: ramka)
                }
            }
            for (d, k) in lecace where k.alfa > 0.01 {
                ctx.fill(Path(CGRect(x: ramka.minX + k.x - k.bok / 2, y: ramka.maxY - k.y - k.bok / 2, width: k.bok, height: k.bok)),
                         with: .color(Color(red: d.r, green: d.g, blue: d.b).opacity(k.alfa)))
            }
        }
        .frame(width: PokazEkran.szerokosc, height: PokazEkran.wysokosc)
        .allowsHitTesting(false)
        .doAny()
    }
}
