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
    /// Pasek głównego ekranu — pod nim leży Dock, który zastępuje.
    private var glowny: PasekEkranu!
    /// Paski na pozostałych monitorach (opcja w ustawieniach). Każdy monitor ma własne
    /// przestrzenie, więc i własny stan „pełny ekran": aplikacja na pełnym ekranie na
    /// drugim monitorze chowa tylko jego pasek.
    private var dodatkowe: [PasekEkranu] = []
    private var wszystkie: [PasekEkranu] { [glowny] + dodatkowe }
    private var ekranyWatch: AnyCancellable?
    private var spotlightWatch: AnyCancellable?
    private var hotKey: HotKey?
    private var settingsWatch: AnyCancellable?
    private var dockWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Migracja.zRozdzielnychAplikacji()
        zamykajNaSygnal()
        _ = AppModel.shared

        // Kursory i koło menu stawiają się w całości we własnych `init()`: wczytują
        // ustawienia, nakładają kursory i zakładają podgląd zdarzeń. W Kursorach robił
        // to `@StateObject` w scenie SwiftUI — tutaj wystarczy ich dotknąć, bo `static let`
        // inicjalizuje się leniwie przy pierwszym użyciu.
        _ = Kursory.store
        _ = Kursory.wheel
        PowitanieWindow.shared.pokazJesliPierwszyRaz()

        glowny = PasekEkranu(ekran: barScreenFrame, nazwa: "główny")
        positionBar()
        Integracja.zgodnijDock(wysokoscPaska: Settings.shared.barHeight)
        PilnowanieDolu.shared.odswiez()

        StartMenu.shared.setup()
        Settings.shared.onHotKeyChange = { [weak self] in
            // Kolejność ma znaczenie: stary skrót menu Start schodzi, rozmieszczanie zwalnia
            // nową kombinację, jeśli trzymał ją któryś układ (teraz to konflikt z menu Start),
            // i dopiero wtedy menu Start ją bierze. Odwrotnie rejestracja menu Start padała
            // na zajętej kombinacji, a układ i tak ją oddawał — nie działał żaden z dwóch.
            self?.hotKey = nil
            Rozmieszczanie.shared.zarejestruj()
            self?.installHotKey()
        }
        installHotKey()
        // Przełącznik przed rozmieszczaniem: ⌘Tab należy do niego, nawet gdyby któryś
        // układ miał zapisany ten sam skrót (rozmieszczanie i tak go pomija — `konflikt`).
        PrzelacznikOkien.shared.zarejestruj()
        Rozmieszczanie.shared.zarejestruj()
        ReturnWFinderze.shared.start()
        NieUsypiaj.shared.posprzatajPoPoprzednim()
        if Settings.shared.szukajPlikow { WyszukiwaniePlikow.shared.odswiezOstatnie() }
        // W tle: sprawdzenie czyta Dokumenty, Biurko i Pobrane, a gdy macOS zapomniał zgodę
        // (przebudowa z podpisem ad hoc, `tccutil reset`), każde czytanie czeka na odpowiedź
        // w oknie zgody — na głównym wątku pasek stał zamrożony, dopóki ktoś nie kliknął.
        DispatchQueue.global(qos: .utility).async {
            let dostep = WyszukiwaniePlikow.maDostep() == true
            DispatchQueue.main.async { WyszukiwaniePlikow.dostepPrzyStarcie = dostep }
        }
        WyszukiwaniePlikow.pelnyDostepPrzyStarcie = WyszukiwaniePlikow.maPelnyDostep()
        WyszukiwaniePlikow.poNowejZgodzie = { Power.uruchomPonownie() }
        if Settings.shared.szukajPlikow && !UserDefaults.standard.bool(forKey: WyszukiwaniePlikow.kluczZapytano) {
            // Chwilę po starcie, żeby okno zgody nie zderzyło się z ekranem powitalnym.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { WyszukiwaniePlikow.poprosODostep() }
        }
        // Przy starcie i po każdej zmianie przełączników (pierwsza wartość przychodzi od razu).
        spotlightWatch = Settings.shared.$zamiastSpotlight
            .combineLatest(Settings.shared.$klawiszSpotlight)
            .sink { _ in
                DispatchQueue.main.async {
                    // Jak przy skrócie menu Start: najpierw zwalniamy, potem rozmieszczanie
                    // przelicza konflikty z ⌘Spacją i F18, na końcu Varta je bierze.
                    ZamiastSpotlight.przywroc()
                    Rozmieszczanie.shared.zarejestruj()
                    ZamiastSpotlight.zastosuj()
                }
            }

        // @Published zgłasza zmianę przed zapisem wartości, stąd przeskok na następny obieg.
        settingsWatch = Settings.shared.$barHeight.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.positionBar()
                PilnowanieDolu.shared.sprawdzWszystkie()
            }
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
                if nazwa == NSWorkspace.activeSpaceDidChangeNotification {
                    self?.wszystkie.forEach { $0.nowaPrzestrzen() }
                }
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

    /// Spotlight wraca do systemu przy każdym zamknięciu — także przez „Przywróć paski
    /// macOS i zakończ".
    func applicationWillTerminate(_ notification: Notification) {
        ZamiastSpotlight.przywroc()
        PrzelacznikOkien.shared.przywroc()          // systemowe ⌘Tab wraca
        NieUsypiaj.shared.przywrocPrzyZamknieciu()  // usypianie po zamknięciu klapy wraca
    }

    /// `kill`, wylogowanie przez launchd, przebudowa przez `make` — SIGTERM domyślnie
    /// kończy proces od razu, bez `applicationWillTerminate`, i Spotlight zostawałby
    /// wyłączony do wylogowania. Zamieniamy go na zwykłe zamknięcie aplikacji.
    private var sygnalTerm: DispatchSourceSignal?

    private func zamykajNaSygnal() {
        signal(SIGTERM, SIG_IGN)
        let zrodlo = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        zrodlo.setEventHandler { NSApp.terminate(nil) }
        zrodlo.resume()
        sygnalTerm = zrodlo
    }

    /// Ekran logowania znika z animacją, a monitory budzą się po kolei, więc stan
    /// odświeżamy kilka razy i za każdym razem stosujemy go od nowa — nawet gdy
    /// „pełny ekran" się nie zmienił, bo panel mógł zostać zdjęty bez naszej wiedzy.
    private func przywrocPoPowrocie() {
        // Odstępy między próbami narosłe w czasie blokady (panel „wystawiony", ale nierysowany
        // przy wygaszonych ekranach) nie mogą wstrzymać tych czterech sprawdzeń.
        wszystkie.forEach { $0.nowaPrzestrzen() }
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
        // Blokada albo uśpiony monitor: na ekranie jest tylko okno logowania, więc każdy odczyt
        // byłby fałszywy — „wyjście" z pełnego ekranu, w którym nadal jesteśmy, i pasek
        // „wystawiony, ale nierysowany". Po powrocie sprawdza `przywrocPoPowrocie` i strażnik.
        guard !EkranNiedostepny.teraz else { return }
        if zOpoznieniami {
            // Animacja przejścia trwa około sekundy; sprawdzamy w jej trakcie i po niej.
            // Dwa ostatnie sprawdzenia wymuszone: sprawdzają też, czy pasek naprawdę jest na
            // bieżącym biurku, a nie tylko czy zmienił się stan pełnego ekranu.
            for po in [0.4, 1.2, 2.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + po) { [weak self] in
                    self?.sprawdzPelnyEkran(wymus: po > 1, zrodlo: "\(zrodlo) +\(po)s")
                }
            }
        }
        // Ekrany przeliczamy tutaj: NSScreen tylko z głównego wątku.
        let paski = wszystkie
        let h = barScreenFrame.height
        let ekrany = paski.map { Reguly.ramkaCG($0.ekran, wysokoscGlownego: h) }
        let zwykle = paski.map { PrywatneAPI.biurkoPelnoekranowe(ekran: $0.ekran) == false }
        Self.fsQueue.async { [weak self] in
            let odczyty = PelnyEkran.naEkranach(ekrany, zwykleBiurko: zwykle)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var dopytaj = false
                for (pasek, wynik) in zip(paski, odczyty) {
                    // Odczyt mógł powstać jeszcze w pełnym ekranie, a my jesteśmy już na
                    // zwykłym biurku — spóźniony nie może schować paska z powrotem.
                    let odczyt = wynik != false && PrywatneAPI.biurkoPelnoekranowe(ekran: pasek.ekran) == false
                        ? false : wynik
                    // Pasek mógł zostać w międzyczasie zastąpiony (zmiana monitorów) —
                    // odłączonego nie wolno z powrotem wyciągać na ekran.
                    guard self.wszystkie.contains(where: { $0 === pasek }) else { continue }
                    if pasek.wyjscieNiepewne(odczyt) { dopytaj = true; continue }
                    pasek.zastosuj(odczyt, wymus: wymus, zrodlo: zrodlo)
                }
                if dopytaj {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Reguly.zwlokaWyjscia) { [weak self] in
                        self?.sprawdzPelnyEkran(wymus: true, zrodlo: "\(zrodlo), ponownie")
                    }
                }
                self.pilnujKrawedzi(self.wszystkie.contains { $0.pelnyEkran })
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
    /// Odpytywanie zamiast monitora zdarzeń: działa tylko, gdy któryś ekran jest w pełnym
    /// ekranie, kosztuje jeden odczyt pozycji kursora na 80 ms i nie wymaga żadnej zgody.
    /// Timer chodzi w domyślnym trybie pętli, więc stoi, gdy otwarte jest menu paska —
    /// i dobrze, bo pasek nie może wtedy zniknąć spod menu.
    private var krawedzTimer: Timer?

    private func pilnujKrawedzi(_ wlacz: Bool) {
        guard wlacz != (krawedzTimer != nil) else { return }
        krawedzTimer?.invalidate()
        krawedzTimer = nil
        guard wlacz else { return }
        krawedzTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self else { return }
            let mysz = NSEvent.mouseLocation
            let menuOtwarte = StartMenu.shared.widoczny || WindowPeek.shared.widoczny
            self.wszystkie.forEach { $0.krokKrawedzi(mysz: mysz, menuOtwarte: menuOtwarte) }
            self.wykryjWyjscie()
        }
    }

    /// Powiadomienie o zmianie biurka po nagłym zamknięciu aplikacji na pełnym ekranie
    /// przychodzi 0,4–0,5 s po fakcie, a czasem wcale. Serwer okien wie od razu.
    private func wykryjWyjscie() {
        let wyszly = wszystkie.filter {
            $0.pelnyEkran && PrywatneAPI.biurkoPelnoekranowe(ekran: $0.ekran) == false
        }
        guard !wyszly.isEmpty, !EkranNiedostepny.teraz else { return }
        wyszly.forEach { $0.zastosuj(false, wymus: false, zrodlo: "rodzaj biurka") }
        pilnujKrawedzi(wszystkie.contains { $0.pelnyEkran })
    }

    private func installHotKey() {
        hotKey = nil                      // deinit zdejmuje poprzednią rejestrację
        guard let b = Settings.shared.hotKey.binding else { return }
        hotKey = HotKey(keyCode: b.code, modifiers: b.modifiers) { StartMenu.shared.toggle() }
    }

    /// Ustawia paski na miejscu i — poza pełnym ekranem — pilnuje, żeby były na wierzchu.
    /// Bez ekranów (monitory uśpione, ekran blokady) nic nie robimy: ramka zerowej
    /// szerokości zostałaby w panelu i po przebudzeniu pasek byłby niewidoczny.
    @objc func positionBar() {
        let ekran = barScreenFrame
        guard ekran.width > 0, ekran.height > 0 else { return }
        _ = ekranyCG                      // odświeża kopię ekranów dla wątków w tle
        glowny.ekran = ekran
        glowny.ustaw()
        ustawDodatkowe()
    }

    /// Paski na pozostałych ekranach budujemy od nowa, gdy zmieni się liczba monitorów
    /// albo ustawienie — to rzadkie zdarzenia, a śledzenie, który panel należał do
    /// którego ekranu, byłoby bardziej zawodne niż ich odtworzenie. Nowe paski startują
    /// jako „nie pełny ekran"; od razu sprawdzamy, czy to prawda.
    private func ustawDodatkowe() {
        let glownyEkran = barScreenFrame
        let inne = Settings.shared.allScreens
            ? NSScreen.screens.map(\.frame).filter { $0 != glownyEkran } : []
        if inne.count != dodatkowe.count {
            dodatkowe.forEach { $0.panel.orderOut(nil) }
            dodatkowe = inne.enumerated().map { i, e in PasekEkranu(ekran: e, nazwa: "ekran \(i + 2)") }
            if !dodatkowe.isEmpty {
                DispatchQueue.main.async { [weak self] in self?.sprawdzPelnyEkran(zrodlo: "nowe paski") }
            }
        }
        for (pasek, ekran) in zip(dodatkowe, inne) {
            pasek.ekran = ekran
            pasek.ustaw()
        }
    }
}

