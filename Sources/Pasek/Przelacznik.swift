import AppKit
import SwiftUI
import Carbon.HIToolbox

// MARK: - Przełącznik okien ⌘Tab / ⌥Tab (jak Alt+Tab w Windows)
//
// Systemowe ⌘Tab przełącza aplikacje, nie okna. Przełącznik Varty pokazuje wszystkie
// okna — także z innych biurek i zminimalizowane — jako okrągłe miniatury w karuzeli:
// pięć kół, wybrane na środku, największe. Trzymasz ⌘ (albo ⌥) i naciskasz Tab — koła
// przesuwają się w lewo, a „ciecz" pod nimi łączy je w ruchu mostkami (Karuzela.swift);
// ⇧Tab i ← w prawo. Puszczenie klawisza przełącza do okna na środku, Esc anuluje, klik
// w koło przełącza od razu. Szybkie ⌘Tab bez czekania wraca do poprzedniego okna i nic
// nie pokazuje. W trakcie, jak w systemowym przełączniku: Q zamyka zaznaczoną aplikację,
// H ją ukrywa, W zamyka zaznaczone okno.
//
// Klawisze łapią globalne skróty Carbon (SkrotyGlobalne) — panel nie przejmuje fokusu,
// więc aplikacja, z której przełączasz, nie traci go po drodze. Puszczenie klawisza widać
// w stanie klawiszy modyfikujących, sprawdzanym 60 razy na sekundę, póki przełącznik trwa.
//
// ⌘Tab systemu łapie serwer okien przed wszystkimi aplikacjami, więc w trybie ⌘Tab
// systemowe ⌘Tab i ⌘⇧Tab są wyłączone na czas działania Varty (jak robi to AltTab)
// i wracają przy jej zamknięciu. Aplikacje bez okien też mają koła (z ikoną) — systemowego
// przełącznika nie ma, a do Findera czy Safari bez okien trzeba się jakoś dostać.

final class ModelPrzelacznika: ObservableObject {
    struct Pozycja: Identifiable {
        /// `nil` — karta aplikacji bez żadnego okna.
        let okno: WindowInfo?
        let pid: pid_t
        let aplikacja: String
        let ikona: NSImage
        var id: String { okno.map { "okno-\($0.id)" } ?? "app-\(pid)" }
    }

    @Published var pozycje: [Pozycja] = []
    @Published var wybrany = 0
    @Published var miniatury: [CGWindowID: NSImage] = [:]
    /// Panel na ekranie — tylko wtedy karuzela liczy klatki.
    @Published var aktywny = false
    /// Ruch kół: przestawia go przełącznik, widok czyta co klatkę.
    let ruch = RuchKaruzeli()
}

final class PrzelacznikOkien {
    static let shared = PrzelacznikOkien()
    let model = ModelPrzelacznika()

    private var panel: NSPanel?
    private var skroty: [UInt32] = []
    /// Esc, ←/→, Return, Q, H, W (z ⌘ albo ⌥) — tylko na czas przełączania.
    private var tymczasowe: [UInt32] = []
    /// ⌘ albo ⌥ — według ustawienia; i flaga, po której widać jego puszczenie.
    private var modyfikator = UInt32(cmdKey)
    private var flaga: CGEventFlags = .maskCommand
    /// Numery systemowych skrótów ⌘Tab i ⌘⇧Tab w serwerze okien.
    private static let systemoweCmdTab: [Int32] = [1, 2]
    private var wylaczoneSystemowe: [Int32] = []
    private var straznik: Timer?
    private var pokazanie: DispatchWorkItem?
    /// Zrzuty zamówione dla bieżącego przełączania — raz, przy pierwszym pokazaniu panelu.
    private var miniaturyZamowione = false
    /// Aplikacje od ostatnio aktywnej — kolejność okien spoza bieżącego biurka.
    private var aplikacje: [pid_t] = []
    private(set) var trwa = false
    /// Miejsce wybranego koła w karuzeli. Rośnie z każdym Tab bez zawijania — dzięki temu
    /// za ostatnim oknem koła jadą dalej w lewo, a nie cofają się na początek listy.
    private var wirtualny = 0

