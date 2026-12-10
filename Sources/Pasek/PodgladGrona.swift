import SwiftUI

// MARK: - Podgląd okien nad paskiem: grono kół na cieczy (lampa lava)
//
// Rozkład i ruch kół liczy Grono.swift, panel otwiera WindowPeek (WidokPaska.swift), a dane
// (okna, miniatury, okno pod kursorem) trzyma PeekModel. Tu sam obraz: ciecz w barwie
// aplikacji, koła z miniaturami, podpis nad gronem i podpowiedź o zgodach pod nim.

enum PodgladGrona {
    /// O tyle ciecz wystaje spod koła.
    static let obrzeze: CGFloat = 7
    /// Rozmycie przed progiem: mostek powstaje, gdy brzegi kół zbliżą się na mniej niż
    /// ok. `2·obrzeze + 1,35·rozmycie` ≈ 25 pt — tyle, ile wynosi odstęp w gronie.
    static let rozmycie: CGFloat = 8
}

struct WindowPeekView: View {
    @StateObject private var model: PeekModel

    /// `zrodlo` — ikona na pasku względem środka panelu (poziomo): stamtąd wypływają koła.
    init(pid: pid_t, name: String, icon: NSImage, okna: [WindowInfo], zrodlo: CGFloat = 0) {
        _model = StateObject(wrappedValue: PeekModel(pid: pid, name: name, icon: icon, okna: okna,
                                                     zrodlo: Double(zrodlo)))
    }

    private var barwa: Color { BarwyCieczy.dla(pid: model.pid, ikona: model.icon) }

    var body: some View {
        GeometryReader { g in
            // Środek dolnej krawędzi grona — początek układu z Grono.swift (y w górę).
            let dno = CGPoint(x: g.size.width / 2,
                              y: g.size.height - (podpowiedz == nil ? 0 : WindowPeek.stopka) - WindowPeek.margines)
            let okna = Dictionary(model.windows.map { ($0.id, $0) }) { a, _ in a }
            let rozmowy = Dictionary(model.rozmowy.map { ($0.idKola, $0) }) { a, _ in a }
            TimelineView(.animation) { t in
                let kola = model.ruch.krok(teraz: t.date.timeIntervalSinceReferenceDate)
                ZStack(alignment: .topLeading) {
                    CieczGrona(krazki: kola.map { k in
                        // Obrzeże maleje razem z kołem, które znika albo dopiero wypływa.
                        Krazek(x: dno.x + k.x, y: dno.y - k.y,
                               r: k.r + PodgladGrona.obrzeze * min(1, k.r / 12))
                    }, barwa: barwa)
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
                    ForEach(kola, id: \.id) { k in
                        if k.id < 0, let rozmowa = rozmowy[k.id], k.r > 1 {
                            // Kółeczko rozmowy z nieprzeczytanymi (Wiadomości).
                            KoloRozmowy(rozmowa: rozmowa, r: k.r, najechanie: k.najechanie, model: model)
                                .opacity(k.miniatura)
                                .allowsHitTesting(k.miniatura > 0.5)
                                .position(x: dno.x + k.x, y: dno.y - k.y)
                        } else if k.id >= 0, let okno = okna[CGWindowID(k.id)], !model.rozsypane.contains(okno.id), k.r > 1 {
                            KoloOkna(okno: okno, r: k.r, najechanie: k.najechanie, barwa: barwa, model: model)
                                .opacity(k.miniatura)
                                .allowsHitTesting(k.miniatura > 0.5)
                                .position(x: dno.x + k.x, y: dno.y - k.y)
                        }
                    }
                }
            }
        }
        .overlay(alignment: .top) { podpis }
        .overlay(alignment: .bottom) { stopka }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Prawie przezroczyste tło: serwer okien przepuszcza mysz przez zupełnie przezroczyste
        // piksele, a przejście między kołami albo z paska na grono nie może zamykać podglądu.
        .background(Color.black.opacity(0.01))
        // Mysz wędruje z paska na podgląd — dopóki jest nad nim, podgląd nie znika.
        .onHover { inside in
            model.ruch.kursorNad = inside
            if inside { WindowPeek.shared.cancelHide() } else { WindowPeek.shared.scheduleHide() }
        }
    }