/// Jeden pasek na jednym ekranie: panel, ekran, na którym stoi, i stan pełnego ekranu
/// na tym ekranie (schowany, wysuwany od dolnej krawędzi). Główny i dodatkowe działają
/// tak samo — wcześniej chował się tylko główny, a pasek na drugim monitorze zasłaniał
/// dół aplikacji otwartej tam na pełnym ekranie.
final class PasekEkranu {
    private(set) var panel: NSPanel
    /// Ramka ekranu we współrzędnych AppKitu.
    var ekran: NSRect
    /// Do dziennika: „główny", „ekran 2"…
    let nazwa: String
    private(set) var pelnyEkran = false
    private var chowaSie = false
    private var kursorPozaOd: Date?
    private static let zwlokaChowania: TimeInterval = 1.5
    /// Od kiedy pasek poza pełnym ekranem nie jest rysowany — patrz `zastosuj`.
    private var niewidocznyOd: Date?
    /// Ponowne wystawienia z rzędu, po których pasek dalej nie był rysowany, i chwila
    /// ostatniego — kolejne idą coraz rzadziej (`Reguly.przerwaPrzedProba`).
    private var nieudanePonowienia = 0
    private var ostatniePonowienie: Date?

    /// Zmiana biurka: stan z poprzedniego nic nie mówi o bieżącym — próby od nowa.
    ///
    /// Pasek wysunięty od krawędzi w pełnym ekranie zostaje przypisany do biurka tamtej
    /// aplikacji. Po przejściu na inne biurko AppKit dalej uważa go za wystawiony, więc
    /// `orderFront` nic nie zmienia, a serwer okien go nie rysuje — wracał dopiero ze
    /// strażnikiem, po 1–60 s. Między dwiema aplikacjami na pełnym ekranie było gorzej:
    /// „widoczny" pasek nie wysuwał się na nowej, bo krawędź uważała go za wysunięty.
    /// Dlatego zdejmujemy go od razu, a `zastosuj` wystawia go na nowym biurku od zera.
    func nowaPrzestrzen() {
        nieudanePonowienia = 0
        ostatniePonowienie = nil
        niewidocznyOd = nil
        if pelnyEkran && panel.isVisible {
            dziennikPaska.notice("\(self.nazwa, privacy: .public): zmiana biurka z wysuniętym paskiem — zdejmuję go z poprzedniego")
            panel.orderOut(nil)
            panel.alphaValue = 1
            chowaSie = false
            kursorPozaOd = nil
        }
        // Po przejściu sprawdzamy od razu, czy pasek, który ma być widoczny, naprawdę jest
        // rysowany — bez sekundy zwłoki, jaką daje sobie strażnik.
        dopilnujRysowania()
    }

