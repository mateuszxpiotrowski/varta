import AppKit
import SwiftUI
import ApplicationServices

// MARK: - Integracja z systemem (Dock, pasek menu)

/// Wszystko, co Varta zmienia w ustawieniach macOS, żeby zastąpić Dock — i jak to cofa.
/// Wcześniej robiły to skrypty powłoki obok aplikacji; teraz aplikacja zakłada i zdejmuje
/// to sama, z przełącznika w ustawieniach i z ekranu powitalnego.
///
/// macOS nie daje aplikacjom API do zajęcia krawędzi ekranu — wolno to tylko Dockowi.
/// Dlatego Dock zostaje włączony na stałe, wysoki dokładnie jak pasek i schowany POD nim
/// (pasek wisi warstwę wyżej). System i wszystkie aplikacje widzą wtedy dół ekranu jako
/// zajęty: maksymalizacja i kafelkowanie kończą się nad paskiem.
enum Integracja {
    static func wlacz(wysokoscPaska: Double) {
        let tile = Reguly.rozmiarDocka(dlaPaska: wysokoscPaska)
        // Schowany całkiem: autoukrywanie, a opóźnienie tak długie, że Dock nie wysuwa się
        // nigdy (poza pełnym ekranem, gdzie macOS je ignoruje — tam zasłania go pasek).
        // Miejsca dla paska pilnuje wtedy Varta, więc Rectangle'owi nic nie zmieniamy.
        let ukryty = Settings.shared.ukryjDock
        let autoukrywanie = ukryty
            ? "defaults write com.apple.dock autohide -bool true\n    defaults write com.apple.dock autohide-delay -float 1000"
            : "defaults write com.apple.dock autohide -bool false\n    defaults delete com.apple.dock autohide-delay 2>/dev/null"
        let rectangle = ukryty ? "" : """
            if defaults read com.knollsoft.Rectangle screenEdgeGapBottom >/dev/null 2>&1; then
              defaults delete com.knollsoft.Rectangle screenEdgeGapBottom
              if pgrep -x Rectangle >/dev/null; then killall Rectangle; sleep 1; open -a Rectangle; fi
            fi
            """
        // Rozmiar sprzed Varty zapamiętujemy raz — przy kolejnych włączeniach w Docku
        // siedzi już nasz, pomniejszony.
        let skrypt = """
            if ! defaults read pl.mateusz.varta dockTilesizePrzed >/dev/null 2>&1; then
              defaults write pl.mateusz.varta dockTilesizePrzed -int "$(defaults read com.apple.dock tilesize 2>/dev/null || echo 48)"
            fi
            defaults write com.apple.dock orientation -string bottom
            \(autoukrywanie)
            defaults write com.apple.dock autohide-time-modifier -float 0
            defaults write com.apple.dock tilesize -int \(tile)
            defaults write com.apple.dock magnification -bool false
            defaults write com.apple.dock no-bouncing -bool true
            defaults write com.apple.dock launchanim -bool false
            defaults write NSGlobalDomain _HIHideMenuBar -bool true
            killall Dock
            \(rectangle)
            """
        Power.run("/bin/sh", ["-c", skrypt])
    }

    /// Przy starcie: Dock ma być schowany albo leżeć pod paskiem tak, jak mówi ustawienie
    /// (zmienione w starszej wersji, ręcznie albo przez ⌥⌘D, które przełącza autoukrywanie).
    static func zgodnijDock(wysokoscPaska: Double) {
        guard Settings.shared.zastepujeDock else { return }
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let ukryty = dock?.bool(forKey: "autohide") == true
        guard ukryty != Settings.shared.ukryjDock else { return }
        dziennikPaska.notice("Dock: autoukrywanie \(ukryty) zamiast \(Settings.shared.ukryjDock) — stosuję ustawienie")
        wlacz(wysokoscPaska: wysokoscPaska)
    }