    private init() {
        if let f = NSWorkspace.shared.frontmostApplication { aplikacje = [f.processIdentifier] }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            guard let self, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            // Okna aplikacji, z której się przełącza, jeszcze są na ekranie — zrzut do pamięci
            // miniatur, zanim trafią do Docka albo na inne biurko.
            if Settings.shared.przelacznikOkien != .wylaczony, let poprzednia = self.aplikacje.first,
               poprzednia != a.processIdentifier {
                Miniatury.odswiezWTle(pid: poprzednia)
            }
            self.aplikacje.removeAll { $0 == a.processIdentifier }
            self.aplikacje.insert(a.processIdentifier, at: 0)
        }
    }

    /// Przy starcie i po zmianie ustawienia.
    func zarejestruj() {
        przywroc()
        // Po awarii Varty systemowe ⌘Tab mogło zostać wyłączone w serwerze okien — wraca
        // tu, jeśli w Ustawieniach systemowych jest włączone (tryb ⌘Tab zaraz je wyłączy).
        for nr in Self.systemoweCmdTab where SymbolicHotKey.wlaczonyWUstawieniach(nr) && !SymbolicHotKey.wlaczony(nr) {
            SymbolicHotKey.ustaw(nr, wlaczony: true)
        }
        let tryb = Settings.shared.przelacznikOkien
        guard tryb != .wylaczony else { return }
        if tryb == .command {
            for nr in Self.systemoweCmdTab where SymbolicHotKey.wlaczonyWUstawieniach(nr) {
                SymbolicHotKey.ustaw(nr, wlaczony: false)
                wylaczoneSystemowe.append(nr)
            }
            modyfikator = UInt32(cmdKey)
            flaga = .maskCommand
        } else {
            modyfikator = UInt32(optionKey)
            flaga = .maskAlternate
        }
        for (skrot, kierunek) in zip(tryb.skroty, [1, -1]) {
            if let n = SkrotyGlobalne.shared.zarejestruj(skrot, akcja: { [weak self] in self?.tab(kierunek) }) {
                skroty.append(n)
            }
        }
        // Skrót zajęty (inna aplikacja, np. inny przełącznik okien, trzyma ⌘Tab): oddajemy
        // wszystko i systemowe ⌘Tab wraca — inaczej nie działałby żaden przełącznik.
        guard skroty.count == tryb.skroty.count else {
            dziennikPaska.error("przełącznik okien (\(tryb.rawValue, privacy: .public)): skrót zajęty przez inną aplikację — zostaje systemowy")
            przywroc()
            return
        }
        dziennikPaska.notice("przełącznik okien (\(tryb.rawValue, privacy: .public)): skróty zarejestrowane")
    }

    /// Zdejmuje skróty i oddaje systemowi ⌘Tab — przy zmianie ustawienia i przy zamknięciu Varty.
    func przywroc() {
        if trwa { zakoncz() }
        skroty.forEach { SkrotyGlobalne.shared.wyrejestruj($0) }
        skroty = []
        for nr in wylaczoneSystemowe { SymbolicHotKey.ustaw(nr, wlaczony: true) }
        wylaczoneSystemowe = []
    }

    private var klawiszWcisniety: Bool {
        CGEventSource.flagsState(.combinedSessionState).contains(flaga)
    }

    private func tab(_ kierunek: Int) {
        if trwa { przesun(kierunek) } else { start(wstecz: kierunek < 0) }
    }

    private func start(wstecz: Bool) {
        let pozycje = zbierz()
        guard !pozycje.isEmpty else { return }
        trwa = true
        StartMenu.shared.hide()
        WindowPeek.shared.hide()
        model.pozycje = pozycje
        model.miniatury = [:]
        miniaturyZamowione = false
        let aktywna = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let zAktywnej = pozycje.first?.pid == aktywna
        model.ruch.bezRuchu = OgraniczonyRuch.wlaczony
        model.wybrany = NawigacjaPrzelacznika.start(liczba: pozycje.count, wstecz: wstecz,
                                                    pierwszaZAktywnej: zAktywnej)
        if zAktywnej && pozycje.count > 1 && !model.ruch.bezRuchu {
            // Karuzela otwiera się na bieżącym oknie (pierwszym na liście) i zaraz po pokazaniu
            // odjeżdża do wybranego — ruch widać już przy pierwszym ⌘Tab.
            wirtualny = wstecz ? -1 : 1
            model.ruch.resetuj(cel: 0, zakres: KaruzelaPrzelacznika.zakres(liczba: pozycje.count))
        } else {
            ustawKola()
        }
        zarejestrujTymczasowe()

        let p = DispatchWorkItem { [weak self] in self?.pokaz() }
        pokazanie = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: p)
        let z = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            if !self.klawiszWcisniety { self.zatwierdz() }
        }
        RunLoop.main.add(z, forMode: .common)
        straznik = z
        // Zrzuty dopiero w `pokaz()`: szybkie ⌘Tab panelu nie pokazuje, a zrzut
        // kilkudziesięciu okien przy każdym naciśnięciu to skoki procesora i karty graficznej.
    }

    /// Bez Q, H i W naciśniętych z trzymanym ⌘ trafiłyby do aplikacji, z której się
    /// przełącza — ⌘Q zamknąłby ją zamiast zaznaczonej, jak w systemowym przełączniku.
    private func zarejestrujTymczasowe() {
        let klawisze: [(Int, () -> Void)] = [
            (kVK_Escape, { [weak self] in self?.anuluj() }),
            (kVK_Return, { [weak self] in self?.zatwierdz() }),
            (kVK_RightArrow, { [weak self] in self?.przesun(1) }),
            (kVK_LeftArrow, { [weak self] in self?.przesun(-1) }),
            (kVK_ANSI_Q, { [weak self] in self?.zakonczAplikacje() }),
            (kVK_ANSI_H, { [weak self] in self?.ukryjAplikacje() }),
            (kVK_ANSI_W, { [weak self] in self?.zamknijOkno() }),
        ]
        for (kod, akcja) in klawisze {
            if let n = SkrotyGlobalne.shared.zarejestruj(Skrot(kod: UInt32(kod), modyfikatory: modyfikator),
                                                         akcja: akcja) {
                tymczasowe.append(n)
            }
        }
    }

    private var zaznaczona: ModelPrzelacznika.Pozycja? {
        model.pozycje.indices.contains(model.wybrany) ? model.pozycje[model.wybrany] : nil
    }

    /// Usuwa pozycje z listy i poprawia zaznaczenie; pusta lista kończy przełączanie.
    private func usun(_ czy: (ModelPrzelacznika.Pozycja) -> Bool) {
        let wybranyId = zaznaczona?.id
        let przed = model.wybrany
        model.pozycje.removeAll(where: czy)
        guard !model.pozycje.isEmpty else { zakoncz(); return }
        model.wybrany = model.pozycje.firstIndex { $0.id == wybranyId } ?? min(przed, model.pozycje.count - 1)
        ustawKola()
    }

    /// Koła od razu na miejscach wokół zaznaczonego, bez ruchu — na starcie i po zmianie listy.
    private func ustawKola() {
        wirtualny = model.wybrany
        model.ruch.resetuj(cel: wirtualny, zakres: KaruzelaPrzelacznika.zakres(liczba: model.pozycje.count))
    }

    private func zakonczAplikacje() {
        guard let p = zaznaczona else { return }
        NSRunningApplication(processIdentifier: p.pid)?.terminate()
        usun { $0.pid == p.pid }
    }

    private func ukryjAplikacje() {
        guard let p = zaznaczona else { return }
        NSRunningApplication(processIdentifier: p.pid)?.hide()
    }

    private func zamknijOkno() {
        guard let p = zaznaczona, let okno = p.okno, okno.element != nil else { return }
        AXMenuMirror.zamknij(okno)
        usun { $0.id == p.id }
    }

    private func przesun(_ d: Int) {
        guard model.pozycje.count > 1 else { return }
        model.wybrany = NawigacjaPrzelacznika.krok(model.wybrany, o: d, z: model.pozycje.count)
        wirtualny += d
        // Zanim panel się pokaże (szybkie ⌘Tab Tab), koła czekają na starcie — pokazanie
        // przesunie je od razu do celu.
        if model.aktywny {
            model.ruch.przesun(na: wirtualny, teraz: Date().timeIntervalSinceReferenceDate)
        }
    }

    /// Klik w koło.
    func wybierz(_ i: Int) {
        guard model.pozycje.indices.contains(i) else { return }
        model.wybrany = i
        zatwierdz()
    }

    private func zatwierdz() {
        guard trwa else { return }
        let cel = model.pozycje.indices.contains(model.wybrany) ? model.pozycje[model.wybrany] : nil
        zakoncz()
        guard let cel else { return }
        if let okno = cel.okno {
            AXMenuMirror.raise(okno, pid: cel.pid)
        } else if let app = NSRunningApplication(processIdentifier: cel.pid) {
            // Jak klik w ikonę na pasku: aktywuje, a aplikacja bez okien zwykle otwiera nowe.
            AppModel.shared.przywolaj(app)
        }
    }

    private func anuluj() { zakoncz() }

    private func zakoncz() {
        if model.aktywny { zapiszDoDziennika() }
        trwa = false
        straznik?.invalidate()
        straznik = nil
        pokazanie?.cancel()
        tymczasowe.forEach { SkrotyGlobalne.shared.wyrejestruj($0) }
        tymczasowe = []
        model.aktywny = false
        panel?.orderOut(nil)
    }

    /// Po każdym pokazanym przełączaniu: czy była animacja i których okien nie udało się
    /// zrzucić — bez tego nie da się powiedzieć, czemu któreś koło ma ikonę zamiast obrazu.
    private func zapiszDoDziennika() {
        let okna = model.pozycje.compactMap(\.okno)
        let bez = model.pozycje.compactMap { p -> String? in
            guard let o = p.okno, model.miniatury[o.id] == nil else { return nil }
            return "\(p.aplikacja) (\(o.minimized ? "w Docku" : o.naEkranie ? "na ekranie" : "poza ekranem"))"
        }
        let bezOkien = model.pozycje.filter { $0.okno == nil }.map(\.aplikacja)
        let zgoda = Miniatury.mozna ? "" : " (miniatury wyłączone albo brak zgody na Nagrywanie ekranu)"
        let miniatury = "\(okna.count - bez.count)/\(okna.count)"
        dziennikPaska.notice("przełącznik: \(self.model.pozycje.count) pozycji, miniatury \(miniatury, privacy: .public)\(zgoda, privacy: .public), klatki ruchu \(self.model.ruch.klatkiRuchu); bez miniatury: \(bez.joined(separator: ", "), privacy: .public); aplikacje bez okien: \(bezOkien.joined(separator: ", "), privacy: .public)")
    }

    // MARK: Okna i panel

    func zbierz() -> [ModelPrzelacznika.Pozycja] {
        let warstwy = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                       as? [[String: Any]] ?? [])
            .compactMap { $0[kCGWindowNumber as String] as? UInt32 }
        let uruchomione = AppModel.shared.running
        let pidy = Set(uruchomione.map(\.processIdentifier))

        // Lista z AppModel bywa sprzed 3 s — uzupełniona świeżym (tanim, bez AX) odczytem
        // serwera okien. Nowe okno nie ma jeszcze elementu Dostępności, ale przełączenie
        // na nie i tak idzie po numerze okna.
        let surowe = WindowList.raw()
        var wedlugId: [CGWindowID: WindowInfo] = [:]
        for lista in AppModel.shared.okna.values { for o in lista { wedlugId[o.id] = o } }
        // Nowe okno bez tytułu (brak zgody na Nagrywanie ekranu) musi być wielkości okna —
        // dymki i podpowiedzi też leżą na warstwie 0.
        let noweNaEkranie = surowe.filter {
            $0.onscreen && wedlugId[$0.id] == nil
                && (!$0.name.isEmpty || ($0.frame.width >= 300 && $0.frame.height >= 200))
        }
        for r in noweNaEkranie {
            wedlugId[r.id] = WindowInfo(id: r.id, title: r.name, minimized: false, frame: r.frame,
                                        element: nil, naEkranie: true)
        }
        let okna = NawigacjaPrzelacznika.uzupelnij(
            znane: AppModel.shared.okna.mapValues { $0.map(\.id) },
            istniejace: Set(surowe.map(\.id)),
            naEkranie: noweNaEkranie.map { ($0.id, $0.pid) },
            aplikacje: pidy)

        var wejscie: [NawigacjaPrzelacznika.Okno] = []
        var pidOkna: [CGWindowID: pid_t] = [:]
        for (pid, lista) in okna {
            for (i, id) in lista.enumerated() {
                wejscie.append(.init(id: id, pid: pid, indeksWAplikacji: i))
                pidOkna[id] = pid
            }
        }
        func pozycja(_ pid: pid_t, _ okno: WindowInfo?) -> ModelPrzelacznika.Pozycja? {
            guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
            return .init(okno: okno, pid: pid, aplikacja: app.localizedName ?? "", ikona: app.icon ?? NSImage())
        }
        let kartyOkien = NawigacjaPrzelacznika.uloz(wejscie, warstwy: warstwy, aplikacje: aplikacje)
            .compactMap { id -> ModelPrzelacznika.Pozycja? in
                guard let pid = pidOkna[id], let okno = wedlugId[id] else { return nil }
                return pozycja(pid, okno)
            }
        let bez = NawigacjaPrzelacznika.bezOkien(
            uruchomione.map(\.processIdentifier).filter { okna[$0] == nil },
            aktywna: NSWorkspace.shared.frontmostApplication?.processIdentifier, aplikacje: aplikacje)
        return bez.przed.compactMap { pozycja($0, nil) } + kartyOkien + bez.po.compactMap { pozycja($0, nil) }
    }

    /// Ekran pod kursorem — także wtedy, gdy pasek stoi tylko na głównym
    /// (`ekranPodKursorem` zwraca wtedy zawsze główny).
    private var ekranMyszy: NSRect {
        let m = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) }?.frame
            ?? NSScreen.main?.frame ?? barScreenFrame
    }

    private func pokaz() {
        guard trwa else { return }
        if !miniaturyZamowione {
            miniaturyZamowione = true
            // Najpierw okna z kół wokół zaznaczonego, potem coraz dalsze.
            let n = model.pozycje.count, w = model.wybrany
            let kolejnosc = model.pozycje.indices.sorted { a, b in
                min(abs(a - w), n - abs(a - w)) < min(abs(b - w), n - abs(b - w))
            }
            Miniatury.zrob(kolejnosc.compactMap { model.pozycje[$0].okno }) { [weak self] nowe in
                guard let self, self.trwa else { return }
                self.model.miniatury.merge(nowe) { _, n in n }
            }
        }
        let ekran = ekranMyszy
        let r = WidokPrzelacznika.rozmiar
        let ramka = NSRect(x: (ekran.midX - r.width / 2).rounded(), y: (ekran.midY - r.height / 2).rounded(),
                           width: r.width, height: r.height)
        model.aktywny = true
        if panel == nil {
            // Bez tła i cienia okna: widać tylko koła, ciecz i podpis — cień rzucają same.
            let p = makePanel(NSPanel.self, contentRect: ramka, level: .popUpMenu,
                              behavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle],
                              root: WidokPrzelacznika(model: model))
            p.hasShadow = false
            panel = p
        }
        panel?.setFrame(ramka, display: true)
        panel?.orderFrontRegardless()
        // Ruch od bieżącego okna do wybranego. Chwila postoju, żeby oko złapało, skąd koła ruszają.
        if model.ruch.cel != wirtualny {
            model.ruch.przesun(na: wirtualny, teraz: Date().timeIntervalSinceReferenceDate + 0.06)
        }
    }
}

