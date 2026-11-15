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

struct HoverBox<Content: View>: View {
    var active = false
    @ViewBuilder var content: () -> Content
    @State private var hover = false

    var body: some View {
        content()
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.10 : (active ? 0.07 : 0))))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

/// Folder Pobrane — to, co w Docku siedziało po prawej stronie kreski.
struct PobraneButton: View {
    var height: CGFloat

    var body: some View {
        BarIconButton(systemName: "arrow.down.circle", help: "Pobrane", height: height) {
            if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
                NSWorkspace.shared.open(url)
            }
        }
    }
}

/// Kosz: klik otwiera, upuszczenie pliku wyrzuca, menu kontekstowe opróżnia.
/// Otwieranie i opróżnianie idzie przez Findera, bo Kosz to jego widok, nie zwykły folder.
struct KoszButton: View {
    var height: CGFloat
    @State private var cel = false

    var body: some View {
        BarIconButton(systemName: cel ? "trash.fill" : "trash", help: "Kosz", height: height) {
            Power.appleScript("tell application \"Finder\"\nopen trash\nactivate\nend tell")
        }
        .onDrop(of: [.fileURL], isTargeted: $cel) { providers in
            for p in providers where p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
            }
            return true
        }
        .contextMenu {
            Button("Otwórz Kosz") {
                Power.appleScript("tell application \"Finder\"\nopen trash\nactivate\nend tell")
            }
            // Finder sam pyta o potwierdzenie, zgodnie z ustawieniem użytkownika.
            Button("Opróżnij Kosz…") {
                Power.appleScript("tell application \"Finder\"\nactivate\nempty trash\nend tell")
            }
        }
    }
}

struct BarIconButton: View {
    let systemName: String
    let help: String
    var height: CGFloat = 40
    let action: () -> Void

    var body: some View {
        HoverBox {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: height)
        }
        .onTapGesture(perform: action)
        .help(help)
    }
}