    static func wylacz(then done: (() -> Void)? = nil) {
        let skrypt = """
            T=$(defaults read pl.mateusz.varta dockTilesizePrzed 2>/dev/null)
            [ -n "$T" ] && defaults write com.apple.dock tilesize -int "$T"
            defaults delete com.apple.dock autohide-delay 2>/dev/null
            defaults delete com.apple.dock autohide-time-modifier 2>/dev/null
            defaults delete com.apple.dock no-bouncing 2>/dev/null
            defaults delete com.apple.dock launchanim 2>/dev/null
            defaults delete com.apple.dock magnification 2>/dev/null
            defaults write com.apple.dock autohide -bool false
            defaults delete pl.mateusz.varta dockTilesizePrzed 2>/dev/null
            defaults write NSGlobalDomain _HIHideMenuBar -bool false
            killall Dock
            """
        Power.run("/bin/sh", ["-c", skrypt], then: done)
    }

    /// Po zmianie wysokości paska Dock trzeba przeskalować — inaczej okna kończyłyby się
    /// nad albo pod krawędzią paska. Dock czyta rozmiar tylko przy starcie, stąd `killall`.
    static func dopasujDock(wysokoscPaska: Double) {
        let tile = Reguly.rozmiarDocka(dlaPaska: wysokoscPaska)
        guard UserDefaults(suiteName: "com.apple.dock")?.integer(forKey: "tilesize") != tile else { return }
        Power.run("/bin/sh", ["-c", "defaults write com.apple.dock tilesize -int \(tile) && killall Dock"])
    }
}

// MARK: - Zgody

/// Stan trzech zgód, których potrzebuje Varta. Jedno miejsce dla zakładki w ustawieniach
/// i dla ekranu powitalnego. Zgody zapadają w Ustawieniach systemowych, poza aplikacją,
/// więc stan odświeżamy co chwilę, dopóki widok jest na ekranie.
final class Zgody: ObservableObject {
    enum Stan { case jest, brak, nieznany }

    @Published private(set) var dostepnosc = false
    @Published private(set) var nagrywanie = false
    @Published private(set) var finder: Stan = .nieznany
    @Published private(set) var foldery: Stan = .nieznany
    @Published private(set) var pelnyDostep = false
    /// Zgoda na pliki zmieniła się od startu — Spotlight zobaczy ją dopiero po restarcie.
    @Published private(set) var trzebaRestartu = false
    /// Wydarzenia z aplikacji Kalendarz w kalendarzu pod zegarem.
    @Published private(set) var kalendarze: KalendarzApple.Dostep = .nieZapytano
    @Published private(set) var kontakty: KalendarzApple.Dostep = .nieZapytano
    /// Reguła sudo „Nie usypiaj" po zamknięciu klapy.
    @Published private(set) var administrator = false

    private var timer: Timer?
    private static let queue = DispatchQueue(label: "pl.mateusz.varta.zgody", qos: .utility)

