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

// MARK: - Stan aplikacji

final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var pinned: [URL] = [] { didSet { sprawdzZnikniecia() } }
    @Published var startPins: [URL] = []
    @Published var running: [NSRunningApplication] = [] { didSet { sprawdzZnikniecia() } }
    /// Ikony, które właśnie zniknęły z paska (zamknięta nieprzypięta aplikacja albo
    /// odpięta). Przez chwilę trzymają swoje miejsce — puste, bo nad nim rozsypuje się
    /// pył — a potem miejsce zamyka się płynnie, zamiast od razu przesuwać sąsiadów.
    @Published private(set) var duchy: [DuchIkony] = []
    private var poprzednieZadania: [TaskItem]?
    @Published var frontmostApp: NSRunningApplication?
    @Published private(set) var allApps: [AppEntry] = []
    @Published private(set) var groupedApps: [LetterGroup] = []
    @Published var battery: BatteryInfo?
    @Published var networkSymbol = "wifi"
    @Published var startToken = 0
    /// Liczba okien na aplikację — rysujemy z tego podwójny wskaźnik pod ikoną.
    @Published private(set) var okna: [pid_t: [WindowInfo]] = [:]
    /// Plakietki z Docka (np. liczba nieprzeczytanych), po ścieżce pakietu aplikacji.
    @Published private(set) var plakietki: [String: String] = [:]
    /// Przeciągana przypięta aplikacja. Przenoszenie odbywa się w jednej liście,
    /// więc wystarczy adres źródła — nic nie musi jechać przez schowek.
    @Published var dragging: URL?

    // Wyszukiwarka w menu Start
    @Published var query = "" { didSet { updateResults() } }
    @Published private(set) var rows: [StartRow] = []
    @Published var selectedIndex = 0

    /// Czy wśród wyników jest choć jedna aplikacja — reszta (rachunek, panel, internet)
    /// pojawia się zawsze, więc sama długość listy nic nie mówi.
    var hasAppMatches: Bool {
        rows.contains { if case .app = $0 { return true } else { return false } }
    }

    var hasFileMatches: Bool {
        rows.contains { if case .plik = $0 { return true } else { return false } }
    }

    // Tryb przeglądania (puste pole szukania): zaznaczona pozycja — kafelek albo wiersz,
    // identyfikator jak w widoku („pin-…", „czeste-…", „nowe-…", „az-…").
    @Published var wybranyWPrzegladaniu: String?
    @Published private(set) var frequentApps: [AppEntry] = []
    @Published private(set) var recentApps: [AppEntry] = []

    /// Gdzie na ekranie są widoczne teraz pozycje — zapisuje widok listy; bez
    /// @Published, bo zmienia się przy każdym przewinięciu i nie ma czego przerysowywać.
    var ramkiWPrzegladaniu: [String: CGRect] = [:]
    var wysokoscListy: CGFloat = 0

    /// Wszystkie pozycje do zaznaczania, w układzie z ekranu.
    var elementyPrzegladania: [ElementSiatki] {
        let s = Settings.shared
        return NawigacjaPrzegladania.uloz([
            .init(ids: startPins.map { "pin-" + $0.path }, kolumny: s.startColumns),
            .init(ids: frequentApps.map { "czeste-" + $0.id }, kolumny: 1),
            .init(ids: recentApps.map { "nowe-" + $0.id }, kolumny: 1),
        ] + groupedApps.map { .init(ids: $0.apps.map { "az-" + $0.id }, kolumny: s.listColumns) })
    }

    /// Identyfikator rzędu na liście, w którym stoi pozycja („rzad-" + pierwsza pozycja
    /// rzędu) — do niego przewija się lista, bo do pozycji w środku rzędu się nie da.
    func idRzedu(_ id: String) -> String? {
        let e = elementyPrzegladania
        guard let w = e.first(where: { $0.id == id })?.wiersz else { return nil }
        return e.first { $0.wiersz == w }.map { "rzad-" + $0.id }
    }

    /// Adres aplikacji pod identyfikatorem pozycji.
    func adresPozycji(_ id: String) -> URL? {
        if id.hasPrefix("pin-") { return URL(fileURLWithPath: String(id.dropFirst(4))) }
        let wpis = id.split(separator: "-", maxSplits: 1).last.map(String.init)
        return allApps.first { $0.id == wpis }?.url
    }

    private let pinKey = "taskbarPins"
    private let startPinKey = "startPins"
    private let usageKey = "usageCounts"
    private var iconCache: [String: NSImage] = [:]
    private var resolvedPaths: [String: String] = [:]
    private var byPath: [String: AppEntry] = [:]
    private var usage: [String: Int] = [:]
    private var hiddenByDesktop: [NSRunningApplication] = []
    private let monitor = NWPathMonitor()
    private let indexer = AppIndexer()

    private init() {
        loadPins()
        usage = (UserDefaults.standard.dictionary(forKey: usageKey) as? [String: Int]) ?? [:]
        refreshRunning()
        frontmostApp = NSWorkspace.shared.frontmostApplication
        indexer.onUpdate = { [weak self] apps in self?.setApps(apps) }
        indexer.start()
        observeWorkspace()
        startBattery()
        startNetwork()
        startWindowCounts()
    }

    private func setApps(_ apps: [AppEntry]) {
        allApps = apps
        var map: [String: AppEntry] = [:]
        for a in apps {
            map[a.url.path] = a
            map[a.iconPath] = a
        }
        byPath = map

        var dict: [String: [AppEntry]] = [:]
        for a in apps {
            let first = String(a.name.prefix(1)).uppercased()
            let key = first.rangeOfCharacter(from: .letters) != nil ? first : "#"
            dict[key, default: []].append(a)
        }
        groupedApps = dict
            .map { LetterGroup(id: $0.key, apps: $0.value) }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }

        // Dane były już liczone na potrzeby rankingu wyszukiwania – tu po prostu
        // stają się widoczne.
        frequentApps = apps
            .filter { usageCount($0) > 0 }
            .sorted { usageCount($0) > usageCount($1) }
            .prefix(4)
            .map { $0 }
        let granica = Date().addingTimeInterval(-30 * 86_400)
        recentApps = apps
            .filter { ($0.dateAdded ?? .distantPast) > granica }
            .sorted { ($0.dateAdded ?? .distantPast) > ($1.dateAdded ?? .distantPast) }
            .prefix(4)
            .map { $0 }

        if let w = wybranyWPrzegladaniu, adresPozycji(w) == nil { wybranyWPrzegladaniu = nil }
        updateResults()
    }

    func entry(for url: URL) -> AppEntry? {
        byPath[url.path] ?? byPath[resolvedPath(url)]
    }

    // MARK: Wyszukiwanie z rankingiem

    private func usageCount(_ e: AppEntry) -> Int { usage[e.bundleID ?? e.url.path] ?? 0 }

    private func score(_ q: String, qc: String, tokens: [String], _ e: AppEntry) -> Int {
        var best = e.keys.map { ocenaNazwy(q, qc: qc, tokens: tokens, $0) }.max() ?? 0
        guard best > 0 else { return 0 }
        best += min(usageCount(e) * 4, 150)                     // często używane wyżej
        if let d = e.lastUsed {
            let days = -d.timeIntervalSinceNow / 86_400
            if days < 2 { best += 60 } else if days < 30 { best += 25 }
        }
        return best
    }

    private func updateResults() {
        let raw = query.trimmingCharacters(in: .whitespaces)
        let q = normalize(raw)
        guard !q.isEmpty else {
            if !rows.isEmpty { rows = [] }
            selectedIndex = 0
            return
        }
        let tokens = q.split(separator: " ").map(String.init)
        let qc = q.replacingOccurrences(of: " ", with: "")
        var scored: [(app: AppEntry, score: Int)] = []
        for app in allApps {
            let s = score(q, qc: qc, tokens: tokens, app)
            if s > 0 { scored.append((app: app, score: s)) }
        }
        scored.sort { a, b in
            a.score != b.score
                ? a.score > b.score
                : a.app.name.localizedStandardCompare(b.app.name) == .orderedAscending
        }

        czesci = Czesci(
            // Rachunek na górze: kto wpisuje „12*7", ten nie szuka aplikacji.
            rachunek: Calc.evaluate(raw).map { .calc(expression: raw, result: $0) },
            aplikacje: scored.prefix(40).map { StartRow.app($0.app) },
            panele: SettingsPane.matching(q, qc: qc).prefix(4).map(StartRow.pane),
            web: .web(raw))
        // Pliki z poprzedniej litery, które dalej pasują — lista nie mruga, zanim
        // przyjdą nowe.
        let slowa = WyszukiwaniePlikow.slowa(raw)
        pliki = pliki.filter { WyszukiwaniePlikow.pasuje($0, slowa) }
        zlozWiersze(zachowajZaznaczenie: false)

        guard Settings.shared.szukajPlikow else { pliki = []; return }
        WyszukiwaniePlikow.shared.szukaj(raw) { [weak self] znalezione in
            guard let self, self.query.trimmingCharacters(in: .whitespaces) == raw else { return }
            self.pliki = znalezione
            self.zlozWiersze(zachowajZaznaczenie: true)
        }
    }

    private struct Czesci {
        var rachunek: StartRow?
        var aplikacje: [StartRow]
        var panele: [StartRow]
        var web: StartRow
    }
    private var czesci: Czesci?
    /// Pliki i foldery dla bieżącego zapytania — przychodzą z opóźnieniem.
    private(set) var pliki: [PlikWynik] = []

    /// Kolejność wyników: rachunek, aplikacje, pliki i foldery (najpierw ostatnio
    /// otwierane), panele ustawień, internet. Przy plikach aplikacji jest mniej, żeby
    /// pliki nie lądowały pod czterdziestoma luźno pasującymi aplikacjami.
    private func zlozWiersze(zachowajZaznaczenie: Bool) {
        guard let c = czesci else { return }
        let poprzednie = zachowajZaznaczenie && rows.indices.contains(selectedIndex) && selectedIndex > 0
            ? rows[selectedIndex].id : nil
        var out: [StartRow] = []
        if let r = c.rachunek { out.append(r) }
        out += c.aplikacje.prefix(pliki.isEmpty ? 40 : 8)
        out += pliki.map(StartRow.plik)
        out += c.panele
        if case .web(let tekst) = c.web { out.append(.wZawartosci(tekst)) }
        out.append(c.web)
        rows = out
        // Zaznaczenie, które użytkownik przesunął strzałkami, zostaje na tym samym wierszu.
        selectedIndex = poprzednie.flatMap { id in out.firstIndex { $0.id == id } } ?? 0
    }

    /// ↑/↓ (`delta` ±1): po wynikach szukania albo — przy pustym polu — po kafelkach
    /// i listach menu Start, wiersz po wierszu.
    func moveSelection(_ delta: Int) {
        guard !query.isEmpty else {
            przesunWPrzegladaniu { e, id in NawigacjaPrzegladania.pion(e, od: id, krok: delta) }
            return
        }
        selectedIndex = min(max(selectedIndex + delta, 0), max(rows.count - 1, 0))
    }

    /// ←/→ przy pustym polu chodzą po pozycjach (kafelki obok siebie, kolumny listy).
    /// Gdy w polu jest tekst, należą do kursora — stąd informacja, czy zdarzenie zużyte.
    @discardableResult
    func moveSelectionHorizontally(_ delta: Int) -> Bool {
        guard query.isEmpty else { return false }
        przesunWPrzegladaniu { e, id in NawigacjaPrzegladania.poziom(e, od: id, krok: delta) }
        return true
    }

    /// Bez zaznaczenia pierwsze naciśnięcie zaznacza najwyższą widoczną pozycję —
    /// a nie pierwszą literę listy A–Z, która mogła być daleko w dół lub w górę.
    private func przesunWPrzegladaniu(_ krok: ([ElementSiatki], String) -> String?) {
        let e = elementyPrzegladania
        guard !e.isEmpty else { return }
        if let w = wybranyWPrzegladaniu, e.contains(where: { $0.id == w }) {
            wybranyWPrzegladaniu = krok(e, w) ?? w
        } else {
            wybranyWPrzegladaniu = NawigacjaPrzegladania.najwyzejWidoczny(
                e, ramki: ramkiWPrzegladaniu, wysokoscWidoku: wysokoscListy)
        }
    }

    func launchSelected() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            if let w = wybranyWPrzegladaniu, let u = adresPozycji(w) { open(u); StartMenu.shared.hide() }
            return
        }
        guard rows.indices.contains(selectedIndex) else { return }
        activate(rows[selectedIndex])
    }

    func activate(_ row: StartRow) {
        switch row {
        case .app(let e):
            open(e.url)
            StartMenu.shared.hide()
        case .calc(_, let result):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
            StartMenu.shared.hide()
        case .pane(let p):
            openSettings(p.pane)
            StartMenu.shared.hide()
        case .plik(let p):
            NSWorkspace.shared.open(p.url)
            WyszukiwaniePlikow.shared.otwarto(p)
            StartMenu.shared.hide()
        case .wZawartosci(let tekst):
            StartMenu.shared.hide()
            OknoWyszukiwania.shared.pokaz(tekst: tekst)
        case .web:
            webSearch()
        }
    }

    func webSearch() {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        if let url = URL(string: "https://www.google.com/search?q=\(q)") { NSWorkspace.shared.open(url) }
        StartMenu.shared.hide()
    }

    func resetStart() {
        query = ""
        selectedIndex = 0
        wybranyWPrzegladaniu = nil
        startToken += 1
    }

    private func recordUse(_ app: NSRunningApplication) {
        guard let key = app.bundleIdentifier ?? app.bundleURL?.path else { return }
        usage[key, default: 0] += 1
        UserDefaults.standard.set(usage, forKey: usageKey)
    }

    // MARK: Przypięte

    private func existing(_ paths: [String]) -> [URL] {
        paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    private func loadPins() {
        let d = UserDefaults.standard
        let taskbarDefault = [
            Config.finderPath,
            "/Applications/Safari.app",
            "/System/Applications/Mail.app",
            "/System/Applications/Utilities/Terminal.app",
            Config.systemSettingsPath,
        ]
        let startDefault = [
            "/Applications/Safari.app", "/System/Applications/Mail.app",
            "/System/Applications/Calendar.app", "/System/Applications/Notes.app",
            "/System/Applications/Photos.app", "/System/Applications/Messages.app",
            "/System/Applications/Music.app", "/System/Applications/App Store.app",
            Config.systemSettingsPath, "/System/Applications/Calculator.app",
            "/System/Applications/Utilities/Terminal.app", "/System/Applications/Preview.app",
            "/System/Applications/Reminders.app", "/System/Applications/Maps.app",
            "/System/Applications/FaceTime.app", "/System/Applications/TextEdit.app",
            "/System/Applications/Utilities/Activity Monitor.app",
            Config.finderPath,
        ]
        pinned = existing(d.stringArray(forKey: pinKey) ?? taskbarDefault)
        startPins = existing(d.stringArray(forKey: startPinKey) ?? startDefault)
    }

    private func savePins() {
        UserDefaults.standard.set(pinned.map(\.path), forKey: pinKey)
        UserDefaults.standard.set(startPins.map(\.path), forKey: startPinKey)
    }

    /// Aplikacje nie przenoszą się w trakcie działania, więc rozwijanie aliasów (dotyka dysku)
    /// pamiętamy — `same` leci w pętlach przy każdym odrysowaniu paska.
    private func resolvedPath(_ url: URL) -> String {
        if let cached = resolvedPaths[url.path] { return cached }
        let canonical = url.canonicalPath
        resolvedPaths[url.path] = canonical
        return canonical
    }

    private func same(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        return resolvedPath(a) == resolvedPath(b)
    }

    func isPinned(_ url: URL) -> Bool { pinned.contains { same($0, url) } }
    func isStartPinned(_ url: URL) -> Bool { startPins.contains { same($0, url) } }

    func togglePin(_ url: URL) {
        if isPinned(url) { pinned.removeAll { same($0, url) } } else { pinned.append(url) }
        savePins()
    }

    func toggleStartPin(_ url: URL) {
        if isStartPinned(url) { startPins.removeAll { same($0, url) } } else { startPins.append(url) }
        savePins()
    }

    func movePin(before target: URL) { move(&pinned, before: target) }
    func moveStartPin(before target: URL) { move(&startPins, before: target) }

    private func move(_ list: inout [URL], before target: URL) {
        defer { dragging = nil }
        guard let src = dragging,
              let from = list.firstIndex(where: { same($0, src) }),
              let to = list.firstIndex(where: { same($0, target) }),
              from != to else { return }
        let item = list.remove(at: from)
        // Po usunięciu indeksy za `from` przesuwają się o jeden w lewo.
        list.insert(item, at: to > from ? to - 1 : to)
        savePins()
    }

    // MARK: Uruchomione aplikacje

    func refreshRunning() {
        let me = Bundle.main.bundleIdentifier
        let fresh = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != me
        }
        // Przełączenie aplikacji nie zmienia zbioru uruchomionych – nie publikuj bez potrzeby.
        if fresh.map(\.processIdentifier) != running.map(\.processIdentifier) { running = fresh }
    }

    /// Porównuje pasek sprzed i po zmianie listy przypiętych albo uruchomionych.
    private func sprawdzZnikniecia() {
        let nowe = taskItems
        defer { poprzednieZadania = nowe }
        guard let stare = poprzednieZadania, Rozsypanie.wlaczone else { return }
        func opis(_ i: TaskItem) -> (id: String, sciezka: String?) { (i.id, i.url.map(resolvedPath)) }
        let zniknely = Set(Pyl.zniknely(stare: stare.map(opis), nowe: nowe.map(opis)))
        guard !zniknely.isEmpty else { return }
        let nowi = stare.enumerated()
            .filter { zniknely.contains($0.element.id) }
            .map { DuchIkony(id: "duch-" + UUID().uuidString, item: $0.element, indeks: $0.offset) }
        duchy += nowi
        let ids = Set(nowi.map(\.id))
        // Miejsce zamyka się, gdy front rozpadu przejdzie przez całą ikonę.
        DispatchQueue.main.asyncAfter(deadline: .now() + Pyl.czasFrontu + Pyl.rozrzutFrontu) { [weak self] in
            withAnimation(.easeInOut(duration: 0.25)) { self?.duchy.removeAll { ids.contains($0.id) } }
        }
    }

    var taskItems: [TaskItem] {
        var runningByPath: [String: NSRunningApplication] = [:]
        for app in running {
            guard let u = app.bundleURL else { continue }
            let key = resolvedPath(u)
            if runningByPath[key] == nil { runningByPath[key] = app }   // pierwsza instancja wygrywa
        }
        var items: [TaskItem] = []
        var used = Set<pid_t>()
        for url in pinned {
            let app = runningByPath[resolvedPath(url)]
            if let app { used.insert(app.processIdentifier) }
            items.append(TaskItem(id: url.path, url: url, app: app))
        }
        for app in running where !used.contains(app.processIdentifier) {
            items.append(TaskItem(id: "pid-\(app.processIdentifier)", url: app.bundleURL, app: app))
        }
        return items
    }

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        let refreshNames: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        for name in refreshNames {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.refreshRunning()
                if let f = self.frontmostApp, f.isTerminated {
                    self.frontmostApp = NSWorkspace.shared.frontmostApplication
                }
            }
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self,
                  let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            self.frontmostApp = app
            self.hiddenByDesktop = []
            self.recordUse(app)
            self.refreshRunning()
        }
    }

    // MARK: Akcje

    /// Aktywacja przez `NSWorkspace`, nie `NSRunningApplication.activate`: od macOS 14
    /// system potrafi zignorować `activate` wołane z aplikacji, która sama nie jest
    /// aktywna — a pasek nigdy nie jest, bo jego panel nie przejmuje fokusu. Właśnie
    /// to „czasami" nie przenosiło do okna na innej przestrzeni, np. pełnoekranowego.
    func przywolaj(_ app: NSRunningApplication) {
        app.unhide()
        if let url = app.bundleURL { open(url) } else { app.activate(options: [.activateAllWindows]) }
    }

    func open(_ url: URL) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
    }

    func click(_ item: TaskItem) {
        if let app = item.app {
            // Przy włączonej liście okien pod kursorem klik ma działać jak w Windows:
            // pokaż albo zminimalizuj. Wybór okna jest wtedy w podglądzie, nie w menu.
            if !Settings.shared.windowPeek,
               let okna = AXMenuMirror.shared.windowsMenu(pid: app.processIdentifier) {
                popUpAboveBar(okna, x: NSEvent.mouseLocation.x)
                return
            }
            let isFront = app.processIdentifier == frontmostApp?.processIdentifier
            let tutaj = WindowList.naBiezacejPrzestrzeni(pid: app.processIdentifier)
            // Jak w Windows: klik w aktywną aplikację ją chowa — ale tylko wtedy, gdy jej
            // okno faktycznie widać na tej przestrzeni. Aplikacja zostaje „aktywna" także
            // po przejściu z jej pełnego ekranu na pusty pulpit; schowanie jej wtedy
            // chowało okno, do którego użytkownik właśnie chciał wrócić.
            if isFront && !app.isHidden && app.isActive && tutaj.widoczne {
                // Okna pełnoekranowego nie da się schować ani zminimalizować — próba
                // wyrzucała z jego przestrzeni i zostawiała aplikację ukrytą.
                if !tutaj.pelnoekranowe { app.hide() }
            } else if tutaj.widoczne {
                // Okno jest tu — przełączamy od razu, bez pytania aplikacji o okna
                // (zajęta przeglądarka potrafi odpowiadać AX po kilkaset milisekund).
                przywolaj(app)
            } else {
                AXMenuMirror.przywrocAplikacje(app)
            }
        } else if let url = item.url {
            open(url)
        }
    }

    func toggleDesktop() {
        if !hiddenByDesktop.isEmpty {
            hiddenByDesktop.forEach { $0.unhide() }
            hiddenByDesktop = []
            return
        }
        let toHide = running.filter { !$0.isHidden && $0.bundleIdentifier != Config.finderBundleID }
        toHide.forEach { $0.hide() }
        NSRunningApplication.runningApplications(withBundleIdentifier: Config.finderBundleID)
            .first?.activate(options: [])
        hiddenByDesktop = toHide
    }

    func showAppMenu(atX x: CGFloat) {
        guard let app = frontmostApp else { return }
        AXMenuMirror.shared.popUp(pid: app.processIdentifier, x: x)
    }

    func showClockMenu(atX x: CGFloat) {
        let m = NSMenu()
        m.addItem(CalendarItem())
        m.addItem(.separator())
        m.addItem(ActionItem("Otwórz Kalendarz", symbol: "calendar") {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                AppModel.shared.open(url)
            }
        })
        m.addItem(ActionItem("Data i godzina…", symbol: "clock") {
            openSettings("com.apple.Date-Time-Settings.extension")
        })
        popUpAboveBar(m, x: x)
    }

    // MARK: Ikony i nazwy

    func icon(_ url: URL?) -> NSImage {
        guard let url else { return Self.placeholderIcon }
        if let cached = iconCache[url.path] { return cached }
        // rozwijamy aliasy, żeby nie było strzałki skrótu (np. Safari)
        let path = resolvedPath(url)
        let img = iconCache[path] ?? NSWorkspace.shared.icon(forFile: path)
        iconCache[path] = img
        iconCache[url.path] = img       // trafienie w cache bez dotykania dysku
        return img
    }

    private static let placeholderIcon =
        NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()

    func icon(for item: TaskItem) -> NSImage {
        if let url = item.url { return icon(url) }
        return item.app?.icon ?? icon(nil)
    }

    func displayName(_ url: URL) -> String {
        if let e = entry(for: url) { return e.name }
        return stripAppSuffix(FileManager.default.displayName(atPath: url.path))
    }

    // MARK: Bateria i sieć

    /// Otwarcie nowego okna nie wywołuje żadnego powiadomienia NSWorkspace, więc jedyne
    /// wyjście to odpytywanie.
    ///
    /// To jest JEDYNE miejsce, które pyta o okna. Wskaźnik pod ikoną, podgląd po
    /// najechaniu i menu okien czytają ten sam słownik `okna` — wcześniej każde z nich
    /// pytało samo, własnym timerem, i potrafiły pokazać różne liczby dla tej samej
    /// aplikacji. Przy okazji z głównego wątku zniknęły ostatnie synchroniczne
    /// zapytania AX: otwarcie podglądu i menu bierze gotową listę stąd.
    private static let oknaQueue = DispatchQueue(label: "pl.mateusz.varta.okna", qos: .utility)
    private var odczytTrwa = false
    private var szybkiTimer: Timer?

    /// Aplikacja, której podgląd jest otwarty: jej okna odświeżamy co sekundę, żeby
    /// tytuły w podglądzie były żywe, zamiast przyspieszać odpytywanie wszystkich.
    var sledzonyPid: pid_t? {
        didSet {
            guard sledzonyPid != oldValue else { return }
            szybkiTimer?.invalidate()
            szybkiTimer = nil
            guard let pid = sledzonyPid else { return }
            szybkiTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.odswiezOkna(tylko: pid)
            }
        }
    }

    private func startWindowCounts() {
        odswiezOkna()
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.odswiezOkna()
            self?.odswiezPlakietki()
        }
    }

    /// Tą samą kolejką co okna: to też AX, tylko do Docka, i też nie może się nawarstwiać.
    private func odswiezPlakietki() {
        Self.oknaQueue.async { [weak self] in
            let fresh = Plakietki.odczytaj()
            DispatchQueue.main.async {
                guard let self, fresh != self.plakietki else { return }
                self.plakietki = fresh
            }
        }
    }

    func plakietka(_ item: TaskItem) -> String? {
        guard let url = item.app?.bundleURL ?? item.url else { return nil }
        return plakietki[Plakietki.klucz(url)]
    }

    /// Plik upuszczony na ikonę otwiera się w tej aplikacji — tak jak w Docku.
    func otworz(_ providers: [NSItemProvider], w item: TaskItem) -> Bool {
        guard let appURL = item.app?.bundleURL ?? item.url else { return false }
        let plikowe = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !plikowe.isEmpty else { return false }
        var urls: [URL] = []
        let grupa = DispatchGroup()
        for p in plikowe {
            grupa.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { DispatchQueue.main.async { urls.append(url) } }
                DispatchQueue.main.async { grupa.leave() }
            }
        }
        grupa.notify(queue: .main) {
            guard !urls.isEmpty else { return }
            NSWorkspace.shared.open(urls, withApplicationAt: appURL,
                                    configuration: NSWorkspace.OpenConfiguration())
        }
        return true
    }

    /// Przy kilkunastu aplikacjach, z których część jest zajęta, jedno przeliczenie
    /// potrafi przekroczyć okres timera — bez tej blokady zlecenia by się nawarstwiały.
    private func odswiezOkna(tylko jeden: pid_t? = nil) {
        guard !odczytTrwa else { return }
        odczytTrwa = true
        let pidy = jeden.map { [$0] } ?? running.map(\.processIdentifier)
        // `wszystkie` woła AX, więc tylko stąd — nigdy z głównego wątku.
        Self.oknaQueue.async { [weak self] in
            let fresh = WindowList.wszystkie(pidy: pidy)
            DispatchQueue.main.async {
                guard let self else { return }
                self.odczytTrwa = false
                var nowe = jeden == nil ? fresh : self.okna
                if let jeden { nowe[jeden] = fresh[jeden] }
                if nowe != self.okna { self.okna = nowe }
            }
        }
    }

    func windowCount(_ item: TaskItem) -> Int {
        guard let pid = item.app?.processIdentifier else { return 0 }
        return okna[pid]?.count ?? 0
    }

    private func startBattery() {
        battery = Self.readBattery()
        // Run loop trzyma timer sam. Publikujemy tylko realne zmiany – każdy zapis
        // przerysowuje cały pasek, a odczyt zwykle zwraca ten sam procent.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let fresh = Self.readBattery()
            if fresh != self.battery { self.battery = fresh }
        }
    }

    static func readBattery() -> BatteryInfo? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for ps in sources {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any]
            else { continue }
            let cur = desc["Current Capacity"] as? Int ?? 0
            let max = desc["Max Capacity"] as? Int ?? 100
            let charging = desc["Is Charging"] as? Bool ?? false
            let onAC = (desc["Power Source State"] as? String) == "AC Power"
            let pct = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            return BatteryInfo(percent: pct, charging: charging, podlaczona: onAC)
        }
        return nil
    }

    private func startNetwork() {
        monitor.pathUpdateHandler = { [weak self] path in
            let sym: String
            if path.status != .satisfied { sym = "wifi.slash" }
            else if path.usesInterfaceType(.wifi) { sym = "wifi" }
            else { sym = "network" }
            DispatchQueue.main.async { self?.networkSymbol = sym }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
    }

    // MARK: Logowanie

    var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Varta: login item error \(error)")
        }
        objectWillChange.send()
    }
}
