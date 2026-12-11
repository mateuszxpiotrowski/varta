import AppKit
import SwiftUI
import IOKit.ps
import Carbon.HIToolbox
import ServiceManagement
import ApplicationServices
import Network
import QuartzCore
import CoreAudio
import Combine
import UniformTypeIdentifiers
import ScreenCaptureKit

// MARK: - Widok paska

/// Ikona aplikacji – jedna reguła skalowania dla paska, kafelków i wyników.
struct AppIcon: View {
    let image: NSImage
    let size: CGFloat

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// Podświetlenie po najechaniu — jedno dla paska, menu Start i podglądu okien.
/// Kwadratowe i na całą ramkę przycisku, jak w Windows 10: na pasku przyciski mają
/// pełną jego wysokość, więc podświetlenie sięga od krawędzi do krawędzi.
struct HoverBox<Content: View>: View {
    var active = false
    @ViewBuilder var content: () -> Content
    @State private var hover = false

    var body: some View {
        content()
            .background(Rectangle()
                .fill(Color.primary.opacity(hover ? 0.10 : (active ? 0.07 : 0))))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

struct BarIconButton: View {
    let systemName: String
    let help: String
    var width: CGFloat = 44
    var height: CGFloat = 40
    let action: () -> Void

    var body: some View {
        HoverBox {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: width, height: height)
        }
        .onTapGesture(perform: action)
        .help(help)
    }
}

struct TaskButton: View {
    let item: TaskItem
    @ObservedObject var model: AppModel
    var width: CGFloat
    var height: CGFloat
    @State private var celDropu = false
    /// Ostatnie dokumenty TEJ aplikacji — wczytanie listy innej nie przerysowuje tego przycisku.
    @ObservedObject private var ostatnie: ListaDokumentow
    /// Lista wczytuje się dopiero po chwili nad ikoną: przeciągnięcie kursora wzdłuż paska
    /// nie zleca zapytania Spotlight dla każdej mijanej aplikacji.
    @State private var wczytanieOstatnich: DispatchWorkItem?

    init(item: TaskItem, model: AppModel, width: CGFloat = 44, height: CGFloat = 42) {
        self.item = item
        _model = ObservedObject(wrappedValue: model)
        self.width = width
        self.height = height
        let pakiet = item.app?.bundleURL ?? item.url
        _ostatnie = ObservedObject(wrappedValue: pakiet.map { OstatnieDokumenty.shared.lista($0) } ?? .pusta)
    }

    /// Pakiet aplikacji — z niego lista ostatnich dokumentów (ten sam klucz przy
    /// odświeżaniu i czytaniu).
    private var pakiet: URL? { item.app?.bundleURL ?? item.url }

    private var isActive: Bool {
        guard let app = item.app else { return false }
        return app.processIdentifier == model.frontmostApp?.processIdentifier && !app.isHidden
    }

    private var name: String {
        item.app?.localizedName ?? item.url.map { model.displayName($0) } ?? "Aplikacja"
    }

    private var okien: Int { model.windowCount(item) }

    var body: some View {
        reorderable {
            HoverBox(active: isActive) {
                VStack(spacing: 3) {
                    AppIcon(image: model.icon(for: item),
                            size: max(16, min(28, min(width - 14, height - 14))))
                        .background(RamkaIkonyNaPasku(id: item.id))
                        .overlay(alignment: .topTrailing) { plakietka }
                    wskaznik
                }
                .frame(width: width, height: height)
            }
            // Kreska tylko przed przypiętą: upuszczona na nieprzypiętą staje na końcu przypiętych.
            .overlay(alignment: .leading) { DropLine(active: celDropu && (item.url.map(model.isPinned) ?? false)) }
            .onTapGesture {
                WindowPeek.shared.hide()
                model.click(item)
            }
            .onHover { inside in
                wczytanieOstatnich?.cancel()
                wczytanieOstatnich = nil
                if inside, let pakiet {
                    let w = DispatchWorkItem { OstatnieDokumenty.shared.odswiez(pakiet) }
                    wczytanieOstatnich = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
                }
                guard let pid = item.app?.processIdentifier else { return }
                if inside {
                    WindowPeek.shared.request(pid: pid, name: name, icon: model.icon(for: item),
                                              x: NSEvent.mouseLocation.x)
                } else {
                    WindowPeek.shared.scheduleHide()
                }
            }
            .help(okien > 1 ? "\(name) — okien: \(okien)" : name)
            .contextMenu {
                Text(name)
                Divider()
                // Jak listy szybkiego dostępu w Windows i „Ostatnie" w Docku.
                if let pakiet, !ostatnie.pliki.isEmpty {
                    Text("Ostatnie dokumenty")
                    ForEach(ostatnie.pliki, id: \.self) { plik in
                        Button {
                            OstatnieDokumenty.otworz(plik.url, w: pakiet)
                        } label: {
                            Label { Text(plik.url.lastPathComponent) } icon: { Image(nsImage: plik.ikona) }
                        }
                    }
                    Divider()
                }
                if let url = item.url {
                    Button(item.app == nil ? "Otwórz" : "Pokaż") { model.open(url) }
                    PinMenuItems(url: url, model: model)
                }
                if let app = item.app {
                    Divider()
                    Button(app.isHidden ? "Pokaż" : "Ukryj") {
                        if app.isHidden { app.unhide() } else { app.hide() }
                    }
                    Button("Zakończ") { app.terminate() }
                }
            }
        }
    }

