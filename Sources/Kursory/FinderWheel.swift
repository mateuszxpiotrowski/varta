import AppKit
import ApplicationServices

/// Koło menu w Finderze: przytrzymanie lewego przycisku na pulpicie albo w oknie folderu
/// otwiera koło, ruch wybiera pozycję, puszczenie ją wykonuje.
@MainActor
final class FinderWheel: ObservableObject {
    @Published private(set) var isEnabled = UserDefaults.standard.bool(forKey: enabledKey)
    /// Czy system pozwala nam podglądać zdarzenia myszy poza własnym oknem.
    @Published private(set) var isTrusted = AXIsProcessTrusted()
    @Published var message: String?
    /// Co aplikacja widziała ostatnio — widoczne w ustawieniach koła, żeby dało się sprawdzić,
    /// czy w ogóle dostaje kliknięcia i jak rozpoznała miejsce.
    @Published private(set) var seenPresses = 0
    @Published private(set) var lastNote = "jeszcze nic"

    private static let enabledKey = "finderWheelEnabled"
    /// Ile trzeba potrzymać i o ile można drgnąć, żeby to było jeszcze przytrzymanie.
    /// Po tylu sekundach pokazujemy kółko ładowania. Krótkie kliknięcia kończą się wcześniej,
    /// więc przy zwykłej pracy w Finderze nic nie mruga.
    private static let ringDelay = 0.1
    private static let slack: CGFloat = 14

    private let menu = RadialMenuController()
    private var monitors: [Any] = []
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var trustTimer: Timer?
    private var pressPoint: CGPoint?
    private var holdWork: DispatchWorkItem?
    private var ringWork: DispatchWorkItem?
    /// Rodzaj miejsca, nad którym otwarto koło. Samej ścieżki nie ustalamy od razu: pytanie Findera
    /// o bieżący folder trwa pół sekundy i zablokowałoby pokazanie koła oraz pogubiło ruchy myszy.
    private var pending: Target?
    /// Środek otwartego koła i liczniki ruchu — tylko do dziennika, żeby było wiadomo,
    /// czy po otwarciu w ogóle docierają zdarzenia ruchu i jak daleko sięga wskaźnik.
    private var wheelOrigin: CGPoint?
    /// Czy koło otwarto na pliku — od tego zależy zestaw pozycji i czego dotyczy akcja.
    private var onItem = false
    private var moves = 0
    private var reach: CGFloat = 0

    /// Układ koła: pozycje, czas przytrzymania, sposób wywołania.
    @Published private(set) var layout = WheelLayout()

