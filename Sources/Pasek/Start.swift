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
import os

/// Dziennik stanu paska. Podgląd: `log show --last 1h --predicate 'subsystem == "pl.mateusz.varta"'`.
let dziennikPaska = Logger(subsystem: "pl.mateusz.varta", category: "pasek")

// MARK: - Start aplikacji

/// Varta powstała ze scalenia WinBara i Kursorów. Obie miały własny identyfikator
/// pakietu, a więc własną domenę `UserDefaults` i własny katalog danych — nowy
/// identyfikator `pl.mateusz.varta` zaczynałby od zera i wyglądałoby to jak utrata
/// wszystkiego: pasek wracałby do domyślnej wysokości i tracił przypięte ikony,
/// a kursory wracały do systemowych.
///
/// Przeniesienie jest jednorazowe i nie niszczy źródeł: ustawienia paska kopiujemy,
/// katalog Kursorów przenosimy dopiero, gdy pod nową nazwą nic jeszcze nie ma.
/// Dzięki temu uruchomienie starego WinBara czy starych Kursorów nadal działa.
enum Migracja {
    /// Wersja w nazwie, bo pierwsze podejście przenosiło tylko domenę paska i gubiło
    /// ustawienia Kursorów — m.in. `finderWheelEnabled`, czyli koło menu wstawało
    /// wyłączone u kogoś, kto go używał. Zmiana nazwy powtarza przeniesienie raz.
    private static let znacznik = "zmigrowanoZWinBaraIKursorow2"

    /// Obie aplikacje miały własną domenę `UserDefaults`; nazwy kluczy nie kolidują,
    /// więc wystarczy zlać obie w domenę Varty.
    private static let stareDomeny = ["pl.mateusz.winbar", "pl.local.Kursory"]