    /// Ta sama plakietka, którą aplikacja wystawia w Docku (np. liczba nieprzeczytanych).
    @ViewBuilder
    private var plakietka: some View {
        if let tekst = model.plakietka(item) {
            Text(tekst)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(minWidth: 14, minHeight: 14)
                .background(Capsule().fill(Color.red))
                .offset(x: 6, y: -4)
                .accessibilityLabel("Plakietka: \(tekst)")
        }
    }

    /// Jedna kreska = aplikacja działa, dwie = ma kilka okien, dłuższa = jest aktywna.
    private var wskaznik: some View {
        HStack(spacing: 2) {
            Capsule()
                .fill(isActive ? Color.accentColor : Color.secondary)
                .frame(width: isActive ? 16 : 6, height: 3)
            if okien > 1 {
                Capsule()
                    .fill(isActive ? Color.accentColor.opacity(0.55) : Color.secondary)
                    .frame(width: 6, height: 3)
            }
        }
        .opacity(item.app == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.15), value: isActive)
    }

    /// Każdą ikonę z adresem da się przeciągnąć (Przeciaganie.swift): przypiętą — w inne
    /// miejsce albo poza pasek, żeby ją odpiąć; uruchomioną nieprzypiętą — między przypięte,
    /// co ją przypina. Upuścić na ikonę można przeciąganą aplikację (staje przed tą ikoną;
    /// za nieprzypiętą — na końcu przypiętych), aplikację z Findera (to samo) albo plik,
    /// który otworzy aplikacja z tej ikony.
    @ViewBuilder
    private func reorderable<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        let przypieta = item.url.map(model.isPinned) ?? false
        let cel = przypieta ? item.url : nil
        if let url = item.url {
            content()
                .onDrag { Przeciaganie.shared.rozpocznij(url, z: .pasek) }
                .onDrop(of: UTType.doPaska, isTargeted: $celDropu) { providers in
                    if let d = model.dragging {
                        // Ledwo ruszona i puszczona na siebie — nic (nieprzypięta by się przypięła).
                        if model.same(d, url) { model.dragging = nil; return true }
                        model.movePin(before: cel)
                        return true
                    }
                    return model.upuszczone(providers, naIkone: item, przed: cel)
                }
        } else {
            content()
                .onDrop(of: [.fileURL], isTargeted: nil) { model.upuszczone($0, naIkone: item, przed: nil) }
        }
    }
}

/// Żywe miniatury okien jednej aplikacji. Zrzut okna wymaga zgody na Nagrywanie ekranu —
/// bez niej podgląd działa dalej, tylko z ikoną aplikacji zamiast obrazka.
final class PeekModel: ObservableObject {
    @Published private(set) var windows: [WindowInfo] = []
    @Published private(set) var shots: [CGWindowID: NSImage] = [:]
    @Published private(set) var canCapture: Bool
    @Published private(set) var poproszono = false

    let pid: pid_t
    let name: String
    let icon: NSImage
    /// Ruch kół grona — widok czyta go co klatkę.
    let ruch = RuchGrona()
    /// Okno pod kursorem: jego tytuł w podpisie, przy jego kole krzyżyk.
    @Published var najechane: CGWindowID? {
        didSet { odswiezNajechane() }
    }
    /// Wiadomości: rozmowy z nieprzeczytanymi — mniejsze kółeczka w gronie (RozmowyPodglad.swift).
    @Published private(set) var rozmowy: [RozmowaNaPasku] = []
    /// Wiadomości mają nieprzeczytane, ale ich bazy nie da się przeczytać — pod gronem
    /// podpowiedź o Pełnym dostępie do dysku.
    @Published private(set) var bazaWiadomosciNiedostepna = false
    private var nasluchBazy: AnyCancellable?
    /// Rozmowa pod kursorem: w podpisie nazwa, liczba i początek ostatniej wiadomości.
    @Published var najechanaRozmowa: Int64? {
        didSet { odswiezNajechane() }
    }
    /// Okna zamknięte krzyżykiem, a jeszcze na liście — ich koło rozsypało się w pył.
    @Published private(set) var rozsypane: Set<CGWindowID> = []
    private var timer: Timer?
    private var nasluch: AnyCancellable?
    private var nasluchRozmow: AnyCancellable?