/// Barwa cieczy pod kołem aplikacji (przełącznik ⌘Tab, podgląd okien nad paskiem) —
/// przeważająca w jej ikonie, liczona raz na aplikację.
enum BarwyCieczy {
    private static var pamiec: [pid_t: Color] = [:]

    static func dla(_ p: ModelPrzelacznika.Pozycja) -> Color { dla(pid: p.pid, ikona: p.ikona) }

    static func dla(pid: pid_t, ikona: NSImage) -> Color {
        if let b = pamiec[pid] { return b }
        var r = NSRect(x: 0, y: 0, width: 64, height: 64)
        let obraz = ikona.cgImage(forProposedRect: &r, context: nil, hints: nil)
        let c = BarwaCieczy.cieczy(obraz.flatMap(BarwaCieczy.przewazajaca))
        let b = Color(hue: c.h, saturation: c.s, brightness: c.b)
        if pamiec.count > 100 { pamiec = [:] }
        pamiec[pid] = b
        return b
    }
}

/// Karuzela kół i podpis wybranego okna pod nią — bez kafelka, który by je zbierał.
struct WidokPrzelacznika: View {
    @ObservedObject var model: ModelPrzelacznika

    private static let podpis: CGFloat = 30
    static var rozmiar: NSSize {
        NSSize(width: ScenaKaruzeli.szerokosc, height: ScenaKaruzeli.wysokosc + podpis + 16)
    }