    func start() {
        odswiez()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.odswiez() }
    }

    func stop() { timer?.invalidate(); timer = nil }

    func odswiez() {
        dostepnosc = AXIsProcessTrusted()
        PilnowanieDolu.shared.odswiez()       // zgoda na Dostępność mogła właśnie przyjść
        nagrywanie = CGPreflightScreenCaptureAccess()
        if kalendarze != KalendarzApple.dostep { kalendarze = KalendarzApple.dostep }
        let k = NieprzeczytaneWiadomosci.dostepDoKontaktow
        if kontakty != k { kontakty = k }
        NieUsypiaj.shared.odswiezZgode()
        if administrator != NieUsypiaj.shared.zgoda { administrator = NieUsypiaj.shared.zgoda }
        sprawdzFindera(pytaj: false)
        Self.queue.async { [weak self] in
            let stan: Stan = WyszukiwaniePlikow.maDostep().map { $0 ? .jest : .brak } ?? .nieznany
            let pelny = WyszukiwaniePlikow.maPelnyDostep()
            let restart = (stan == .jest && WyszukiwaniePlikow.dostepPrzyStarcie == false)
                || (pelny && !WyszukiwaniePlikow.pelnyDostepPrzyStarcie)
            DispatchQueue.main.async {
                guard let self else { return }
                if self.foldery != stan { self.foldery = stan }
                if self.pelnyDostep != pelny { self.pelnyDostep = pelny }
                if self.trzebaRestartu != restart { self.trzebaRestartu = restart }
            }
        }
    }

    func poprosODostepnosc() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        openSettings(AXMenuMirror.accessibilityPane)
    }

    func poprosONagrywanie() {
        CGRequestScreenCaptureAccess()
        openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture")
    }

    func poprosOFindera() { sprawdzFindera(pytaj: true) }

    /// Cofa zgodę systemową Varty: `tccutil reset` — macOS zapomina decyzję, a gdy Varta
    /// znowu będzie jej potrzebować, zapyta od nowa. Gdy się nie uda, otwiera właściwy panel
    /// Ustawień systemowych, gdzie Vartę odznacza się ręcznie.
    func cofnij(_ nazwa: String, uslugi: [String], panel: String, skutki: String) {
        let a = NSAlert()
        a.messageText = "Cofnąć zgodę „\(nazwa)”?"
        a.informativeText = "Przestanie działać: " + skutki.prefix(1).lowercased() + skutki.dropFirst()
            + "\n\nmacOS zapomni decyzję; gdy Varta znowu będzie potrzebować tej zgody, zapyta od nowa."
        a.addButton(withTitle: "Cofnij zgodę")
        a.addButton(withTitle: "Anuluj")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let id = Bundle.main.bundleIdentifier ?? "pl.mateusz.varta"
        Self.queue.async { [weak self] in
            let ok = uslugi.allSatisfy { Self.tccutil(["reset", $0, id]) }
            DispatchQueue.main.async {
                if !ok { openSettings(panel) }
                self?.odswiez()
            }
        }
    }

    private static func tccutil(_ argumenty: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = argumenty
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Pytanie o Automatyzację potrafi czekać na odpowiedź użytkownika, więc w tle.
    private func sprawdzFindera(pytaj: Bool) {
        Self.queue.async { [weak self] in
            var cel = AEAddressDesc()
            let id = "com.apple.finder"
            let st: OSStatus = id.withCString { ptr in
                AECreateDesc(typeApplicationBundleID, ptr, strlen(ptr), &cel)
                defer { AEDisposeDesc(&cel) }
                return AEDeterminePermissionToAutomateTarget(&cel, typeWildCard, typeWildCard, pytaj)
            }
            let stan: Stan = st == noErr ? .jest : (st == OSStatus(errAEEventNotPermitted) ? .brak : .nieznany)
            DispatchQueue.main.async { self?.finder = stan }
        }
    }
}

/// Zgody z opisem, do czego służą: nadane mają „Cofnij…", brakujące — przycisk do nadania.
/// `pelna` — także zgody funkcji dodatkowych (Kalendarze, Kontakty, administrator); ekran powitalny
/// pokazuje tylko podstawowe.
struct ZgodyView: View {
    var pelna = true
    @StateObject private var zgody = Zgody()