    /// Lista okien przychodzi z `AppModel.okna` — wspólnego źródła dla całego paska —
    /// i stamtąd też płyną kolejne zmiany. Własny jest tu tylko timer miniatur:
    /// obraz okna zmienia się, choć lista okien stoi w miejscu.
    /// `zrodlo` — ikona na pasku względem środka panelu: stamtąd wypływają koła.
    init(pid: pid_t, name: String, icon: NSImage, okna: [WindowInfo], zrodlo: Double = 0) {
        self.pid = pid
        self.name = name
        self.icon = icon
        self.windows = okna
        // Preflight nigdy nie pyta użytkownika — samo pytanie zostaje pod przyciskiem.
        self.canCapture = Settings.shared.windowThumbs && CGPreflightScreenCaptureAccess()
        ruch.bezRuchu = OgraniczonyRuch.wlaczony
        if NieprzeczytaneWiadomosci.czyWiadomosci(pid: pid) {
            rozmowy = NieprzeczytaneWiadomosci.shared.rozmowy
            nasluchRozmow = NieprzeczytaneWiadomosci.shared.$rozmowy
                .dropFirst()
                .sink { [weak self] in self?.przyjmij(rozmowy: $0) }
            bazaWiadomosciNiedostepna = NieprzeczytaneWiadomosci.shared.bazaNiedostepna
            nasluchBazy = NieprzeczytaneWiadomosci.shared.$bazaNiedostepna
                .dropFirst()
                .removeDuplicates()
                .sink { [weak self] niedostepna in
                    guard let self else { return }
                    self.bazaWiadomosciNiedostepna = niedostepna
                    // Wiersz z podpowiedzią przybył albo zniknął — panel zmienia wysokość.
                    // Po chwili: @Published ogłasza zmianę, zanim ją zapisze, a ramka czyta stan.
                    DispatchQueue.main.async {
                        WindowPeek.shared.dopasujRamke(pid: self.pid, liczbaOkien: self.windows.count,
                                                       rozmow: self.rozmowy.count)
                    }
                }
        }
        zrobMiniatury(okna)
        przelicz(zrodlo: PunktGrona(x: zrodlo, y: -Double(WindowPeek.margines + WindowPeek.stopka) - 24))
        nasluch = AppModel.shared.$okna
            .map { $0[pid] ?? [] }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] in self?.przyjmij($0) }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.zrobMiniatury(self.windows)
        }
    }

    deinit { timer?.invalidate() }

    var trusted: Bool { AXMenuMirror.isTrusted }

    /// Zgoda zapada w Ustawieniach systemowych, a macOS i tak każe aplikacji wystartować
    /// od nowa, zanim zacznie oddawać obrazy — stąd osobny komunikat zamiast cichej porażki.
    /// Ten proces nie zawsze widzi nową zgodę (stąd potrzeba restartu), więc nie wie, czy
    /// użytkownik już zaznaczył Vartę na liście. Restart w ciemno przy odmowie tylko
    /// zdejmował na sekundę pasek i wracał do tej samej podpowiedzi — teraz najpierw pytamy.
    static func uruchomPonowniePoZgodzie() {
        WindowPeek.shared.hide()
        if CGPreflightScreenCaptureAccess() { Power.uruchomPonownie(); return }
        let a = NSAlert()
        a.messageText = "Uruchomić Vartę ponownie?"
        a.informativeText = "Miniatury pojawią się po ponownym uruchomieniu, jeśli Varta jest zaznaczona w Ustawieniach systemowych → Prywatność i ochrona → Nagrywanie ekranu."
        a.addButton(withTitle: "Uruchom ponownie")
        a.addButton(withTitle: "Otwórz Ustawienia systemowe")
        a.addButton(withTitle: "Anuluj")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: Power.uruchomPonownie()
        case .alertSecondButtonReturn: openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")
        default: break
        }
    }

    func askForCapture() {
        guard Settings.shared.windowThumbs else { return }
        CGRequestScreenCaptureAccess()
        canCapture = CGPreflightScreenCaptureAccess()
        poproszono = true
        zrobMiniatury(windows)
    }

    /// Miejsca kół z układu grona — dla okien, które są (bez rozsypanych), a za nimi
    /// mniejsze kółeczka rozmów.
    func przelicz(zrodlo: PunktGrona? = nil) {
        let okna = windows.filter { !rozsypane.contains($0.id) }
        let r = GronoOkien.promienie(okien: okna.count, rozmow: rozmowy.count)
        let s = GronoOkien.uklad(r)
        let id = okna.map { Int($0.id) } + rozmowy.map(\.idKola)
        ruch.ustaw(r.indices.map { (id: id[$0], x: s[$0].x, y: s[$0].y, r: r[$0]) },
                   teraz: Date().timeIntervalSinceReferenceDate, zrodlo: zrodlo)
    }

    private func odswiezNajechane() {
        ruch.najechane = najechane.map(Int.init) ?? najechanaRozmowa.map { -Int($0) }
    }

    private func przyjmij(rozmowy swieze: [RozmowaNaPasku]) {
        rozmowy = swieze
        if let n = najechanaRozmowa, !swieze.contains(where: { $0.id == n }) { najechanaRozmowa = nil }
        przelicz()
        WindowPeek.shared.dopasujRamke(pid: pid, liczbaOkien: windows.count, rozmow: swieze.count)
    }

    /// Koło okna zamkniętego krzyżykiem rozsypało się: reszta zajmuje jego miejsce. Okno
    /// pytające o zapisanie zmian nie zamyka się od razu — wtedy koło po chwili wraca.
    func rozsypano(_ id: CGWindowID) {
        rozsypane.insert(id)
        if najechane == id { najechane = nil }
        przelicz()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.rozsypane.remove(id) != nil else { return }
            self.przelicz()
        }
    }

    private func przyjmij(_ swieze: [WindowInfo]) {
        windows = swieze
        if let n = najechane, !swieze.contains(where: { $0.id == n }) { najechane = nil }
        przelicz()
        // Wysokość potrafi się zmienić bez zmiany liczby kafelków — gdy zniknie wiersz
        // z podpowiedzią o zgodzie; `dopasujRamke` nic nie robi, gdy ramka wychodzi ta sama.
        WindowPeek.shared.dopasujRamke(pid: pid, liczbaOkien: swieze.count, rozmow: rozmowy.count)
        zrobMiniatury(swieze)
    }

    private func zrobMiniatury(_ okna: [WindowInfo]) {
        guard canCapture else { return }
        Miniatury.zrob(okna) { [weak self] in self?.shots.merge($0) { _, nowy in nowy } }
    }
}

