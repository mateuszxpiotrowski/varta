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
        // Rozmiar sprzed Varty zapamiętujemy raz — przy kolejnych włączeniach w Docku
        // siedzi już nasz, pomniejszony.
        let skrypt = """
            if ! defaults read pl.mateusz.varta dockTilesizePrzed >/dev/null 2>&1; then
              defaults write pl.mateusz.varta dockTilesizePrzed -int "$(defaults read com.apple.dock tilesize 2>/dev/null || echo 48)"
            fi
            defaults write com.apple.dock orientation -string bottom
            defaults write com.apple.dock autohide -bool false
            defaults delete com.apple.dock autohide-delay 2>/dev/null
            defaults write com.apple.dock autohide-time-modifier -float 0
            defaults write com.apple.dock tilesize -int \(tile)
            defaults write com.apple.dock magnification -bool false
            defaults write com.apple.dock no-bouncing -bool true
            defaults write com.apple.dock launchanim -bool false
            defaults write NSGlobalDomain _HIHideMenuBar -bool true
            killall Dock
            if defaults read com.knollsoft.Rectangle screenEdgeGapBottom >/dev/null 2>&1; then
              defaults delete com.knollsoft.Rectangle screenEdgeGapBottom
              if pgrep -x Rectangle >/dev/null; then killall Rectangle; sleep 1; open -a Rectangle; fi
            fi
            """
        Power.run("/bin/sh", ["-c", skrypt])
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
        nagrywanie = CGPreflightScreenCaptureAccess()
        sprawdzFindera(pytaj: false)
        Self.queue.async { [weak self] in
            let stan: Stan = WyszukiwaniePlikow.maDostep().map { $0 ? .jest : .brak } ?? .nieznany
            let pelny = WyszukiwaniePlikow.maPelnyDostep()
            let restart = (stan == .jest && !WyszukiwaniePlikow.dostepPrzyStarcie)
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

struct ZgodyView: View {
    @StateObject private var zgody = Zgody()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            wiersz("Dostępność", jest: zgody.dostepnosc,
                   opis: "Menu aktywnej aplikacji, wybór konkretnego okna, koło menu w Finderze, "
                       + "plakietki na ikonach i chowanie paska w pełnym ekranie.",
                   przycisk: "Nadaj zgodę…") { zgody.poprosODostepnosc() }
            wiersz("Nagrywanie ekranu", jest: zgody.nagrywanie,
                   opis: "Miniatury i prawdziwe tytuły okien w podglądzie. Po nadaniu zgody "
                       + "macOS wymaga ponownego uruchomienia Varty.",
                   przycisk: "Nadaj zgodę…") { zgody.poprosONagrywanie() }
            wiersz("Automatyzacja: Finder", jest: zgody.finder == .jest,
                   opis: "Koło menu w oknach folderów (pytanie Findera o bieżący folder) "
                       + "i opróżnianie Kosza z paska. Na pulpicie koło działa bez niej.",
                   przycisk: zgody.finder == .brak ? "Otwórz ustawienia…" : "Zapytaj…") {
                if zgody.finder == .brak {
                    openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_Automation")
                } else {
                    zgody.poprosOFindera()
                }
            }
            wiersz("Pełny dostęp do dysku (zalecane)", jest: zgody.pelnyDostep,
                   opis: "Jeden przełącznik na wszystkie foldery: Dokumenty, Biurko, Pobrane, "
                       + "iCloud Drive, dyski zewnętrzne i sieciowe — wyszukiwanie w menu Start "
                       + "znajdzie wtedy wszystko. Włącz Vartę na liście, która się otworzy.",
                   przycisk: "Otwórz ustawienia…") {
                openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles")
            }
            wiersz("Pliki i foldery (Dokumenty, Biurko, Pobrane)",
                   jest: zgody.foldery == .jest || zgody.pelnyDostep,
                   opis: "Wyszukiwanie plików w menu Start i ostatnie pobrane na pasku. "
                       + "Bez zgody Spotlight nie pokazuje Varcie plików z tych folderów.",
                   przycisk: zgody.foldery == .brak ? "Otwórz ustawienia…" : "Zapytaj…") {
                if zgody.foldery == .brak {
                    openSettings("com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders")
                } else {
                    WyszukiwaniePlikow.poprosODostep()
                }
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

    private func wiersz(_ nazwa: String, jest: Bool, opis: String,
                        przycisk: String, akcja: @escaping () -> Void) -> some View {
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
                Text("Nadana").font(.system(size: 11.5)).foregroundStyle(.secondary)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Witaj w Varcie").font(.system(size: 22, weight: .bold))
                Text("Pasek zadań, menu Start, własne kursory i koło menu w Finderze. "
                   + "Żeby wszystko działało, Varta potrzebuje trzech zgód i jednej decyzji.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            GroupBox("Zgody") { ZgodyView().padding(8) }

            GroupBox("Zastąpienie Docka") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Varta zastępuje Dock i pasek menu macOS", isOn: $settings.zastepujeDock)
                    Text("Dock zostaje schowany pod paskiem i rezerwuje dla niego miejsce, więc "
                       + "okna innych aplikacji kończą się nad paskiem. Da się to cofnąć jednym "
                       + "przełącznikiem w ustawieniach.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
            }

            HStack {
                Text("Menu Start: ikona siatki na pasku albo \(settings.hotKey.label).")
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