struct TaskButton: View {
    let item: TaskItem
    @ObservedObject var model: AppModel
    var width: CGFloat = 44
    var height: CGFloat = 42
    @State private var celDropu = false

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
                        .overlay(alignment: .topTrailing) { plakietka }
                    wskaznik
                }
                .frame(width: width, height: height)
            }
            .overlay(alignment: .leading) { DropLine(active: celDropu) }
            .onTapGesture {
                WindowPeek.shared.hide()
                model.click(item)
            }
            .onHover { inside in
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
                if let url = item.url {
                    Button(item.app == nil ? "Otwórz" : "Pokaż / nowe okno") { model.open(url) }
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

    /// Przestawiać można tylko przypięte – uruchomione „z boku" nie mają swojego miejsca
    /// w zapisanej kolejności, więc nie ma czego przenosić.
    @ViewBuilder
    private func reorderable<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        if let url = item.url, model.isPinned(url) {
            content()
                .onDrag {
                    model.dragging = url
                    return NSItemProvider(object: url.path as NSString)
                }
                .onDrop(of: [.fileURL, .text], isTargeted: $celDropu) { providers in
                    // Ten sam cel obsługuje dwa gesty: przestawianie przypiętej ikony
                    // (wtedy `dragging` jest ustawione) i plik upuszczony z zewnątrz.
                    if model.dragging != nil {
                        model.movePin(before: url)
                        return true
                    }
                    return model.otworz(providers, w: item)
                }
        } else {
            content()
                .onDrop(of: [.fileURL], isTargeted: nil) { model.otworz($0, w: item) }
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
    private var timer: Timer?
    private var nasluch: AnyCancellable?

    /// Lista okien przychodzi z `AppModel.okna` — wspólnego źródła dla całego paska —
    /// i stamtąd też płyną kolejne zmiany. Własny jest tu tylko timer miniatur:
    /// obraz okna zmienia się, choć lista okien stoi w miejscu.
    init(pid: pid_t, name: String, icon: NSImage, okna: [WindowInfo]) {
        self.pid = pid
        self.name = name
        self.icon = icon
        self.windows = okna
        // Preflight nigdy nie pyta użytkownika — samo pytanie zostaje pod przyciskiem.
        self.canCapture = Settings.shared.windowThumbs && CGPreflightScreenCaptureAccess()
        zrobMiniatury(okna)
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
    func askForCapture() {
        guard Settings.shared.windowThumbs else { return }
        CGRequestScreenCaptureAccess()
        canCapture = CGPreflightScreenCaptureAccess()
        poproszono = true
        zrobMiniatury(windows)
    }

    private func przyjmij(_ swieze: [WindowInfo]) {
        windows = swieze
        // Wysokość potrafi się zmienić bez zmiany liczby kafelków — gdy zniknie wiersz
        // z podpowiedzią o zgodzie; `dopasujRamke` nic nie robi, gdy ramka wychodzi ta sama.
        WindowPeek.shared.dopasujRamke(pid: pid, liczbaOkien: swieze.count)
        zrobMiniatury(swieze)
    }

    private func zrobMiniatury(_ okna: [WindowInfo]) {
        guard canCapture else { return }
        let ids = okna.filter { !$0.minimized }.map(\.id)
        guard !ids.isEmpty else { return }
        capture(ids)
    }

    private func capture(_ ids: [CGWindowID]) {
        if #available(macOS 14.0, *) {
            Task { [weak self] in
                let gotowe = await Self.shotsViaSCK(ids)
                await MainActor.run { [weak self] in self?.merge(gotowe) }
            }
        } else {
            // Starsza droga: od macOS 14 wyparta przez ScreenCaptureKit, ale wciąż jedyna na 13.
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var out: [CGWindowID: NSImage] = [:]
                for id in ids {
                    guard let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, id,
                                                           [.boundsIgnoreFraming, .nominalResolution])
                    else { continue }
                    out[id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
                DispatchQueue.main.async { self?.merge(out) }
            }
        }
    }

    private func merge(_ fresh: [CGWindowID: NSImage]) {
        guard !fresh.isEmpty else { return }
        shots.merge(fresh) { _, nowy in nowy }
    }

    @available(macOS 14.0, *)
    private static func shotsViaSCK(_ ids: [CGWindowID]) async -> [CGWindowID: NSImage] {
        // Spis okien pobierany raz na odświeżenie, nie raz na okno.
        guard let content = try? await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: false) else { return [:] }
        var out: [CGWindowID: NSImage] = [:]
        for id in ids {
            guard let win = content.windows.first(where: { $0.windowID == id }),
                  win.frame.width > 1, win.frame.height > 1 else { continue }
            let cfg = SCStreamConfiguration()
            // Miniatura – pełna rozdzielczość byłaby marnotrawstwem przy 160 px szerokości.
            cfg.width = max(2, Int(win.frame.width / 3))
            cfg.height = max(2, Int(win.frame.height / 3))
            cfg.showsCursor = false
            guard let cg = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: win), configuration: cfg)
            else { continue }
            out[id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        return out
    }
}

/// Podgląd okien nad paskiem — to, co w Windows pokazuje zgrupowany przycisk paska zadań.
/// Osobne okno, bo pasek ma kilkadziesiąt pikseli wysokości i wszystko, co z niego
/// wystaje, zostałoby obcięte.
final class WindowPeek {
    static let shared = WindowPeek()

    static let cardWidth: CGFloat = 168
    static let thumbHeight: CGFloat = 100

    private var panel: NSPanel?
    var widoczny: Bool { panel?.isVisible == true }
    private var pokaz: DispatchWorkItem?
    private var schowaj: DispatchWorkItem?
    private var pid: pid_t = 0

    func request(pid: pid_t, name: String, icon: NSImage, x: CGFloat) {
        guard Settings.shared.windowPeek else { return }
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

    /// Czy na dole panelu jest wiersz z podpowiedzią o brakującej zgodzie. Musi
    /// odpowiadać `WindowPeekView.podpowiedz`, łącznie z wyłączonymi miniaturami —
    /// inaczej panel rezerwuje 26 px na wiersz, którego widok nie rysuje.
    private static var zeStopka: Bool {
        Settings.shared.windowThumbs
            && !(AXMenuMirror.isTrusted && CGPreflightScreenCaptureAccess())
    }

    /// Rozmiar i położenie panelu naraz: zależą od liczby kafelków, od stopki
    /// i od punktu, nad którym panel ma wisieć. Jedno miejsce, bo składa to
    /// i otwarcie podglądu, i późniejsze dopasowanie w trakcie.
    private static func ramka(dla liczba: Int, srodek: CGFloat, ekran: NSRect) -> NSRect {
        let zadana = CGFloat(liczba) * (cardWidth + 6) + 20
        let szerokosc = min(zadana, ekran.width - 40)
        let lewo = min(max(srodek - szerokosc / 2, ekran.minX + 8), ekran.maxX - szerokosc - 8)
        return NSRect(x: lewo, y: ekran.minY + Config.barHeight + 8,
                      width: szerokosc, height: thumbHeight + 62 + (zeStopka ? 26 : 0))
    }

    /// Liczba okien potrafi się zmienić, gdy podgląd jest już otwarty — zawartość
    /// odświeża się co sekundę, a ramka policzona przy otwarciu zostawałaby za duża
    /// albo obcinała ostatni kafelek. Woła `PeekModel`, gdy lista naprawdę się zmieni.
    ///
    /// Przy spadku do jednego okna panel celowo zostaje, choć `present` by się dla
    /// jednego nie otworzył: zabranie panelu sprzed kursora w trakcie patrzenia jest
    /// gorsze niż jeden kafelek. Znika dopiero, gdy aplikacja zamknie wszystko.
    func dopasujRamke(pid: pid_t, liczbaOkien: Int) {
        guard let p = panel, self.pid == pid, p.isVisible else { return }
        guard liczbaOkien > 0 else { hide(); return }

        // Panel rośnie i maleje symetrycznie, żeby nie uciekał spod kursora.
        let nowa = Self.ramka(dla: liczbaOkien, srodek: p.frame.midX, ekran: barScreenFrame)
        guard abs(p.frame.width - nowa.width) > 0.5 || abs(p.frame.height - nowa.height) > 0.5
        else { return }
        p.setFrame(nowa, display: true, animate: false)
    }

    private func present(pid: pid_t, name: String, icon: NSImage, x: CGFloat) {
        let okna = AppModel.shared.okna[pid] ?? []
        guard okna.count > 1 else { hide(); return }   // jedno okno obsługuje sam klik

        let rect = Self.ramka(dla: okna.count, srodek: x, ekran: barScreenFrame)

        panel?.orderOut(nil)
        let p = makePanel(NSPanel.self, contentRect: rect, level: .popUpMenu,
                          behavior: [.canJoinAllSpaces, .transient, .ignoresCycle],
                          root: WindowPeekView(pid: pid, name: name, icon: icon, okna: okna))
        p.orderFrontRegardless()
        panel = p
        self.pid = pid
        AppModel.shared.sledzonyPid = pid
    }
}

struct WindowPeekView: View {
    @StateObject private var model: PeekModel

    init(pid: pid_t, name: String, icon: NSImage, okna: [WindowInfo]) {
        _model = StateObject(wrappedValue: PeekModel(pid: pid, name: name, icon: icon, okna: okna))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.windows) { w in karta(w) }
                }
                .padding(.horizontal, 10)
            }

            if let hint = podpowiedz {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle").font(.system(size: 10))
                    Text(hint).font(.system(size: 10))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                .contentShape(Rectangle())
                .onTapGesture { model.askForCapture() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(VisualEffect(material: .popover, cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        // Mysz wędruje z paska na podgląd — dopóki jest nad nim, podgląd nie znika.
        .onHover { inside in
            if inside { WindowPeek.shared.cancelHide() } else { WindowPeek.shared.scheduleHide() }
        }
    }

    private var podpowiedz: String? {
        if !Settings.shared.windowThumbs { return nil }
        if model.poproszono && !model.canCapture {
            return "Po zaznaczeniu Varty na liście uruchom ją ponownie (menu Start → zasilanie → Zakończ Vartę)"
        }
        if !model.canCapture { return "Kliknij, aby włączyć miniatury (zgoda na Nagrywanie ekranu)" }
        if !model.trusted { return "Wybór konkretnego okna wymaga zgody na Dostępność" }
        return nil
    }

    private func karta(_ w: WindowInfo) -> some View {
        KartaOkna(okno: w, model: model)
    }
}

struct AppMenuButton: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings = Settings.shared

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
            .frame(height: settings.contentHeight)
        }
        .frame(maxWidth: 240, alignment: .leading)
        // Menu ma wyrastać z lewej krawędzi przycisku, a nie z miejsca kliknięcia —
        // inaczej za każdym razem lądowało gdzie indziej, zwykle przesunięte w prawo.
        // Nakładka, bo tylko wewnątrz GeometryReadera znamy położenie przycisku na ekranie.
        .overlay {
            GeometryReader { g in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.showAppMenu(atX: barScreenFrame.minX + g.frame(in: .global).minX)
                    }
            }
        }
        .help("Menu aktywnej aplikacji (Plik, Edycja, Widok…)")
    }
}