/// Podgląd okien nad paskiem — to, co w Windows pokazuje zgrupowany przycisk paska zadań.
/// Osobne okno, bo pasek ma kilkadziesiąt pikseli wysokości i wszystko, co z niego
/// wystaje, zostałoby obcięte.
final class WindowPeek {
    static let shared = WindowPeek()

    /// Wokół grona: obrzeże cieczy, dryf, wzrost koła pod kursorem i cień.
    static let margines: CGFloat = 28
    /// Nad gronem podpis (aplikacja i okno pod kursorem), pod nim podpowiedź o zgodzie.
    static let podpis: CGFloat = 34
    static let stopka: CGFloat = 28

    private var panel: NSPanel?
    var widoczny: Bool { panel?.isVisible == true }
    private var pokaz: DispatchWorkItem?
    private var schowaj: DispatchWorkItem?
    private var pid: pid_t = 0
    /// Ekran, nad którego paskiem wisi podgląd — przy kilku monitorach nie zawsze główny.
    private var ekran: NSRect = barScreenFrame
    /// Otwarte menu: prawy klik na ikonie, menu zasobnika, menu aplikacji. Podgląd
    /// otwierany 0,45 s po najechaniu lądował NAD menu z prawego kliku i zasłaniał
    /// „Ukryj" i „Zakończ". Póki menu jest otwarte, podglądu nie ma wcale.
    private var menuOtwarte = false
    private var obserwatorzy: [NSObjectProtocol] = []