    private static let panel = "com.apple.settings.PrivacySecurity.extension?"
    private static let opisDostepnosci = "Menu aktywnej aplikacji, wybór konkretnego okna, koło menu w Finderze, "
        + "plakietki na ikonach i chowanie paska w pełnym ekranie."
    private static let opisNagrywania = "Miniatury i prawdziwe tytuły okien w podglądzie. Po nadaniu zgody "
        + "macOS wymaga ponownego uruchomienia Varty."
    private static let opisFindera = "Koło menu w oknach folderów (pytanie Findera o bieżący folder) "
        + "i opróżnianie Kosza z paska. Na pulpicie koło działa bez niej."
    private static let opisDysku = "Jeden przełącznik na wszystkie foldery: Dokumenty, Biurko, Pobrane, "
        + "iCloud Drive, dyski zewnętrzne i sieciowe — wyszukiwanie w menu Start "
        + "znajdzie wtedy wszystko. Także rozmowy z nieprzeczytanymi w podglądzie Wiadomości. "
        + "Włącz Vartę na liście, która się otworzy."
    private static let opisFolderow = "Wyszukiwanie plików w menu Start i ostatnie pobrane na pasku. "
        + "Bez zgody Spotlight nie pokazuje Varcie plików z tych folderów."
    private static let opisKalendarzy = "Wydarzenia z aplikacji Kalendarz w kalendarzu pod zegarem: kropki "
        + "pod dniami i lista po najechaniu. Varta tylko je odczytuje."
    private static let opisKontaktow = "Imiona i zdjęcia przy nieprzeczytanych rozmowach w podglądzie "
        + "Wiadomości. Bez zgody — numery i adresy. Varta tylko je odczytuje."
    private static let opisAdministratora = "„Nie usypiaj” także po zamknięciu klapy: reguła sudo, która pozwala "
        + "Varcie wyłącznie wyłączać i przywracać usypianie Maca. Nadanie i cofnięcie — za hasłem administratora."

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            wiersz("Dostępność", jest: zgody.dostepnosc, opis: Self.opisDostepnosci,
                   przycisk: "Nadaj zgodę…", akcja: { zgody.poprosODostepnosc() },
                   cofnij: { zgody.cofnij("Dostępność", uslugi: ["Accessibility"], panel: AXMenuMirror.accessibilityPane,
                                          skutki: Self.opisDostepnosci) })
            wiersz("Nagrywanie ekranu", jest: zgody.nagrywanie, opis: Self.opisNagrywania,
                   przycisk: "Nadaj zgodę…", akcja: { zgody.poprosONagrywanie() },
                   cofnij: { zgody.cofnij("Nagrywanie ekranu", uslugi: ["ScreenCapture"], panel: Self.panel + "Privacy_ScreenCapture",
                                          skutki: "Miniatury i prawdziwe tytuły okien w podglądzie.") })
            wiersz("Automatyzacja: Finder", jest: zgody.finder == .jest, opis: Self.opisFindera,
                   przycisk: zgody.finder == .brak ? "Otwórz Ustawienia systemowe…" : "Nadaj zgodę…",
                   akcja: {
                       if zgody.finder == .brak { openSettings(Self.panel + "Privacy_Automation") } else { zgody.poprosOFindera() }
                   },
                   cofnij: { zgody.cofnij("Automatyzacja", uslugi: ["AppleEvents"], panel: Self.panel + "Privacy_Automation",
                                          skutki: "Koło menu w oknach folderów i opróżnianie Kosza z paska. "
                                              + "Cofa też sterowanie innymi aplikacjami (System Events — blokada ekranu "
                                              + "i zasilanie, Kalendarz — otwieranie dnia).") })
            wiersz("Pełny dostęp do dysku (zalecane)", jest: zgody.pelnyDostep, opis: Self.opisDysku,
                   przycisk: "Otwórz Ustawienia systemowe…", akcja: { openSettings(Self.panel + "Privacy_AllFiles") },
                   cofnij: { zgody.cofnij("Pełny dostęp do dysku", uslugi: ["SystemPolicyAllFiles"], panel: Self.panel + "Privacy_AllFiles",
                                          skutki: "Wyszukiwanie we wszystkich folderach, dyskach zewnętrznych i sieciowych, "
                                              + "nieprzeczytane rozmowy w podglądzie Wiadomości.") })
            wiersz("Pliki i foldery (Dokumenty, Biurko, Pobrane)",
                   jest: zgody.foldery == .jest || zgody.pelnyDostep, opis: Self.opisFolderow,
                   przycisk: zgody.foldery == .brak ? "Otwórz Ustawienia systemowe…" : "Nadaj zgodę…",
                   akcja: {
                       if zgody.foldery == .brak {
                           openSettings(Self.panel + "Privacy_FilesAndFolders")
                       } else {
                           WyszukiwaniePlikow.poprosODostep()
                       }
                   },
                   // Przy pełnym dostępie do dysku foldery są nadane przez niego — cofa się tamto.
                   cofnij: zgody.pelnyDostep ? nil : {
                       zgody.cofnij("Pliki i foldery",
                                    uslugi: ["SystemPolicyDocumentsFolder", "SystemPolicyDesktopFolder", "SystemPolicyDownloadsFolder"],
                                    panel: Self.panel + "Privacy_FilesAndFolders", skutki: Self.opisFolderow)
                   })
            if pelna {
                wiersz("Kalendarze", jest: zgody.kalendarze == .jest, opis: Self.opisKalendarzy,
                       przycisk: zgody.kalendarze == .brak ? "Otwórz Ustawienia systemowe…" : "Nadaj zgodę…",
                       akcja: {
                           if zgody.kalendarze == .brak {
                               openSettings(KalendarzApple.panelZgody)
                           } else {
                               KalendarzApple.shared.poprosODostep { _ in zgody.odswiez() }
                           }
                       },
                       cofnij: { zgody.cofnij("Kalendarze", uslugi: ["Calendar"], panel: KalendarzApple.panelZgody,
                                              skutki: "Wydarzenia z aplikacji Kalendarz w kalendarzu pod zegarem.") })
                wiersz("Kontakty", jest: zgody.kontakty == .jest, opis: Self.opisKontaktow,
                       przycisk: zgody.kontakty == .brak ? "Otwórz Ustawienia systemowe…" : "Nadaj zgodę…",
                       akcja: {
                           if zgody.kontakty == .brak {
                               openSettings(NieprzeczytaneWiadomosci.panelKontaktow)
                           } else {
                               NieprzeczytaneWiadomosci.shared.poprosOKontakty { zgody.odswiez() }
                           }
                       },
                       cofnij: { zgody.cofnij("Kontakty", uslugi: ["AddressBook"], panel: NieprzeczytaneWiadomosci.panelKontaktow,
                                              skutki: "Imiona i zdjęcia przy rozmowach w podglądzie Wiadomości.") })
                wiersz("Administrator: „Nie usypiaj” po zamknięciu klapy", jest: zgody.administrator,
                       opis: Self.opisAdministratora,
                       przycisk: "Nadaj zgodę…", akcja: { NieUsypiaj.shared.ustawTrybKlapy(true) },
                       cofnij: { NieUsypiaj.shared.cofnijZgode() })
            }
            if zgody.trzebaRestartu {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(Color.accentColor)
                        .font(.system(size: 16)).frame(width: 22)
                    Text("Nowa zgoda na pliki zadziała w wyszukiwaniu po ponownym uruchomieniu Varty.")
                        .font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Uruchom Vartę ponownie") { Power.uruchomPonownie() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .onAppear { zgody.start() }
        .onDisappear { zgody.stop() }
    }