    /// Nad gronem: aplikacja i tytuł okna pod kursorem (albo liczba okien); nad rozmową —
    /// kto pisze, ile nieprzeczytanych i początek ostatniej wiadomości.
    private var podpis: some View {
        let najechane = model.najechane.flatMap { id in model.windows.first { $0.id == id } }
        let rozmowa = model.najechanaRozmowa.flatMap { id in model.rozmowy.first { $0.id == id } }
        let liczby = [model.windows.isEmpty ? nil : GronoOkien.opis(liczba: model.windows.count),
                      model.rozmowy.isEmpty ? nil : GronoOkien.opisRozmow(liczba: model.rozmowy.count)]
            .compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 7) {
            AppIcon(image: model.icon, size: 16)
            if let rozmowa {
                Text(rozmowa.nazwa).fontWeight(.semibold).layoutPriority(1)
                Text(rozmowa.opis).foregroundStyle(.secondary)
            } else {
                Text(model.name).fontWeight(.semibold).layoutPriority(1)
                Text(najechane?.title ?? liczby)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        // Tytuł okna skracany w środku, wiadomość — na końcu.
        .truncationMode(rozmowa == nil ? .middle : .tail)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(VisualEffect(material: .popover, cornerRadius: 13))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    @ViewBuilder private var stopka: some View {
        if let hint = podpowiedz {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text(hint.tekst)
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(VisualEffect(material: .popover, cornerRadius: 11))
            .contentShape(Rectangle())
            // Po nadaniu zgody macOS oddaje obrazy dopiero nowemu procesowi — wtedy klik
            // proponuje ponowne uruchomienie Varty, wcześniej prosi o zgodę.
            .onTapGesture {
                switch hint {
                case .wiadomosci:
                    WindowPeek.shared.hide()
                    openSettings(PodpowiedzPodgladu.panelDysku)
                case .restart: PeekModel.uruchomPonowniePoZgodzie()
                case .nagrywanie, .dostepnosc: model.askForCapture()
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
    }

    /// Ta sama reguła co `WindowPeek.zeStopka` — od niej zależy wysokość panelu.
    private var podpowiedz: PodpowiedzPodgladu? {
        _ = model.bazaWiadomosciNiedostepna   // przerysowanie, gdy się zmieni
        return PodpowiedzPodgladu.dla(pid: model.pid, canCapture: model.canCapture,
                                      poproszono: model.poproszono, trusted: model.trusted)
    }
}

/// Wiersz pod gronem: brakująca zgoda, która coś tu wyłącza, i co zrobi klik w niego.
/// Zgoda jest podpowiadana tam, gdzie jej brak widać — bez niej funkcja po prostu
/// milczała (rozmowy Wiadomości znikały bez słowa, przyczyna była tylko w dzienniku).
enum PodpowiedzPodgladu: Equatable {
    case wiadomosci, restart, nagrywanie, dostepnosc

    static let panelDysku = "com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"

    var tekst: String {
        switch self {
        case .wiadomosci: return "Kliknij, aby pokazać nieprzeczytane rozmowy (Pełny dostęp do dysku)"
        case .restart: return "Po zaznaczeniu Varty na liście kliknij tutaj, aby ją uruchomić ponownie"
        case .nagrywanie: return "Kliknij, aby włączyć miniatury (zgoda na Nagrywanie ekranu)"
        case .dostepnosc: return "Wybór konkretnego okna wymaga zgody na Dostępność"
        }
    }

    /// Najważniejsza brakująca zgoda dla podglądu tej aplikacji albo `nil`.
    static func dla(pid: pid_t, canCapture: Bool, poproszono: Bool, trusted: Bool) -> PodpowiedzPodgladu? {
        // Wiadomości mają nieprzeczytane (plakietka), a bazy nie da się przeczytać.
        if NieprzeczytaneWiadomosci.czyWiadomosci(pid: pid), Settings.shared.rozmowyWPodgladzie,
           NieprzeczytaneWiadomosci.shared.bazaNiedostepna { return .wiadomosci }
        guard Settings.shared.windowThumbs else { return nil }
        if poproszono && !canCapture { return .restart }
        if !canCapture { return .nagrywanie }
        if !trusted { return .dostepnosc }
        return nil
    }
}

/// Ciecz pod kołami grona: barwa aplikacji, a na każdej kropli blask u góry i cień u dołu.
struct CieczGrona: View {
    let krazki: [Krazek]
    let barwa: Color

    var body: some View {
        Canvas { c, size in
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(barwa))
            // Blask w górnej części kropli i cień w dolnej — oba gasną, zanim dojdą do jej
            // brzegu, więc w zlanej masie nie widać krawędzi poszczególnych kropli.
            let blask = Gradient(colors: [.white.opacity(0.32), .white.opacity(0)])
            let cien = Gradient(colors: [.black.opacity(0.16), .black.opacity(0)])
            for k in krazki where k.r > 0.5 {
                let kolo = Path(ellipseIn: CGRect(x: k.x - k.r, y: k.y - k.r, width: 2 * k.r, height: 2 * k.r))
                c.fill(kolo, with: .radialGradient(blask, center: CGPoint(x: k.x, y: k.y - 0.5 * k.r),
                                                   startRadius: 0, endRadius: 0.75 * k.r))
                c.fill(kolo, with: .radialGradient(cien, center: CGPoint(x: k.x, y: k.y + 0.65 * k.r),
                                                   startRadius: 0, endRadius: 0.7 * k.r))
            }
        }
        .mask(KsztaltKrazkow(krazki: krazki, rozmycie: PodgladGrona.rozmycie))
    }
}

/// Jedno koło grona: miniatura okna przycięta do koła, a pod kursorem obwódka i krzyżyk.
struct KoloOkna: View {
    let okno: WindowInfo
    let r: CGFloat
    /// 0…1: na ile koło jest pod kursorem.
    let najechanie: Double
    let barwa: Color
    @ObservedObject var model: PeekModel
    @State private var kotwica = Kotwica()

    var body: some View {
        Self.tresc(okno: okno, r: r, model: model)
            .frame(width: 2 * r, height: 2 * r)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 3).opacity(najechanie))
            .contentShape(Circle())
            .onTapGesture {
                AXMenuMirror.raise(okno, pid: model.pid)
                WindowPeek.shared.hide()
            }
            .background(UchwytKotwicy(kotwica: kotwica))
            .overlay { plakietka.offset(x: r * 0.72, y: r * 0.72).allowsHitTesting(false) }
            .overlay { if najechanie > 0.5 { krzyzyk.offset(x: r * 0.72, y: -r * 0.72) } }
            .onHover { wewnatrz in
                if wewnatrz { model.najechane = okno.id } else if model.najechane == okno.id { model.najechane = nil }
            }
            .help(okno.title)
    }

    /// Miniatura okna, a bez niej (jeszcze bez zrzutu albo bez zgody) ikona aplikacji.
    /// Górna część okna, bo po tytule i pasku narzędzi poznaje się okno.
    @ViewBuilder
    static func tresc(okno: WindowInfo, r: CGFloat, model: PeekModel) -> some View {
        if let shot = model.shots[okno.id] {
            Image(nsImage: shot)
                .resizable()
                .interpolation(.medium)
                .scaledToFill()
                .frame(width: 2 * r, height: 2 * r, alignment: .top)
                .opacity(okno.minimized ? 0.55 : 1)
        } else {
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                AppIcon(image: model.icon, size: r * 0.9).opacity(okno.minimized ? 0.45 : 1)
            }
        }
    }

    /// Zminimalizowane albo na pełnym ekranie — znaczek na brzegu koła.
    @ViewBuilder private var plakietka: some View {
        if okno.minimized || okno.pelnyEkran {
            Image(systemName: okno.minimized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.black.opacity(0.55)))
        }
    }