    /// Poziom podglądu: nad paskiem, ale pod wszystkimi menu (te mają `.popUpMenu`) —
    /// menu ma zawsze pierwszeństwo. Pył rozsypania jest poziom wyżej, nad podglądem.
    static let poziom = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)

    private init() {
        let nc = NotificationCenter.default
        // Bez kolejki: blok wykona się od razu, w trakcie otwierania menu.
        obserwatorzy = [
            nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { [weak self] _ in
                self?.menuOtwarte = true
                self?.hide()
            },
            nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { [weak self] _ in
                self?.menuOtwarte = false
            },
        ]
    }

    func request(pid: pid_t, name: String, icon: NSImage, x: CGFloat) {
        guard Settings.shared.windowPeek, !menuOtwarte else { return }
        // Wiadomości: rozmowy z nieprzeczytanymi czytamy już teraz — zdążą przed otwarciem.
        if NieprzeczytaneWiadomosci.czyWiadomosci(pid: pid) { NieprzeczytaneWiadomosci.shared.odswiez() }
        schowaj?.cancel()
        if self.pid == pid, panel?.isVisible == true { return }
        pokaz?.cancel()
        // Zwłoka: przy przesuwaniu myszą po pasku podgląd nie ma migać na każdej ikonie.
        let praca = DispatchWorkItem { [weak self] in self?.present(pid: pid, name: name, icon: icon, x: x) }
        pokaz = praca
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: praca)
    }

    func cancelHide() { schowaj?.cancel() }

    func scheduleHide() {
        pokaz?.cancel()
        schowaj?.cancel()
        // Krótka zwłoka na przejście myszą z paska na podgląd.
        let praca = DispatchWorkItem { [weak self] in self?.hide() }
        schowaj = praca
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: praca)
    }

    func hide() {
        pokaz?.cancel()
        panel?.orderOut(nil)
        panel = nil         // zwalnia też PeekModel, a z nim timer miniatur
        pid = 0
        AppModel.shared.sledzonyPid = nil
    }

    /// Czy na dole panelu jest wiersz z podpowiedzią o brakującej zgodzie. Ta sama
    /// reguła co w widoku (`PodpowiedzPodgladu.dla`) — inaczej panel rezerwowałby miejsce
    /// na wiersz, którego widok nie rysuje.
    static func brakDostepuDoWiadomosci(pid: pid_t) -> Bool {
        PodpowiedzPodgladu.dla(pid: pid, canCapture: true, poproszono: false, trusted: true) == .wiadomosci
    }

    static func zeStopka(pid: pid_t) -> Bool {
        PodpowiedzPodgladu.dla(pid: pid, canCapture: Settings.shared.windowThumbs && CGPreflightScreenCaptureAccess(),
                               poproszono: false, trusted: AXMenuMirror.isTrusted) != nil
    }

    /// Rozmiar i położenie panelu naraz: zależą od liczby okien (wielkości grona), od stopki
    /// i od punktu, nad którym panel ma wisieć. Jedno miejsce, bo składa to
    /// i otwarcie podglądu, i późniejsze dopasowanie w trakcie.
    private static func ramka(dla liczba: Int, rozmow: Int = 0, pid: pid_t, srodek: CGFloat, ekran: NSRect) -> NSRect {
        let grono = GronoOkien.obrys(liczba: liczba, rozmow: rozmow)
        // Nie węższy niż podpis z nazwą aplikacji i tytułem okna.
        let zadana = max(CGFloat(grono.szerokosc) + 2 * margines, 300)
        let szerokosc = min(zadana, ekran.width - 40)
        let lewo = min(max(srodek - szerokosc / 2, ekran.minX + 8), ekran.maxX - szerokosc - 8)
        // Tuż nad paskiem: pas nad nim to przezroczysty margines grona.
        return NSRect(x: lewo, y: ekran.minY + Config.barHeight + 2, width: szerokosc,
                      height: podpis + 2 * margines + CGFloat(grono.wysokosc) + (zeStopka(pid: pid) ? stopka : 0))
    }

    /// Liczba okien potrafi się zmienić, gdy podgląd jest już otwarty — zawartość
    /// odświeża się co sekundę, a ramka policzona przy otwarciu zostawałaby za duża
    /// albo obcinała ostatni kafelek. Woła `PeekModel`, gdy lista naprawdę się zmieni.
    ///
    /// Przy spadku do jednego okna panel zostaje (nawet bez miniatur, gdy `present`
    /// by się dla jednego nie otworzył): zabranie panelu sprzed kursora w trakcie
    /// patrzenia jest gorsze niż jeden kafelek. Znika, gdy aplikacja zamknie wszystko.
    func dopasujRamke(pid: pid_t, liczbaOkien: Int, rozmow: Int = 0) {
        guard let p = panel, self.pid == pid, p.isVisible else { return }
        // Bez kół panel zostaje tylko dla podpowiedzi, że rozmowy pokażą się po nadaniu zgody.
        guard liczbaOkien + rozmow > 0 || Self.brakDostepuDoWiadomosci(pid: pid) else { hide(); return }

        // Panel rośnie i maleje symetrycznie, żeby nie uciekał spod kursora.
        let nowa = Self.ramka(dla: liczbaOkien, rozmow: rozmow, pid: pid, srodek: p.frame.midX, ekran: ekran)
        guard abs(p.frame.width - nowa.width) > 0.5 || abs(p.frame.height - nowa.height) > 0.5
        else { return }
        p.setFrame(nowa, display: true, animate: false)
    }

    private func present(pid: pid_t, name: String, icon: NSImage, x: CGFloat) {
        guard !menuOtwarte else { return }
        let okna = AppModel.shared.okna[pid] ?? []
        // Jak w Windows: podgląd także dla jednego okna — ale tylko z miniaturą. Bez niej
        // kafelek z samą ikoną i tytułem nie mówi nic ponad to, co widać na przycisku.
        let zMiniatura = Settings.shared.windowThumbs && CGPreflightScreenCaptureAccess()
        // Wiadomości z nieprzeczytanymi — grono choćby z samych rozmów, nawet bez okien.
        let rozmow = NieprzeczytaneWiadomosci.czyWiadomosci(pid: pid) ? NieprzeczytaneWiadomosci.shared.rozmowy.count : 0
        // …albo z samą podpowiedzią, że rozmowy pokażą się po nadaniu zgody.
        guard okna.count > 1 || (okna.count == 1 && zMiniatura) || rozmow > 0 || Self.brakDostepuDoWiadomosci(pid: pid)
        else { hide(); return }
        dziennikPaska.notice("podgląd pid \(pid): \(okna.count) okien, pełny ekran \(okna.filter(\.pelnyEkran).count), na ekranie \(okna.filter(\.naEkranie).count), zminimalizowane \(okna.filter(\.minimized).count), bez elementu AX \(okna.filter { $0.element == nil }.count)")

        ekran = ekranPodKursorem
        let rect = Self.ramka(dla: okna.count, rozmow: rozmow, pid: pid, srodek: x, ekran: ekran)

        panel?.orderOut(nil)
        let p = makePanel(NSPanel.self, contentRect: rect, level: Self.poziom,
                          behavior: [.canJoinAllSpaces, .transient, .ignoresCycle],
                          root: WindowPeekView(pid: pid, name: name, icon: icon, okna: okna,
                                               zrodlo: x - rect.midX))
        p.orderFrontRegardless()
        panel = p
        self.pid = pid
        AppModel.shared.sledzonyPid = pid
    }
}