    private func wiersz(_ nazwa: String, jest: Bool, opis: String, przycisk: String,
                        akcja: @escaping () -> Void, cofnij: (() -> Void)? = nil) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: jest ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(jest ? Color.green : Color.orange)
                .font(.system(size: 16))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(nazwa).font(.system(size: 13, weight: .semibold))
                Text(opis).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if jest {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Nadana").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    if let cofnij { Button("Cofnij…", action: cofnij).controlSize(.small) }
                }
            } else {
                Button(przycisk, action: akcja)
            }
        }
    }
}

// MARK: - Pierwsze uruchomienie

struct PowitanieView: View {
    @ObservedObject private var settings = Settings.shared
    let zamknij: () -> Void

    /// „ikona siatki na pasku, ⌘Spacja albo ⌥Spacja" — według bieżących ustawień.
    private var jakOtworzycStart: String {
        var sposoby = ["ikona siatki na pasku"]
        if settings.zamiastSpotlight { sposoby.append("⌘Spacja") }
        if settings.hotKey != .off { sposoby.append(settings.hotKey.label) }
        guard let ostatni = sposoby.last, sposoby.count > 1 else { return sposoby[0] }
        return sposoby.dropLast().joined(separator: ", ") + " albo " + ostatni
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Witaj w Varcie").font(.system(size: 22, weight: .bold))
                Text("Pasek zadań, menu Start, własne kursory i koło menu w Finderze. "
                   + "Żeby wszystko działało, Varta potrzebuje kilku zgód macOS i jednej decyzji.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            GroupBox("Zgody") { ZgodyView(pelna: false).padding(8) }

            GroupBox("Zastąpienie Docka") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Varta zastępuje Dock i pasek menu macOS", isOn: $settings.zastepujeDock)
                    Text(Settings.opisZastapieniaDocka
                       + " Da się to cofnąć jednym przełącznikiem w ustawieniach.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
            }

            HStack {
                Text("Menu Start: \(jakOtworzycStart).")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                Spacer()
                Button("Gotowe", action: zamknij).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}

final class PowitanieWindow {
    static let shared = PowitanieWindow()
    private var window: NSWindow?
    private static let klucz = "powitaniePokazane"

    /// Raz, przy pierwszym uruchomieniu. Potem to samo jest w ustawieniach.
    func pokazJesliPierwszyRaz() {
        guard !UserDefaults.standard.bool(forKey: Self.klucz) else { return }
        UserDefaults.standard.set(true, forKey: Self.klucz)
        show()
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.title = "Varta"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: PowitanieView { [weak w] in w?.close() })
            w.setContentSize(w.contentView?.fittingSize ?? NSSize(width: 560, height: 520))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