    /// Zamyka to jedno okno bez przełączania się do niego. Tylko gdy Dostępność dała
    /// uchwyt do okna — inaczej nie ma czym nacisnąć jego przycisku zamykania.
    @ViewBuilder private var krzyzyk: some View {
        if okno.element != nil {
            Button {
                rozsyp()
                AXMenuMirror.zamknij(okno)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.black.opacity(0.7)))
            }
            .buttonStyle(.plain)
            .help("Zamknij okno")
        }
    }

    /// Zamknięcie krzyżykiem: koło rozsypuje się w pył (razem ze swoim obrzeżem cieczy),
    /// tak jak ikona znikająca z paska; reszta grona zajmuje jego miejsce.
    private func rozsyp() {
        defer { model.rozsypano(okno.id) }
        guard Rozsypanie.wlaczone, let ramka = kotwica.naEkranie else { return }
        let wyglad = kotwica.widok?.effectiveAppearance ?? NSApp.effectiveAppearance
        let ciemny = wyglad.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let o = PodgladGrona.obrzeze
        let obraz = ZStack {
            Circle().fill(barwa)
            Self.tresc(okno: okno, r: r, model: model)
                .frame(width: 2 * r, height: 2 * r)
                .clipShape(Circle())
        }
        .frame(width: 2 * (r + o), height: 2 * (r + o))
        .environment(\.colorScheme, ciemny ? .dark : .light)
        let renderer = ImageRenderer(content: obraz)
        renderer.scale = kotwica.widok?.window?.backingScaleFactor ?? 2
        guard let nsImage = renderer.nsImage else { return }
        Rozsypanie.pokaz(obraz: nsImage, ramka: ramka.insetBy(dx: -o, dy: -o))
    }
}