struct AppMenuButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings = Settings.shared
    @State private var lewo: CGFloat = 0

    var body: some View {
        HoverBox {
            HStack(spacing: 7) {
                if let icon = model.frontmostApp?.icon {
                    AppIcon(image: icon, size: 20)
                }
                Text(model.frontmostApp?.localizedName ?? "Finder")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: settings.buttonHeight)
        }
        .frame(maxWidth: 240, alignment: .leading)
        // Menu ma wyrastać z lewej krawędzi przycisku, a nie z miejsca kliknięcia —
        // inaczej za każdym razem lądowało gdzie indziej, zwykle przesunięte w prawo.
        // Położenie przycisku czytamy z tła — nakładka do klikania zabierałaby podświetlenie.
        .background(LewaKrawedz(x: $lewo))
        .onTapGesture { model.showAppMenu(atX: ekranPodKursorem.minX + lewo) }
        .help("Menu aktywnej aplikacji (Plik, Edycja, Widok…)")
    }
}

struct ClockView: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HoverBox {
            TimelineView(.everyMinute) { ctx in
                VStack(alignment: .trailing, spacing: 1) {
                    Text(ctx.date, format: .dateTime.hour().minute())
                    Text(ctx.date, format: .dateTime.day(.twoDigits).month(.twoDigits).year())
                }
                .font(.system(size: 11.5))
                .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .frame(height: settings.buttonHeight)
        }
        .onTapGesture { AppModel.shared.showClockMenu(atX: NSEvent.mouseLocation.x) }
        .help("Kalendarz")
    }
}