    static func zRozdzielnychAplikacji() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: znacznik) else { return }
        d.set(true, forKey: znacznik)
        for domena in stareDomeny { przeniesDomene(domena) }
        przeniesDaneKursorow()
    }

    /// Czytamy całą domenę zamiast wypisywać nazwy kluczy — inaczej każdy nowy klucz
    /// trzeba by dopisywać i tutaj, a dokładnie na tym ta migracja już raz poległa.
    /// Istniejące wartości zostają nietknięte, więc powtórzenie niczego nie nadpisze.
    private static func przeniesDomene(_ nazwa: String) {
        let d = UserDefaults.standard
        guard let stare = d.persistentDomain(forName: nazwa), !stare.isEmpty else { return }
        var ile = 0
        for (klucz, wartosc) in stare where d.object(forKey: klucz) == nil {
            d.set(wartosc, forKey: klucz)
            ile += 1
        }
        NSLog("Varta: przeniesiono \(ile) ustawień z domeny \(nazwa)")
    }

    /// Kursory trzymały zestawy, kopie wybranych plików i dziennik koła
    /// w ~/Library/Application Support/Kursory — teraz nazywa się tak jak aplikacja.
    private static func przeniesDaneKursorow() {
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return }
        let stary = support.appendingPathComponent("Kursory", isDirectory: true)
        let nowy = support.appendingPathComponent(Kursory.nazwaKatalogu, isDirectory: true)
        guard fm.fileExists(atPath: stary.path), !fm.fileExists(atPath: nowy.path) else { return }
        do {
            try fm.moveItem(at: stary, to: nowy)
            NSLog("Varta: przeniesiono dane kursorów do \(nowy.path)")
        } catch {
            NSLog("Varta: nie udało się przenieść danych kursorów: \(error)")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var bar: NSPanel!
    /// Paski na pozostałych monitorach (opcja w ustawieniach). Główny zostaje osobno,
    /// bo tylko pod nim leży Dock i tylko jego dotyczy chowanie w pełnym ekranie.
    private var dodatkowe: [NSPanel] = []
    private var ekranyWatch: AnyCancellable?
    private var chowaSie = false
    private var pelnyEkran = false
    private var hotKey: HotKey?
    private var settingsWatch: AnyCancellable?
    private var dockWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Migracja.zRozdzielnychAplikacji()
        _ = AppModel.shared

        // Kursory i koło menu stawiają się w całości we własnych `init()`: wczytują
        // ustawienia, nakładają kursory i zakładają podgląd zdarzeń. W Kursorach robił
        // to `@StateObject` w scenie SwiftUI — tutaj wystarczy ich dotknąć, bo `static let`
        // inicjalizuje się leniwie przy pierwszym użyciu.
        _ = Kursory.store
        _ = Kursory.wheel
        PowitanieWindow.shared.pokazJesliPierwszyRaz()

        let p = makePanel(NSPanel.self, contentRect: .zero,
                          level: .statusBar,
                          behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle],
                          root: TaskbarView())
        p.hasShadow = false
        p.isMovable = false
        p.becomesKeyOnlyIfNeeded = true
        bar = p
        positionBar()
        p.orderFrontRegardless()

        StartMenu.shared.setup()
        Settings.shared.onHotKeyChange = { [weak self] in self?.installHotKey() }
        installHotKey()

        // @Published zgłasza zmianę przed zapisem wartości, stąd przeskok na następny obieg.
        settingsWatch = Settings.shared.$barHeight.sink { [weak self] _ in
            DispatchQueue.main.async { self?.positionBar() }
        }
        // Osobno i z opóźnieniem: przeskalowanie Docka to jego restart, a suwak
        // zgłasza zmianę co piksel.
        dockWatch = Settings.shared.$barHeight
            .debounce(for: .seconds(0.7), scheduler: RunLoop.main)
            .sink { if Settings.shared.zastepujeDock { Integracja.dopasujDock(wysokoscPaska: $0) } }

        NotificationCenter.default.addObserver(self, selector: #selector(positionBar),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
        ekranyWatch = Settings.shared.$allScreens.sink { [weak self] _ in
            DispatchQueue.main.async { self?.positionBar() }
        }

        // Wejście i wyjście z pełnego ekranu to w macOS przełączenie przestrzeni, ale samo
        // powiadomienie nie wystarcza: przychodzi na początku animacji, a okno zgłasza
        // `AXFullScreen` dopiero po jej zakończeniu. Stąd dodatkowe sprawdzenia po chwili.
        // Aktywacja aplikacji też bywa jedynym sygnałem, gdy przestrzeń formalnie się nie zmienia.
        let nc = NSWorkspace.shared.notificationCenter
        for nazwa in [NSWorkspace.activeSpaceDidChangeNotification,
                      NSWorkspace.didActivateApplicationNotification] {
            nc.addObserver(forName: nazwa, object: nil, queue: .main) { [weak self] _ in
                self?.sprawdzPelnyEkran(zOpoznieniami: true, zrodlo: nazwa.rawValue)
            }
        }
        // Po zablokowaniu ekranu, uśpieniu monitorów albo przełączeniu użytkownika okno
        // logowania zasłania wszystko, ekrany na chwilę znikają z `NSScreen.screens`,
        // a serwer okien potrafi zdjąć panel z ekranu. Żadne z tych zdarzeń nie zmienia
        // przestrzeni, więc bez osobnej obsługi pasek zostawał niewidoczny do restartu.
        for nazwa in [NSWorkspace.sessionDidBecomeActiveNotification,
                      NSWorkspace.screensDidWakeNotification,
                      NSWorkspace.didWakeNotification] {
            nc.addObserver(forName: nazwa, object: nil, queue: .main) { [weak self] _ in
                dziennikPaska.notice("zdarzenie systemowe: \(nazwa.rawValue, privacy: .public)")
                self?.przywrocPoPowrocie()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            dziennikPaska.notice("zdarzenie systemowe: ekran odblokowany")
            self?.przywrocPoPowrocie()
        }
        sprawdzPelnyEkran()

        // Strażnik: powiadomienia o przestrzeniach potrafią przyjść za wcześnie albo wcale
        // (np. wyjście z pełnego ekranu gestem, gdy animacja trwa dłużej niż nasze
        // sprawdzenia). Bez niego stan „pełny ekran" mógł utknąć i pasek zostawał schowany
        // na zwykłym pulpicie. Poza pełnym ekranem to jeden odczyt listy okien, bez AX.
        straznik = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.sprawdzPelnyEkran(wymus: true, zrodlo: "strażnik")
        }
    }
    private var straznik: Timer?

    /// Ekran logowania znika z animacją, a monitory budzą się po kolei, więc stan
    /// odświeżamy kilka razy i za każdym razem stosujemy go od nowa — nawet gdy
    /// „pełny ekran" się nie zmienił, bo panel mógł zostać zdjęty bez naszej wiedzy.
    private func przywrocPoPowrocie() {
        for po in [0.0, 0.5, 1.5, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + po) { [weak self] in
                self?.sprawdzPelnyEkran(wymus: true, zrodlo: "powrót z blokady")
            }
        }
    }

    /// Pasek chowa się pod aplikacją otwartą na pełnym ekranie — inaczej zasłaniałby jej
    /// dolny pas. Sprawdzenie woła AX, więc idzie kolejką w tle; przestrzenie przełączają
    /// się rzadko, a animacja przełączenia i tak trwa dłużej niż ten odczyt.
    private static let fsQueue = DispatchQueue(label: "pl.mateusz.varta.pelnyekran", qos: .userInitiated)

    private func sprawdzPelnyEkran(zOpoznieniami: Bool = false, wymus: Bool = false,
                                   zrodlo: String = "start") {
        if zOpoznieniami {
            // Animacja przejścia trwa około sekundy; sprawdzamy w jej trakcie i po niej.
            for po in [0.4, 1.2, 2.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + po) { [weak self] in
                    self?.sprawdzPelnyEkran(zrodlo: "\(zrodlo) +\(po)s")
                }
            }
        }
        Self.fsQueue.async {
            let odczyt = PelnyEkran.naBiezacejPrzestrzeni()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let teraz = odczyt else {
                    dziennikPaska.notice("[\(zrodlo, privacy: .public)] aplikacja nie odpowiada na AX — trzymam stan pelnyEkran=\(self.pelnyEkran)")
                    return
                }
                let zmiana = teraz != self.pelnyEkran
                guard wymus || zmiana else { return }
                self.pelnyEkran = teraz
                if teraz {
                    // Przy wymuszeniu bez zmiany nie chowamy wysuniętego paska spod kursora.
                    guard zmiana else { return }
                    dziennikPaska.notice("[\(zrodlo, privacy: .public)] wejście w pełny ekran — chowam pasek")
                    WindowPeek.shared.hide()      // podgląd nie ma już do czego przylegać
                    self.bar.orderOut(nil)
                    self.pilnujKrawedzi(true)
                } else {
                    let naMiejscu = self.bar.isVisible && self.bar.frame == self.ramkaPaska(barScreenFrame)
                    if zmiana {
                        dziennikPaska.notice("[\(zrodlo, privacy: .public)] wyjście z pełnego ekranu — pokazuję pasek")
                        self.pilnujKrawedzi(false)
                    } else if naMiejscu {
                        return
                    } else {
                        dziennikPaska.error("[\(zrodlo, privacy: .public)] pasek był niewidoczny poza pełnym ekranem (widoczny=\(self.bar.isVisible), ramka=\(NSStringFromRect(self.bar.frame), privacy: .public)) — przywracam")
                    }
                    self.chowaSie = false
                    self.positionBar()
                }
            }
        }
    }

    /// W pełnym ekranie pasek zachowuje się jak Dock: schowany, wysuwa się po dotknięciu
    /// kursorem dolnej krawędzi i chowa, gdy kursor odjedzie. To nie jest ozdobnik —
    /// macOS w pełnym ekranie i tak wysuwa wtedy prawdziwy Dock (ignoruje opóźnienie
    /// autoukrywania i nie da się tego wyłączyć), więc jedyny sposób, żeby go nie było
    /// widać, to zasłonić go własnym paskiem w tej samej chwili. Pasek reaguje od razu,
    /// Dock dopiero po dociśnięciu, więc zawsze jesteśmy pierwsi.
    ///
    /// Odpytywanie zamiast monitora zdarzeń: działa tylko w pełnym ekranie, kosztuje
    /// jeden odczyt pozycji kursora na 80 ms i nie wymaga żadnej zgody. Timer chodzi
    /// w domyślnym trybie pętli, więc stoi, gdy otwarte jest menu paska — i dobrze,
    /// bo pasek nie może wtedy zniknąć spod menu.
    private var krawedzTimer: Timer?
    private var kursorPozaOd: Date?
    private static let zwlokaChowania: TimeInterval = 1.5

    private func pilnujKrawedzi(_ wlacz: Bool) {
        krawedzTimer?.invalidate()
        krawedzTimer = nil
        kursorPozaOd = nil
        guard wlacz else { return }
        krawedzTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self, self.pelnyEkran else { return }
            let ekran = barScreenFrame
            let mysz = NSEvent.mouseLocation
            guard mysz.x >= ekran.minX, mysz.x <= ekran.maxX else { return }
            let odDolu = mysz.y - ekran.minY
            if !self.bar.isVisible || self.chowaSie {
                if Reguly.kursorPrzyKrawedzi(odDolu: odDolu) { self.wysunPasek() }
            } else if Reguly.kursorPozaPaskiem(odDolu: odDolu, wysokoscPaska: Config.barHeight),
                      !StartMenu.shared.widoczny, !WindowPeek.shared.widoczny {
                // Nie od razu: prawdziwy Dock pod spodem zwija się z własnym opóźnieniem,
                // więc pasek schowany natychmiast odsłaniałby go na chwilę. Czekamy, aż
                // kursor będzie poza paskiem nieprzerwanie dłużej, niż Dock potrzebuje.
                let teraz = Date()
                if let od = self.kursorPozaOd {
                    if teraz.timeIntervalSince(od) >= Self.zwlokaChowania {
                        self.schowajPasek()
                        self.kursorPozaOd = nil
                    }
                } else {
                    self.kursorPozaOd = teraz
                }
            } else {
                self.kursorPozaOd = nil       // kursor wrócił na pasek — licznik od nowa
            }
        }
    }

    private func installHotKey() {
        hotKey = nil                      // deinit zdejmuje poprzednią rejestrację
        guard let b = Settings.shared.hotKey.binding else { return }
        hotKey = HotKey(keyCode: b.code, modifiers: b.modifiers) { StartMenu.shared.toggle() }
    }

    private func ramkaPaska(_ ekran: NSRect) -> NSRect {
        NSRect(x: ekran.minX, y: ekran.minY, width: ekran.width, height: Config.barHeight)
    }

    /// Ustawia pasek na miejscu i — poza pełnym ekranem — pilnuje, żeby był na wierzchu.
    /// Bez ekranów (monitory uśpione, ekran blokady) nic nie robimy: ramka zerowej
    /// szerokości zostałaby w panelu i po przebudzeniu pasek byłby niewidoczny.
    @objc func positionBar() {
        let ekran = barScreenFrame
        guard ekran.width > 0, ekran.height > 0 else { return }
        bar.setFrame(ramkaPaska(ekran), display: true)
        if !pelnyEkran && !chowaSie { bar.orderFrontRegardless() }
        ustawDodatkowe()
    }

    /// Paski na pozostałych ekranach budujemy od nowa przy każdej zmianie układu
    /// monitorów albo ustawienia — to rzadkie zdarzenia, a śledzenie, który panel
    /// należał do którego ekranu, byłoby bardziej zawodne niż ich odtworzenie.
    private func ustawDodatkowe() {
        let glowny = barScreenFrame
        let inne = Settings.shared.allScreens
            ? NSScreen.screens.map(\.frame).filter { $0 != glowny } : []
        if inne.count != dodatkowe.count {
            dodatkowe.forEach { $0.orderOut(nil) }
            dodatkowe = inne.map { _ in
                let p = makePanel(NSPanel.self, contentRect: .zero, level: .statusBar,
                                  behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle],
                                  root: TaskbarView())
                p.hasShadow = false
                p.isMovable = false
                p.becomesKeyOnlyIfNeeded = true
                return p
            }
        }
        for (p, ekran) in zip(dodatkowe, inne) {
            p.setFrame(ramkaPaska(ekran), display: true)
            p.orderFrontRegardless()
        }
    }

    /// W pełnym ekranie pasek wjeżdża od dołu i zjeżdża z powrotem, zamiast pojawiać się
    /// i znikać skokowo — tak jak Dock, który zastępuje.
    private func wysunPasek() {
        let cel = ramkaPaska(barScreenFrame)
        chowaSie = false
        dziennikPaska.notice("krawędź: wysuwam pasek")
        bar.setFrame(cel.offsetBy(dx: 0, dy: -cel.height), display: false)
        bar.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bar.animator().setFrame(cel, display: true)
        }
    }

    private func schowajPasek() {
        guard !chowaSie else { return }
        chowaSie = true
        let cel = ramkaPaska(barScreenFrame)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            bar.animator().setFrame(cel.offsetBy(dx: 0, dy: -cel.height), display: true)
        }, completionHandler: { [weak self] in
            guard let self, self.chowaSie else { return }   // w międzyczasie znów wysunięty
            self.chowaSie = false
            // Tylko jeśli nadal jesteśmy w pełnym ekranie — po wyjściu pasek ma zostać.
            if self.pelnyEkran {
                dziennikPaska.notice("krawędź: kursor odjechał — pasek schowany (pełny ekran)")
                self.bar.orderOut(nil)
            } else { self.positionBar() }
        })
    }
}

@main
struct VartaMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Bez ikony w Docku i bez przełącznika Cmd+Tab: Varta zastępuje Dock,
        // więc pokazywanie się w nim byłoby bez sensu. Do ustawień prowadzi menu Start.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
