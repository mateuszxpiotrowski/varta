import AppKit
import ApplicationServices

// MARK: - Pilnowanie dołu ekranu przy schowanym Docku
//
// Dock może rezerwować dół ekranu dla paska tylko wtedy, gdy jest widoczny — a widoczny
// prześwitywał spod paska (gdy pasek na chwilę znikał, w Mission Control, przy restarcie
// Varty). Przy „Dock schowany całkiem" (Ustawienia → System) Dock chowa się na stałe,
// a miejsce dla paska pilnuje Varta: okno, które system rozciągnął do dolnej krawędzi
// ekranu (maksymalizacja, kafelkowanie, „Wypełnij"), kończy się nad paskiem. Reguła —
// `DolEkranu` (Reguly.swift); tu tylko Dostępność: obserwatory zdarzeń okien wszystkich
// zwykłych aplikacji. Działa na każdym ekranie z paskiem, także dodatkowym.

final class PilnowanieDolu {
    static let shared = PilnowanieDolu()

    private var obserwatorzy: [pid_t: AXObserver] = [:]
    /// Sprawdzenia odłożone do końca ruchu okna — po jednym na okno.
    private var zaplanowane: [CFHashCode: DispatchWorkItem] = [:]
    /// Kiedy okno ostatnio poprawiliśmy: aplikacja, która nie przyjmuje rozmiaru (minimalna
    /// wysokość), nie może nas wciągnąć w niekończącą się pętlę poprawek.
    private var poprawione: [CFHashCode: Date] = [:]
    private var nasluch: [NSObjectProtocol] = []
    private(set) var wlaczone = false

    private init() {}

    var powinnoDzialac: Bool {
        Settings.shared.zastepujeDock && Settings.shared.ukryjDock && AXIsProcessTrusted()
    }

    /// Po zmianie ustawień, zgody na Dostępność albo przy starcie.
    func odswiez() {
        if powinnoDzialac { wlacz() } else { wylacz() }
    }