struct TaskbarView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var settings = Settings.shared
    /// Ostatnie położenia ikon i okno paska — z nich animacja rozsypania wie, gdzie zacząć.
    @State private var pamiec = PamiecPaska()
    /// Przeciągana aplikacja nad pustym miejscem paska — kreska za ostatnią przypiętą.
    @State private var celNaKoncu = false

    /// Przestrzeń współrzędnych całego paska; ikony podają w niej swoje ramki.
    static let przestrzen = "pasek-zadan"

    // Miejsce rezerwowane po bokach, żeby środkowy pasek nie wjechał pod zasobnik.
    // Symetrycznie, bo przyciski mają zostać wyśrodkowane względem ekranu.
    private static let sideReserve: CGFloat = 280
    /// Przyciski kurczą się do 30pt, zanim pasek zacznie się przewijać.
    /// Przyciski aplikacji są kwadratowe — bok równy wysokości paska, więc i podświetlenie
    /// jest kwadratem. Przy tłoku kurczą się w poziomie do 30 pt, zanim pasek zacznie się
    /// przewijać. Przycisk menu Start (`bok`) zawsze zostaje kwadratowy.
    private static func itemWidth(count: Int, budget: CGFloat, bok: CGFloat) -> CGFloat {
        guard count > 0 else { return bok }
        return min(bok, max(30, (budget - bok) / CGFloat(count)))
    }

    var body: some View {
        GeometryReader { geo in
            let items = model.taskItems
            // Kosz i Pobrane poszerzają prawą stronę; rezerwa rośnie symetrycznie,
            // żeby środkowe ikony nie wjechały pod nie.
            let zasobnik = IkonaZasobnika.podzial(dostepne: IkonaZasobnika.dostepne,
                                                  schowane: settings.schowaneWZasobniku)
            let dodatki = CGFloat((settings.showTrash ? 1 : 0) + (settings.showDownloads ? 1 : 0)) * 46
                + (settings.showPower ? 40 : 0) + (zasobnik.naPasku.contains(.nieUsypiaj) ? 40 : 0)
                + (zasobnik.podStrzalka.isEmpty ? 0 : 32) + 24     // + rozdzielone ikony zasobnika
            let budget = max(220, geo.size.width - 2 * (Self.sideReserve + dodatki))
            let bok = settings.buttonHeight
            let itemW = Self.itemWidth(count: items.count, budget: budget, bok: bok)
            let potrzebne = CGFloat(items.count) * (itemW + 2) + bok

            ZStack {
                HStack(spacing: 4) {
                    AppMenuButton(model: model)
                    Spacer()
                    if settings.showDownloads { PobraneButton() }
                    if settings.showTrash { KoszButton() }
                    HStack(spacing: 0) {
                        if !zasobnik.podStrzalka.isEmpty { StrzalkaZasobnika(schowane: zasobnik.podStrzalka) }
                        ForEach(zasobnik.naPasku) { IkonaZasobnikaWidok(ikona: $0, model: model) }
                    }
                    ClockView()
                    if settings.showPower { ZasilanieButton() }
                    // "Pokaż pulpit" – wąski pasek przy prawej krawędzi, jak w Windows
                    if settings.showDesktopButton {
                        Rectangle()
                            .fill(Color.primary.opacity(0.001))
                            .frame(width: 10)
                            .overlay(alignment: .leading) {
                                Rectangle().fill(Color.primary.opacity(0.18)).frame(width: 1, height: 24)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { model.toggleDesktop() }
                            .help("Pokaż pulpit")
                    }
                }
                .padding(.leading, 8)

                if potrzebne > budget {
                    ScrollView(.horizontal, showsIndicators: false) {
                        taskStrip(items, itemW)
                    }
                    .frame(width: budget)
                } else {
                    taskStrip(items, itemW)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Puste miejsce paska: upuszczona tu aplikacja staje na końcu przypiętych.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onDrop(of: UTType.doPaska, isTargeted: $celNaKoncu) { providers in
                        if model.dragging != nil {
                            model.movePin(before: nil)
                            return true
                        }
                        return model.upuszczone(providers, naIkone: nil, przed: nil)
                    }
            }
        }
        .coordinateSpace(name: Self.przestrzen)
        .background(UchwytPaska(pamiec: pamiec))
        .onPreferenceChange(RamkiIkon.self) { pamiec.ramki.merge($0) { _, nowa in nowa } }
        // Ikona zniknęła z paska — w jej miejscu rozsypuje się pył. Każdy pasek (także na
        // drugim monitorze) animuje własną kopię ikony.
        .onChange(of: model.duchy.map(\.id)) { _ in rozsypZnikniete() }
        // Pod paskiem leży prawdziwy Dock (rezerwuje miejsce). Półprzezroczysty materiał
        // pokazywałby jego rozmyte ikony, więc w tym trybie tło musi być kryjące.
        .background {
            if settings.zastepujeDock {
                Color(nsColor: .windowBackgroundColor)
            } else {
                VisualEffect(material: .menu)
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5)
        }
    }

    private func taskStrip(_ items: [TaskItem], _ itemW: CGFloat) -> some View {
        HStack(spacing: 2) {
            BarIconButton(systemName: settings.startSymbol,
                          help: settings.hotKey == .off
                                ? "Menu Start"
                                : "Menu Start (\(settings.hotKey.label))",
                          width: settings.buttonHeight, height: settings.buttonHeight) {
                StartMenu.shared.toggle()
            }
            ForEach(miejsca(items)) { m in
                if let item = m.item {
                    TaskButton(item: item, model: model, width: itemW, height: settings.buttonHeight)
                        // Upuszczenie w puste miejsce: kreska za ostatnią przypiętą ikoną.
                        .overlay(alignment: .trailing) {
                            DropLine(active: celNaKoncu && item.id == ostatniaPrzypieta(items)?.id)
                        }
                } else {
                    // Miejsce po zniknętej ikonie — puste, nad nim leci pył.
                    Color.clear.frame(width: itemW, height: settings.buttonHeight)
                }
            }
        }
    }

    private func ostatniaPrzypieta(_ items: [TaskItem]) -> TaskItem? {
        items.last { $0.url.map(model.isPinned) ?? false }
    }

    /// Przyciski plus puste miejsca po ikonach, które właśnie zniknęły (na ich dawnych pozycjach).
    private func miejsca(_ items: [TaskItem]) -> [MiejscePaska] {
        var wynik = items.map { MiejscePaska(id: $0.id, item: $0) }
        for d in model.duchy.sorted(by: { $0.indeks < $1.indeks }) {
            wynik.insert(MiejscePaska(id: d.id, item: nil), at: min(d.indeks, wynik.count))
        }
        return wynik
    }

    private func rozsypZnikniete() {
        let biezace = Set(model.duchy.map(\.id))
        pamiec.pokazane.formIntersection(biezace)
        for d in model.duchy where !pamiec.pokazane.contains(d.id) {
            pamiec.pokazane.insert(d.id)
            if let r = pamiec.ramki.removeValue(forKey: d.item.id), let naEkranie = pamiec.naEkranie(r) {
                Rozsypanie.pokaz(obraz: model.icon(for: d.item), ramka: naEkranie)
            } else {
                dziennikPaska.notice("rozsypanie pominięte: ikona poza widocznym paskiem")
            }
        }
    }
}

struct MiejscePaska: Identifiable {
    let id: String
    /// `nil` — puste miejsce po ikonie, która właśnie zniknęła.
    let item: TaskItem?
}

/// Położenia ikon na pasku (w przestrzeni `TaskbarView.przestrzen`), po identyfikatorze pozycji.
struct RamkiIkon: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, nowa in nowa }
    }
}