    private var layoutURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(Kursory.nazwaKatalogu)/wheel.json")
    }

    func update(layout new: WheelLayout) {
        layout = new
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: layoutURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try encoder.encode(new).write(to: layoutURL, options: .atomic)
        } catch {
            message = "Nie udało się zapisać ustawień koła: \(error.localizedDescription)"
        }
    }

    private func loadLayout() {
        guard let data = try? Data(contentsOf: layoutURL),
              let saved = try? JSONDecoder().decode(WheelLayout.self, from: data) else { return }
        layout = saved
    }

    /// Pozycje do pokazania — zależnie od tego, czy wskaźnik stoi na pliku, czy na pustym miejscu.
    private func items(hasItem: Bool) -> [RadialItem] {
        layout.visible(hasItem: hasItem).map { action in
            RadialItem(title: action.title, symbol: action.symbol) { context in
                try action.run(in: context)
            }
        }
    }

    init() {
        loadLayout()
        if isEnabled { start() }
    }

    /// Pierwsza wolna nazwa: „Nowy folder”, „Nowy folder 2”, „Nowy folder 3”…
    nonisolated static func freeName(_ base: String, in folder: URL) -> String {
        var name = base
        var index = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) {
            name = "\(base) \(index)"
            index += 1
        }
        return name
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        isEnabled = enabled
        enabled ? start() : stop()
    }

    // MARK: - Nasłuch

    private func start() {
        install()
        // Zgoda na Dostępność bywa nadawana już po włączeniu koła, a monitor założony wcześniej
        // jej nie zobaczy — dlatego pilnujemy zmiany i zakładamy go wtedy od nowa.
        refreshTrust(prompt: true)
        watchTrust()
    }

    /// Zdarzenia, które nas interesują. `.mouseMoved` na wypadek, gdyby system przestał
    /// raportować ruch jako przeciąganie.
    private static let rodzaje: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp,
                                                 .mouseMoved, .otherMouseDown, .otherMouseDragged,
                                                 .otherMouseUp]

    /// Aktywny podgląd zdarzeń — w odróżnieniu od `addGlobalMonitorForEvents`, który tylko
    /// patrzy, ten potrafi zdarzenie zmienić. Potrzebne dla jednej rzeczy: dopóki koło jest
    /// otwarte, Finder nie może dostawać przeciągnięć, bo rozciągałby pod spodem gumkę
    /// zaznaczenia i wybór sektora zaznaczałby pliki na pulpicie.
    ///
    /// Wszystko inne przepuszczamy bez zmian — wciśnięcie i puszczenie docierają do Findera
    /// jak dotąd, więc klik zachowuje się tak samo jak przed zmianą. Gdyby tapa nie dało się
    /// założyć, wracamy do dawnego pasywnego podglądu: koło działa, tylko znowu zaznacza.
    private func install() {
        guard tap == nil, monitors.isEmpty else { return }

        let maska = Self.rodzaje.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let wskaznik = Unmanaged.passUnretained(self).toOpaque()
        let oddzwonienie: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let kolo = Unmanaged<FinderWheel>.fromOpaque(refcon).takeUnretainedValue()
            return MainActor.assumeIsolated { kolo.przezTapa(type: type, event: event) }
        }

        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: maska,
                                           callback: oddzwonienie, userInfo: wskaznik) else {
            log("NIE UDAŁO SIĘ założyć aktywnego podglądu — wracam do pasywnego")
            installPasywny()
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        tapSource = source
        log("podgląd zdarzeń założony (aktywny, zgoda: \(AXIsProcessTrusted()))")
    }

    /// Decyzja podejmowana przy każdym zdarzeniu myszy w systemie, więc musi być tania
    /// i nigdy nie rzucać. `nil` znaczy „zatrzymaj"; wszystko inne leci dalej.
    private func przezTapa(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS wyłącza tapa, który odpowiadał za wolno. Trzeba go wtedy włączyć z powrotem,
        // inaczej koło po cichu przestaje działać do następnego uruchomienia.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log("tap wyłączony przez system — włączony ponownie")
            return nil
        }
        if let nsEvent = NSEvent(cgEvent: event) { handle(nsEvent) }

        // Przeciągnięcie przy otwartym kole zamieniamy na zwykły ruch myszy, zamiast je usuwać.
        // Usunięcie wyglądałoby na prostsze, ale WindowServer przesuwa wskaźnik na podstawie
        // tych samych zdarzeń: skasowane przeciągnięcia unieruchamiają kursor, a wtedy nie da
        // się wybrać sektora. Po zamianie kursor jedzie normalnie, a Finder widzi ruch bez
        // wciśniętego przycisku — czyli nie ma czego dociągać i gumka zostaje zerowa.
        if menu.isOpen, type == .leftMouseDragged || type == .otherMouseDragged {
            event.type = .mouseMoved
        }
        return Unmanaged.passUnretained(event)
    }

    private func installPasywny() {
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved,
                                             .otherMouseDown, .otherMouseDragged, .otherMouseUp]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { event in
            MainActor.assumeIsolated { self.handle(event) }
        }) {
            monitors.append(monitor)
            log("podgląd zdarzeń założony (pasywny, zgoda: \(AXIsProcessTrusted()))")
        } else {
            log("NIE UDAŁO SIĘ założyć podglądu zdarzeń")
        }
    }

    private func stop() {
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        tapSource = nil
        tap = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        trustTimer?.invalidate()
        trustTimer = nil
        cancelHold()
        menu.close()
    }

    /// Otwiera panel Ustawień, w którym nadaje się zgodę.
    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    @discardableResult
    private func refreshTrust(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        if trusted != isTrusted { isTrusted = trusted }
        return trusted
    }

    private func watchTrust() {
        trustTimer?.invalidate()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.isEnabled else { timer.invalidate(); return }
                let was = self.isTrusted
                if self.refreshTrust(prompt: false), !was {
                    // Zgoda właśnie się pojawiła — monitor trzeba założyć na nowo.
                    self.monitors.forEach(NSEvent.removeMonitor)
                    self.monitors.removeAll()
                    self.install()
                }
            }
        }
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            // Gdyby puszczenie przycisku kiedyś do nas nie dotarło, koło zostałoby otwarte.
            // Nowe wciśnięcie zawsze zaczyna od czystego stanu.
            dropWheel()
            let spot = NSEvent.mouseLocation
            switch layout.trigger {
            case .holdLeft:
                beginHold(at: spot)
            case .optionClick:
                // Tu nie ma na co czekać — ⌥ i kliknięcie otwiera koło od razu.
                if event.modifierFlags.contains(.option) { openWheel(at: spot) }
            case .middleClick:
                break
            }

        case .otherMouseDown where layout.trigger == .middleClick:
            dropWheel()
            log("środkowy przycisk")
            openWheel(at: NSEvent.mouseLocation)

        case .leftMouseDragged, .mouseMoved, .otherMouseDragged:
            if menu.isOpen {
                trackPointer()
            } else if let press = pressPoint,
                      hypot(NSEvent.mouseLocation.x - press.x, NSEvent.mouseLocation.y - press.y) > Self.slack {
                hint("ruch przerwał przytrzymanie")
                cancelHold()
            }

        case .leftMouseUp, .otherMouseUp:
            finishGesture()
            cancelHold()

        default:
            break
        }
    }

    private func dropWheel() {
        guard menu.isVisible else { return }
        menu.close()
        pending = nil
    }

    private func trackPointer() {
        let point = NSEvent.mouseLocation
        moves += 1
        if let origin = wheelOrigin {
            reach = max(reach, hypot(point.x - origin.x, point.y - origin.y))
        }
        menu.update(pointer: point)
    }

    private func finishGesture() {
        // Samo kółko ładowania (zwykły, trochę dłuższy klik) to jeszcze nie gest — zamyka je
        // `cancelHold`. Liczniki ruchu są wtedy z poprzedniego koła, więc nie ma co zapisywać.
        guard menu.isOpen else { return }
        let atRelease = Int(menu.distance(from: NSEvent.mouseLocation))
        let sector = menu.selection.map(String.init) ?? "brak"
        let chosen = menu.close()
        log("po otwarciu: ruchów \(moves), najdalej \(Int(reach)) pt, "
            + "w chwili puszczenia \(atRelease) pt, sektor \(sector) "
            + "(próg wyboru \(Int(RadialMenuController.deadZone)) pt, "
            + "anulowanie poniżej \(Int(RadialMenuController.releaseZone)) pt)")
        // Dopiero teraz, po zakończeniu gestu, wolno nam blokować się na rozmowie z Finderem.
        // Osobnym obiegiem: to wywołanie siedzi jeszcze w obsłudze zdarzenia myszy, a system
        // wyłącza podgląd, który trzyma zdarzenie zbyt długo.
        if let chosen, let pending {
            DispatchQueue.main.async { [self] in run(chosen, in: context(for: pending)) }
        }
        note(chosen.map { "wykonano: \($0.title)" } ?? "anulowano")
        pending = nil
        wheelOrigin = nil
    }

    /// Dziennik w ~/Library/Application Support/Varta/wheel.log — bez niego nie da się sprawdzić,
    /// co aplikacja widzi, gdy koło zawodzi na cudzym ekranie.
    private static let logURL: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("\(Kursory.nazwaKatalogu)/wheel.log")

    /// Zapis idzie kolejką w tle: większość wpisów powstaje w obsłudze zdarzeń myszy,
    /// a czekanie tam na dysk opóźnia mysz we wszystkich aplikacjach.
    private static let logQueue = DispatchQueue(label: "pl.mateusz.varta.kolo-dziennik", qos: .utility)
    private nonisolated static let logLimit = 512 * 1024

    private func log(_ text: String) {
        let stamp = Self.stamp.string(from: Date())
        guard let data = "\(stamp) \(text)\n".data(using: .utf8) else { return }
        let url = Self.logURL
        Self.logQueue.async { Self.append(data, to: url) }
    }

    /// Dopisuje wiersz; dziennik większy niż `logLimit` odkłada najpierw do `wheel.1.log`
    /// (poprzedni odłożony przepada), więc razem nie urosną ponad dwa limity.
    private nonisolated static func append(_ data: Data, to url: URL) {
        if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, size > logLimit {
            let old = url.deletingLastPathComponent().appendingPathComponent("wheel.1.log")
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: url, to: old)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            // wynik zamknięcia nieistotny — dziennik jest pomocniczy
            try? handle.close()
        } else {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? data.write(to: url)
        }
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private func note(_ text: String) {
        lastNote = text
        log(text)
    }

    /// Tylko podpowiedź w ustawieniach, bez dziennika. Dla tego, co zdarza się przy zwykłych
    /// kliknięciach w innych aplikacjach: zapisywane tworzyło spis wszystkich kliknięć w systemie.
    private func hint(_ text: String) {
        if lastNote != text { lastNote = text }
    }

    private func beginHold(at point: CGPoint) {
        seenPresses += 1
        cancelHold()
        pressPoint = point

        let ring = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.startRing(at: point) }
        }
        ringWork = ring
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.ringDelay, execute: ring)

        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.openWheel(at: point) }
        }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + layout.holdDelay, execute: work)
    }

    /// Kółko ładowania pokazujemy tylko tam, gdzie koło naprawdę wyskoczy.
    private func startRing(at point: CGPoint) {
        guard let kind = targetUnderPointer(point) else { return }
        pending = kind
        log("kółko ładowania nad: \(kind == .desktop ? "pulpitem" : "oknem Findera")")
        menu.startLoading(at: point, duration: layout.holdDelay - Self.ringDelay,
                          radius: layout.radius)
    }

    /// Czy wskaźnik stoi na pliku albo folderze. Pytamy Dostępności — to kilkadziesiąt milisekund,
    /// a Findera o ścieżkę pytamy dopiero po geście.
    private func pointsAtItem(_ point: CGPoint) -> Bool {
        guard let finder = NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == "com.apple.finder" }) else { return false }
        let spot = flipped(point)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(finder.processIdentifier),
                                               Float(spot.x), Float(spot.y), &element) == .success,
              var current = element else { return false }
        // Ikona pliku siedzi w wierszu albo komórce; puste tło to od razu obszar przewijania lub okno.
        for _ in 0..<8 {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &role)
            switch role as? String {
            case kAXRowRole as String, kAXCellRole as String, "AXImage":
                return true
            case kAXScrollAreaRole as String, kAXWindowRole as String, kAXListRole as String:
                return false
            default:
                break
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent else { return false }
            current = unsafeDowncast(next as AnyObject, to: AXUIElement.self)
        }
        return false
    }

    private func cancelHold() {
        holdWork?.cancel()
        holdWork = nil
        ringWork?.cancel()
        ringWork = nil
        pressPoint = nil
        // Przerwane przytrzymanie zabiera ze sobą kółko ładowania; otwarte koło zamyka puszczenie.
        if menu.isVisible, !menu.isOpen {
            menu.close()
            pending = nil
        }
    }

    private func openWheel(at point: CGPoint) {
        guard let kind = pending ?? targetUnderPointer(point) else { return }
        pending = kind
        onItem = pointsAtItem(point)
        let visible = items(hasItem: onItem)
        guard !visible.isEmpty else {
            log("koło NIE otwarte — brak pozycji dla tego miejsca")
            return
        }
        note("koło otwarte nad: \(kind == .desktop ? "pulpitem" : "oknem Findera")"
             + (onItem ? ", na pliku" : ""))
        // Finder dostał już wciśnięcie i ma pod spodem prostokąt zaznaczenia o zerowym rozmiarze
        // (przytrzymanie wymaga bezruchu). Nie przerywamy tego sztucznym puszczeniem przycisku —
        // po nim system przestaje raportować ruch jako przeciąganie i wybór sektora przestaje
        // działać. Zamiast tego od tej chwili tap nie przepuszcza przeciągnięć, więc gumka
        // zostaje zerowa i nic się nie zaznacza.
        wheelOrigin = point
        moves = 0
        reach = 0
        menu.show(visible, at: point, radius: layout.radius)
    }

    private func run(_ item: RadialItem, in context: WheelContext) {
        do {
            try item.run(context)
            log("akcja „\(item.title)” wykonana na \(context.subject.path)")
        } catch {
            log("akcja „\(item.title)” nie powiodła się: \(error.localizedDescription)")
            message = "Nie udało się: \(error.localizedDescription)"
        }
    }

    // MARK: - Gdzie jesteśmy

    /// Współrzędne ekranu z początkiem w lewym górnym rogu — tak liczy je lista okien.
    private func flipped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.height ?? 0) - point.y)
    }

    /// Co jest pod wskaźnikiem.
    enum Target: Equatable {
        case desktop
        case finderWindow
    }

    /// Sama decyzja, bez sięgania do systemu — dzięki temu da się ją sprawdzić na zadanym układzie okien.
    /// `spot` ma początek w lewym górnym rogu ekranu, tak jak prostokąty okien.
    nonisolated func target(at spot: CGPoint, in windows: [[String: Any]]) -> Target? {
        func contains(_ window: [String: Any]) -> Bool {
            guard let b = window[kCGWindowBounds as String] as? [String: Any],
                  let x = b["X"] as? Double, let y = b["Y"] as? Double,
                  let width = b["Width"] as? Double, let height = b["Height"] as? Double else { return false }
            return CGRect(x: x, y: y, width: width, height: height).contains(spot)
        }
        func layer(_ window: [String: Any]) -> Int { window[kCGWindowLayer as String] as? Int ?? 0 }
        func isFinder(_ window: [String: Any]) -> Bool {
            window[kCGWindowOwnerName as String] as? String == "Finder"
        }

        // Okien powyżej warstwy 0 nie bierzemy pod uwagę: bywają niewidoczne i rozciągnięte na cały
        // ekran (np. nakładka procesu zrzutów ekranu), a wtedy blokowałyby koło wszędzie.
        // Pasek menu i Dock odcina obszar roboczy ekranu w `folderUnderPointer`.
        // Pierwsze zwykłe okno pod wskaźnikiem decyduje: okno Findera albo cudze.
        if let window = windows.first(where: { layer($0) == 0 && contains($0) }) {
            return isFinder(window) ? .finderWindow : nil
        }
        // Nic nie zasłania — zostaje pulpit, o ile leży pod wskaźnikiem.
        return windows.contains { isFinder($0) && contains($0) } ? .desktop : nil
    }

    /// Dokąd trafi akcja. Ustalane dopiero po zakończeniu gestu, bo potrafi blokować na pół sekundy.
    private func context(for kind: Target) -> WheelContext {
        WheelContext(folder: folder(for: kind), item: onItem ? finderSelection() : nil)
    }

    /// Plik, na którym stał wskaźnik. Wciśnięcie zaznacza go w Finderze, więc pytamy o zaznaczenie.
    private func finderSelection() -> URL? {
        let source = "tell application \"Finder\" to POSIX path of (item 1 of (get selection) as alias)"
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        if error != nil {
            log("nie udało się odczytać zaznaczenia w Finderze")
            return nil
        }
        return result.stringValue.map { URL(fileURLWithPath: $0) }
    }

    private func folder(for kind: Target) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch kind {
        case .desktop:
            return home.appendingPathComponent("Desktop")
        case .finderWindow:
            let started = Date()
            let folder = finderInsertionLocation() ?? home
            log(String(format: "folder okna Findera ustalony w %.0f ms: %@",
                       Date().timeIntervalSince(started) * 1000, folder.path))
            return folder
        }
    }

    /// Rodzaj miejsca pod wskaźnikiem — sam odczyt listy okien, bez pytania Findera o ścieżkę.
    func targetUnderPointer(_ point: CGPoint) -> Target? {
        // Pasek menu i Dock leżą poza obszarem roboczym ekranu — tam koła nie otwieramy.
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              screen.visibleFrame.contains(point) else {
            hint("pasek menu albo Dock")
            return nil
        }
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        let kind = target(at: flipped(point), in: windows)
        if kind == nil { hint("nie Finder") }
        return kind
    }

    /// Folder okna Findera na wierzchu. Wymaga zgody na sterowanie Finderem.
    private func finderInsertionLocation() -> URL? {
        let source = "tell application \"Finder\" to POSIX path of (insertion location as alias)"
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        if let error {
            note("Finder nie odpowiedział (\(error[NSAppleScript.errorNumber] ?? "?")) — biorę katalog domowy")
            return nil
        }
        return result.stringValue.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