    /// Pierwsze dwa sprawdzenia naprawiają przypisanie do biurka, trzecie — daje nowe okno.
    /// Nowa seria unieważnia poprzednią: o jednym wyjściu dowiadujemy się z kilku źródeł,
    /// a okno wolno wymienić tylko raz.
    private func dopilnujRysowania() {
        seriaSprawdzen += 1
        for (po, proba) in [(0.25, 0), (0.6, 0), (1.4, 1)] {
            dopilnujRysowania(po: po, proba: proba, seria: seriaSprawdzen)
        }
    }
    private var seriaSprawdzen = 0

    private func dopilnujRysowania(po opoznienie: Double, proba: Int, seria: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + opoznienie) { [weak self] in
            guard let self, seria == self.seriaSprawdzen, !self.pelnyEkran, !self.chowaSie, self.panel.isVisible,
                  !self.rysowanyNaEkranie, !EkranNiedostepny.teraz else { return }
            self.napraw(proba: proba, zrodlo: "po zmianie biurka +\(opoznienie)s")
        }
    }

    /// Przywraca pasek, który jest wystawiony, ale nierysowany — patrz `Reguly.naprawaPaska`.
    private func napraw(proba: Int, zrodlo: String) {
        let id = CGWindowID(panel.windowNumber)
        let naBiurku = PrywatneAPI.naBiezacymBiurku(id, ekran: ekran)
        let krok = Reguly.naprawaPaska(rysowany: rysowanyNaEkranie, naBiezacymBiurku: naBiurku, proba: proba)
        guard krok != .nic else { return }
        dziennikPaska.notice("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): pasek nierysowany, na bieżącym biurku=\(naBiurku.map { "\($0)" } ?? "?", privacy: .public) — \("\(krok)", privacy: .public)")
        switch krok {
        case .nic: break
        case .dodajDoBiurka: break             // zrobi to `ustaw`
        case .wystawOdNowa: panel.orderOut(nil)
        case .noweOkno: wymienOkno()
        }
        ustaw()
    }

    /// Nowe okno z tą samą zawartością: widok przechodzi bez utraty stanu, a serwer okien
    /// przypisuje okno do biurek od zera.
    private func wymienOkno() {
        let stary = panel
        let zawartosc = stary.contentView
        stary.contentView = nil
        stary.orderOut(nil)
        panel = Self.noweOkno(EmptyView())
        panel.contentView = zawartosc
        stary.close()
    }

    init(ekran: NSRect, nazwa: String) {
        self.ekran = ekran
        self.nazwa = nazwa
        panel = Self.noweOkno(TaskbarView())
    }

    private static func noweOkno<V: View>(_ widok: V) -> NSPanel {
        let p = makePanel(NSPanel.self, contentRect: .zero, level: .statusBar,
                          behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle],
                          root: widok)
        p.hasShadow = false
        p.isMovable = false
        p.becomesKeyOnlyIfNeeded = true
        p.isReleasedWhenClosed = false
        return p
    }

    private var ramka: NSRect {
        NSRect(x: ekran.minX, y: ekran.minY, width: ekran.width, height: Config.barHeight)
    }

    /// Czy serwer okien naprawdę rysuje pasek na bieżącym biurku. `isVisible` z AppKitu
    /// mówi tylko, że okno jest wystawione: po przejściu z aplikacji na pełnym ekranie na
    /// zwykłe biurko pasek bywał „widoczny" dla AppKitu, a na ekranie go nie było —
    /// strażnik uznawał wtedy, że wszystko gra, i pasek nie wracał.
    private var rysowanyNaEkranie: Bool {
        panel.isVisible && WindowList.naEkranie(CGWindowID(panel.windowNumber)) == true
    }

    func ustaw() {
        guard ekran.width > 0, ekran.height > 0 else { return }
        panel.setFrame(ramka, display: true)
        if !pelnyEkran && !chowaSie {
            // Przy „Ogranicz ruch" pasek w pełnym ekranie znika przez przezroczystość —
            // poza nim musi być zawsze w pełni widoczny.
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            przypnijDoBiurka()
        }
    }

    /// Wystawienie paska nie gwarantuje, że trafi on na bieżące biurko: po pełnym ekranie
    /// serwer okien potrafi zostawić go tylko na biurku tamtej aplikacji.
    private func przypnijDoBiurka() {
        let id = CGWindowID(panel.windowNumber)
        guard PrywatneAPI.naBiezacymBiurku(id, ekran: ekran) == false else { return }
        dziennikPaska.notice("\(self.nazwa, privacy: .public): pasek został na innym biurku — dopisuję go do bieżącego")
        PrywatneAPI.dodajDoBiezacegoBiurka(id, ekran: ekran)
    }

    /// Od kiedy odczyty mówią „nie pełny ekran", choć biurko jest pełnoekranowe.
    private var watpliweOd: Date?

    /// Przejście między dwiema aplikacjami na pełnym ekranie: w trakcie animacji okno ma
    /// jeszcze inną ramkę, odczyt mówi „nie pełny ekran" i pasek wyskakiwał na ułamek sekundy.
    /// Rozstrzyga rodzaj biurka. Zwykłe — wychodzimy od razu, bez żadnej zwłoki; pełnoekranowe
    /// — dopiero gdy odczyt się powtórzy (np. Split View, gdzie pasek ma być widoczny).
    func wyjscieNiepewne(_ odczyt: Bool?) -> Bool {
        guard pelnyEkran, odczyt == false, PrywatneAPI.biurkoPelnoekranowe(ekran: ekran) == true else {
            watpliweOd = nil
            return false
        }
        let teraz = Date()
        let od = watpliweOd ?? teraz
        watpliweOd = od
        return !Reguly.wyjsciePotwierdzone(po: teraz.timeIntervalSince(od))
    }

    /// Wynik sprawdzenia pełnego ekranu dla tego ekranu. `nil` — aplikacja nie
    /// odpowiedziała, trzymamy dotychczasowy stan. `wymus` — strażnik i powrót
    /// z blokady: stan stosujemy od nowa, nawet gdy się nie zmienił.
    func zastosuj(_ odczyt: Bool?, wymus: Bool, zrodlo: String) {
        guard let teraz = odczyt else {
            dziennikPaska.notice("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): aplikacja nie odpowiada na AX — trzymam stan pelnyEkran=\(self.pelnyEkran)")
            return
        }
        let zmiana = teraz != pelnyEkran
        guard wymus || zmiana else { return }
        pelnyEkran = teraz
        if teraz {
            // Przy wymuszeniu bez zmiany nie chowamy wysuniętego paska spod kursora.
            guard zmiana else { return }
            dziennikPaska.notice("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): wejście w pełny ekran — chowam pasek")
            WindowPeek.shared.hide()      // podgląd nie ma już do czego przylegać
            panel.orderOut(nil)
            kursorPozaOd = nil
        } else {
            let wystawiony = panel.isVisible
            let rysowany = rysowanyNaEkranie
            let naMiejscu = rysowany && panel.frame == ramka
            if zmiana {
                dziennikPaska.notice("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): wyjście z pełnego ekranu — pokazuję pasek")
                // Wystawiony, a nierysowany — wciąż przypisany do biurka pełnego ekranu
                // (gdy powiadomienie o zmianie biurka nie przyszło). Samo `orderFront` nic
                // by nie dało.
                if wystawiony && !rysowany { panel.orderOut(nil) }
                dopilnujRysowania()
            } else if naMiejscu {
                niewidocznyOd = nil
                nieudanePonowienia = 0
                ostatniePonowienie = nil
                return
            } else if wystawiony && !rysowany {
                // Wystawiony, a nierysowany: chwilę po przełączeniu biurek okno bywa jeszcze
                // w drodze — działamy dopiero, gdy trwa to dłużej niż sekundę.
                let teraz = Date()
                guard let od = niewidocznyOd else { niewidocznyOd = teraz; return }
                guard teraz.timeIntervalSince(od) >= 1 else { return }
                // Gdy ponowne wystawienie nie pomaga (biurko z nierozpoznanym pełnym ekranem),
                // próbujemy coraz rzadziej i do dziennika piszemy tylko pierwszą próbę —
                // wcześniej co 4 s przez cały film na pełnym ekranie.
                if let t = ostatniePonowienie,
                   teraz.timeIntervalSince(t) < Reguly.przerwaPrzedProba(nieudane: nieudanePonowienia) { return }
                if nieudanePonowienia == 0 {
                    dziennikPaska.error("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): pasek wystawiony, ale nierysowany poza pełnym ekranem (ramka=\(NSStringFromRect(self.panel.frame), privacy: .public)) — wystawiam od nowa")
                } else {
                    dziennikPaska.debug("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): pasek dalej nierysowany — próba \(self.nieudanePonowienia + 1)")
                }
                let proba = nieudanePonowienia
                ostatniePonowienie = teraz
                nieudanePonowienia += 1
                niewidocznyOd = nil
                chowaSie = false
                kursorPozaOd = nil
                napraw(proba: proba, zrodlo: zrodlo)
                return
            } else {
                // Zdjęty z ekranu (blokada, uśpienie) albo w złym miejscu — wraca od razu;
                // tu nie ma żadnej przeprowadzki między biurkami, na którą trzeba czekać.
                dziennikPaska.notice("[\(zrodlo, privacy: .public)] \(self.nazwa, privacy: .public): pasek \(wystawiony ? "w złym miejscu" : "zdjęty z ekranu", privacy: .public) (ramka=\(NSStringFromRect(self.panel.frame), privacy: .public)) — wystawiam od nowa")
            }
            niewidocznyOd = nil
            chowaSie = false
            kursorPozaOd = nil
            ustaw()
        }
    }

    /// Jeden krok pilnowania dolnej krawędzi (co 80 ms), tylko w pełnym ekranie.
    func krokKrawedzi(mysz: NSPoint, menuOtwarte: Bool) {
        guard pelnyEkran else { return }
        let naEkranie = mysz.x >= ekran.minX && mysz.x <= ekran.maxX
            && mysz.y >= ekran.minY && mysz.y <= ekran.maxY
        let odDolu = mysz.y - ekran.minY
        if !panel.isVisible || chowaSie {
            if naEkranie && Reguly.kursorPrzyKrawedzi(odDolu: odDolu) { wysun() }
        } else if !naEkranie || Reguly.kursorPozaPaskiem(odDolu: odDolu, wysokoscPaska: Config.barHeight),
                  !menuOtwarte {
            // Nie od razu: prawdziwy Dock pod spodem zwija się z własnym opóźnieniem,
            // więc pasek schowany natychmiast odsłaniałby go na chwilę. Czekamy, aż
            // kursor będzie poza paskiem nieprzerwanie dłużej, niż Dock potrzebuje.
            let teraz = Date()
            if let od = kursorPozaOd {
                if teraz.timeIntervalSince(od) >= Self.zwlokaChowania {
                    schowaj()
                    kursorPozaOd = nil
                }
            } else {
                kursorPozaOd = teraz
            }
        } else {
            kursorPozaOd = nil       // kursor wrócił na pasek — licznik od nowa
        }
    }

    /// W pełnym ekranie pasek wjeżdża od dołu i zjeżdża z powrotem, zamiast pojawiać się
    /// i znikać skokowo — tak jak Dock, który zastępuje.
    private func wysun() {
        let cel = ramka
        chowaSie = false
        dziennikPaska.notice("krawędź (\(self.nazwa, privacy: .public)): wysuwam pasek")
        // „Ogranicz ruch": pasek nie wjeżdża, tylko się pojawia (przenikanie).
        let bezRuchu = OgraniczonyRuch.wlaczony
        panel.setFrame(bezRuchu ? cel : cel.offsetBy(dx: 0, dy: -cel.height), display: false)
        if bezRuchu { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        przypnijDoBiurka()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = bezRuchu ? 0.12 : 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            if bezRuchu { panel.animator().alphaValue = 1 } else { panel.animator().setFrame(cel, display: true) }
        }
    }

    private func schowaj() {
        guard !chowaSie else { return }
        chowaSie = true
        let cel = ramka
        let bezRuchu = OgraniczonyRuch.wlaczony
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = bezRuchu ? 0.12 : 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            if bezRuchu {
                panel.animator().alphaValue = 0
            } else {
                panel.animator().setFrame(cel.offsetBy(dx: 0, dy: -cel.height), display: true)
            }
        }, completionHandler: { [weak self] in
            // Przezroczystość wraca zawsze — inaczej pasek po wyjściu z pełnego ekranu
            // zostałby niewidoczny.
            self?.panel.alphaValue = 1
            guard let self, self.chowaSie else { return }   // w międzyczasie znów wysunięty
            self.chowaSie = false
            // Tylko jeśli nadal jest pełny ekran — po wyjściu pasek ma zostać.
            if self.pelnyEkran {
                dziennikPaska.notice("krawędź (\(self.nazwa, privacy: .public)): kursor odjechał — pasek schowany")
                self.panel.orderOut(nil)
            } else { self.ustaw() }
        })
    }
}

// Narzędzie do animacji w dokumentacji (Narzedzia/Pokaz) ma własny punkt wejścia.
#if !POKAZ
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
#endif