struct RamkaIkonyNaPasku: View {
    let id: String

    var body: some View {
        GeometryReader { g in
            Color.clear.preference(key: RamkiIkon.self, value: [id: g.frame(in: .named(TaskbarView.przestrzen))])
        }
    }
}

/// Pamięć jednego paska bez przerysowywania: ostatnie położenia ikon (zostają po zniknięciu
/// ikony — właśnie wtedy są potrzebne) i widok AppKit, przez który liczymy miejsce na ekranie.
final class PamiecPaska {
    var ramki: [String: CGRect] = [:]
    var pokazane: Set<String> = []
    weak var widok: NSView?

    /// Ramka z przestrzeni paska (y w dół) na ekran (AppKit, y w górę). `nil`, gdy pasek
    /// jest schowany (pełny ekran) albo ikona była poza widoczną częścią paska.
    func naEkranie(_ r: CGRect) -> NSRect? {
        guard let v = widok, let okno = v.window, okno.isVisible, okno.alphaValue > 0.5,
              v.bounds.contains(CGPoint(x: r.midX, y: r.midY)) else { return nil }
        let wynik = okno.convertToScreen(v.convert(r, to: nil))
        let srodek = NSPoint(x: wynik.midX, y: wynik.midY)
        guard NSScreen.screens.contains(where: { $0.frame.contains(srodek) }) else { return nil }
        return wynik
    }
}

/// Widok AppKit pod paskiem, odwrócony (y w dół) jak współrzędne SwiftUI.
final class WidokOdwrocony: NSView {
    override var isFlipped: Bool { true }
}

struct UchwytPaska: NSViewRepresentable {
    let pamiec: PamiecPaska
    func makeNSView(context: Context) -> NSView { let v = WidokOdwrocony(); pamiec.widok = v; return v }
    func updateNSView(_ v: NSView, context: Context) { pamiec.widok = v }
}