struct TrayView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var volume = VolumeMonitor.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HoverBox {
            HStack(spacing: 10) {
                Image(systemName: model.networkSymbol)
                Image(systemName: volume.symbol)
                if let b = model.battery {
                    HStack(spacing: 3) {
                        Image(systemName: b.symbol)
                        Text("\(b.percent)%").font(.system(size: 11))
                    }
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: settings.contentHeight)
        }
        .onTapGesture { model.showTrayMenu(atX: NSEvent.mouseLocation.x) }
        .help("Szybkie ustawienia")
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
            .frame(height: settings.contentHeight)
        }
        .onTapGesture { AppModel.shared.showClockMenu(atX: NSEvent.mouseLocation.x) }
        .help("Kalendarz")
    }
}

struct TaskbarView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var settings = Settings.shared

    // Miejsce rezerwowane po bokach, żeby środkowy pasek nie wjechał pod zasobnik.
    // Symetrycznie, bo przyciski mają zostać wyśrodkowane względem ekranu.
    private static let sideReserve: CGFloat = 280
    private static let startButtonWidth: CGFloat = 48

    /// Przyciski kurczą się do 30pt, zanim pasek zacznie się przewijać.
    private static func itemWidth(count: Int, budget: CGFloat) -> CGFloat {
        guard count > 0 else { return 44 }
        return min(44, max(30, (budget - startButtonWidth) / CGFloat(count)))
    }

    var body: some View {
        GeometryReader { geo in
            let items = model.taskItems
            // Kosz i Pobrane poszerzają prawą stronę; rezerwa rośnie symetrycznie,
            // żeby środkowe ikony nie wjechały pod nie.
            let dodatki = CGFloat((settings.showTrash ? 1 : 0) + (settings.showDownloads ? 1 : 0)) * 46
            let budget = max(220, geo.size.width - 2 * (Self.sideReserve + dodatki))
            let itemW = Self.itemWidth(count: items.count, budget: budget)
            let potrzebne = CGFloat(items.count) * (itemW + 2) + Self.startButtonWidth

            ZStack {
                HStack(spacing: 4) {
                    AppMenuButton(model: model)
                    Spacer()
                    if settings.showDownloads { PobraneButton(height: settings.buttonHeight) }
                    if settings.showTrash { KoszButton(height: settings.buttonHeight) }
                    TrayView(model: model)
                    ClockView()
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
        }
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
                                ? "Aplikacje"
                                : "Aplikacje (\(settings.hotKey.label))",
                          height: settings.buttonHeight) {
                StartMenu.shared.toggle()
            }
            ForEach(items) { item in
                TaskButton(item: item, model: model, width: itemW, height: settings.buttonHeight)
            }
        }
    }
}