    private func wlacz() {
        guard !wlaczone else { return }
        wlaczone = true
        let nc = NSWorkspace.shared.notificationCenter
        nasluch = [
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                // Świeżo uruchomiona aplikacja jeszcze nie odpowiada na Dostępność.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.obserwuj(app) }
            },
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.porzuc(app.processIdentifier)
            },
        ]
        NSWorkspace.shared.runningApplications.forEach(obserwuj)
        dziennikPaska.notice("dół ekranu: pilnowanie włączone (\(self.obserwatorzy.count) aplikacji)")
    }

    private func wylacz() {
        guard wlaczone else { return }
        wlaczone = false
        nasluch.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        nasluch = []
        for pid in Array(obserwatorzy.keys) { porzuc(pid) }
        zaplanowane.values.forEach { $0.cancel() }
        zaplanowane = [:]
        poprawione = [:]
        dziennikPaska.notice("dół ekranu: pilnowanie wyłączone")
    }

    /// Po zmianie wysokości paska — każde okno sprawdzamy od nowa.
    func sprawdzWszystkie() {
        guard wlaczone else { return }
        for pid in obserwatorzy.keys {
            okna(AXUIElementCreateApplication(pid)).forEach { zaplanuj($0) }
        }
    }

    // MARK: Obserwatorzy

    private func obserwuj(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard wlaczone, app.activationPolicy == .regular, pid != getpid(), obserwatorzy[pid] == nil,
              !app.isTerminated else { return }
        var nowy: AXObserver?
        guard AXObserverCreate(pid, pilnowanieDoluZdarzenie, &nowy) == .success, let obs = nowy else { return }
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, 0.5)
        guard AXObserverAddNotification(obs, el, kAXWindowCreatedNotification as CFString, kontekst) == .success
        else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        obserwatorzy[pid] = obs
        for okno in okna(el) {
            dodajOkno(okno, obs)
            zaplanuj(okno)
        }
    }

    private func porzuc(_ pid: pid_t) {
        guard let obs = obserwatorzy.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
    }

    private var kontekst: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    /// Ruch i zmiana rozmiaru przychodzą tylko z obserwatora założonego na samym oknie.
    private func dodajOkno(_ okno: AXUIElement, _ obs: AXObserver) {
        for n in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXUIElementDestroyedNotification] {
            AXObserverAddNotification(obs, okno, n as CFString, kontekst)
        }
    }

    fileprivate func zdarzenie(_ el: AXUIElement, _ nazwa: String, _ obs: AXObserver) {
        guard wlaczone else { return }
        let klucz = CFHash(el)
        switch nazwa {
        case kAXUIElementDestroyedNotification:
            zaplanowane.removeValue(forKey: klucz)?.cancel()
            poprawione[klucz] = nil
        case kAXWindowCreatedNotification:
            dodajOkno(el, obs)
            zaplanuj(el)
        default:
            zaplanuj(el)
        }
    }

    // MARK: Sprawdzenie okna

    /// Po ustaniu ruchu: w trakcie maksymalizacji i przeciągania przychodzą dziesiątki zdarzeń.
    private func zaplanuj(_ okno: AXUIElement, proba: Int = 0) {
        let klucz = CFHash(okno)
        zaplanowane[klucz]?.cancel()
        let w = DispatchWorkItem { [weak self] in
            self?.zaplanowane[klucz] = nil
            self?.sprawdz(okno, proba: proba)
        }
        zaplanowane[klucz] = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private func sprawdz(_ okno: AXUIElement, proba: Int) {
        guard wlaczone else { return }
        // Użytkownik jeszcze trzyma okno (przeciąga albo zmienia rozmiar) — nie wyrywamy mu go.
        if NSEvent.pressedMouseButtons & 1 != 0 {
            if proba < 60 { zaplanuj(okno, proba: proba + 1) }
            return
        }
        guard (wartosc(okno, kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole as String,
              (wartosc(okno, "AXFullScreen") as? Bool) != true,
              (wartosc(okno, kAXMinimizedAttribute) as? Bool) != true,
              let ramka = ramka(okno) else { return }
        let ekrany = Self.ekranyZPaskiem
        guard let ekran = Reguly.ekranOkna(ramka, ekrany: ekrany) else { return }
        var mozna = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(okno, kAXSizeAttribute as CFString, &mozna)
        guard let nowa = DolEkranu.poprawka(okno: ramka, ekran: ekran, wysokoscPaska: Config.barHeight,
                                            mozeZmienicRozmiar: mozna.boolValue) else { return }
        let klucz = CFHash(okno)
        if let t = poprawione[klucz], Date().timeIntervalSince(t) < 1.5 {
            return          // poprawka nie została przyjęta — nie walczymy z aplikacją
        }
        poprawione[klucz] = Date()
        if nowa.origin != ramka.origin {
            var p = nowa.origin
            if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(okno, kAXPositionAttribute as CFString, v) }
        }
        if nowa.size != ramka.size {
            var s = nowa.size
            if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(okno, kAXSizeAttribute as CFString, v) }
        }
        var pid: pid_t = 0
        AXUIElementGetPid(okno, &pid)
        let nazwa = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?"
        dziennikPaska.notice("dół ekranu: okno \(nazwa, privacy: .public) \(NSStringFromRect(ramka), privacy: .public) → \(NSStringFromRect(nowa), privacy: .public)")
    }

    /// Ekrany z paskiem Varty, we współrzędnych CG (y w dół, jak ramki z Dostępności).
    private static var ekranyZPaskiem: [CGRect] {
        let h = NSScreen.screens.first?.frame.height ?? barScreenFrame.height
        let ekrany = Settings.shared.allScreens ? NSScreen.screens.map(\.frame) : [barScreenFrame]
        return ekrany.map { Reguly.ramkaCG($0, wysokoscGlownego: h) }
    }

    // MARK: Dostępność

    private func okna(_ app: AXUIElement) -> [AXUIElement] {
        (wartosc(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    }

    private func wartosc(_ el: AXUIElement, _ atrybut: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, atrybut as CFString, &v) == .success ? v : nil
    }

    private func ramka(_ okno: AXUIElement) -> CGRect? {
        guard let p = wartosc(okno, kAXPositionAttribute), let s = wartosc(okno, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var punkt = CGPoint.zero, rozmiar = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &punkt),
              AXValueGetValue(s as! AXValue, .cgSize, &rozmiar) else { return nil }
        return CGRect(origin: punkt, size: rozmiar)
    }
}

/// Wywołanie zwrotne obserwatora Dostępności (funkcja C — bez przechwytywania).
private func pilnowanieDoluZdarzenie(_ obs: AXObserver, _ el: AXUIElement, _ nazwa: CFString,
                                     _ kontekst: UnsafeMutableRawPointer?) {
    guard let kontekst else { return }
    Unmanaged<PilnowanieDolu>.fromOpaque(kontekst).takeUnretainedValue().zdarzenie(el, nazwa as String, obs)
}