    private func pozycja(_ i: Int) -> ModelPrzelacznika.Pozycja? {
        model.pozycje.indices.contains(i) ? model.pozycje[i] : nil
    }

    var body: some View {
        let liczba = model.pozycje.count
        let zakres = KaruzelaPrzelacznika.zakres(liczba: liczba)
        VStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: nil, paused: !model.aktywny)) { t in
                ScenaKol(kola: ScenaKaruzeli.kola(model.ruch.krok(teraz: t.date.timeIntervalSinceReferenceDate),
                                                  liczba: liczba, zakres: zakres),
                         barwa: { k in pozycja(k.indeks).map(BarwyCieczy.dla) ?? Color(white: 0.5) },
                         tresc: { tresc($0) },
                         nakladka: { plakietka($0) },
                         wybierz: { PrzelacznikOkien.shared.wybierz($0.indeks) })
            }
            podpisWybranego
            Spacer(minLength: 0)
        }
        .frame(width: Self.rozmiar.width, height: Self.rozmiar.height)
    }

    /// Miniatura okna przycięta do koła; bez niej (aplikacja bez okien, brak zgody na
    /// Nagrywanie ekranu) — duża ikona aplikacji.
    @ViewBuilder private func tresc(_ k: KoloKaruzeli) -> some View {
        if let p = pozycja(k.indeks) {
            if let okno = p.okno, let m = model.miniatury[okno.id] {
                Image(nsImage: m)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .opacity(okno.minimized ? 0.6 : 1)
            } else {
                ZStack {
                    Color.primary.opacity(0.08)
                    AppIcon(image: p.ikona, size: k.promien * 1.1)
                }
            }
        }
    }

    /// Ikona aplikacji na brzegu koła okna — po niej widać, czyje to okno.
    @ViewBuilder private func plakietka(_ k: KoloKaruzeli) -> some View {
        if let p = pozycja(k.indeks), p.okno != nil {
            AppIcon(image: p.ikona, size: k.promien * 0.44)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .offset(x: k.promien * 0.68, y: k.promien * 0.68)
        }
    }

    /// Aplikacja i tytuł okna na środku.
    private var podpisWybranego: some View {
        let p = pozycja(model.wybrany)
        return HStack(spacing: 7) {
            if let p {
                AppIcon(image: p.ikona, size: 18)
                Text(p.aplikacja).fontWeight(.semibold).layoutPriority(1)
                if let t = p.okno?.title, !t.isEmpty, t != p.aplikacja {
                    Text(t).foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 14)
        .frame(height: Self.podpis)
        .background(VisualEffect(material: .popover, cornerRadius: Self.podpis / 2))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .opacity(p == nil ? 0 : 1)
        // Szerokość podpisu do treści, ale nie szerzej niż trzy środkowe koła.
        .frame(width: Self.rozmiar.width - 220)
    }
}