/// Jeden kafelek podglądu. Osobny widok, bo krzyżyk zamykania pokazuje się dopiero
/// po najechaniu — a to stan pojedynczego kafelka, nie całego panelu.
struct KartaOkna: View {
    let okno: WindowInfo
    @ObservedObject var model: PeekModel
    @State private var najechany = false

    private var szerokosc: CGFloat { WindowPeek.cardWidth - 12 }

    var body: some View {
        HoverBox {
            VStack(spacing: 4) {
                miniatura
                    .frame(width: szerokosc, height: WindowPeek.thumbHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                    .overlay(alignment: .topTrailing) { krzyzyk }

                HStack(spacing: 4) {
                    if okno.minimized {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                    }
                    Text(okno.title)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(width: szerokosc, alignment: .leading)
            }
            .padding(6)
        }
        .onHover { najechany = $0 }
        .onTapGesture {
            AXMenuMirror.raise(okno, pid: model.pid)
            WindowPeek.shared.hide()
        }
        .help(okno.title)
    }

    @ViewBuilder
    private var miniatura: some View {
        if let shot = model.shots[okno.id], !okno.minimized {
            // Wypełnia cały kafelek kosztem przycięcia: okna mają różne proporcje, a przy
            // dopasowaniu „w całości" wąskie zostawały z pustymi pasami po bokach.
            // Kotwica u góry, bo tam jest tytuł i pasek narzędzi — po nich poznaje się okno.
            Image(nsImage: shot)
                .resizable()
                .interpolation(.medium)
                .aspectRatio(contentMode: .fill)
                .frame(width: szerokosc, height: WindowPeek.thumbHeight, alignment: .top)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06))
                // Zminimalizowane okno nie ma czego pokazać – nie ma powierzchni.
                AppIcon(image: model.icon, size: 32).opacity(okno.minimized ? 0.45 : 1)
            }
        }
    }

    /// Zamyka to jedno okno bez przełączania się do niego. Tylko gdy Dostępność dała
    /// uchwyt do okna — inaczej nie ma czym nacisnąć jego przycisku zamykania.
    @ViewBuilder
    private var krzyzyk: some View {
        if najechany, okno.element != nil {
            Button {
                AXMenuMirror.zamknij(okno)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.black.opacity(0.65)))
            }
            .buttonStyle(.plain)
            .padding(4)
            .help("Zamknij okno")
        }
    }
}
