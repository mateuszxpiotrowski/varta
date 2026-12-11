// Varta — jeden dolny pasek dla macOS (13+)
// Menu Start, przypinanie aplikacji, uruchomione aplikacje, menu aktywnej aplikacji,
// zasobnik (sieć / dźwięk / bateria), zegar, "Pokaż pulpit".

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

// MARK: - Konfiguracja

/// Ustawienia wyglądu trzymane w UserDefaults. Wcześniej były stałymi w kodzie, więc
/// zmiana wysokości paska albo skrótu wymagała przebudowy — a każda przebudowa to nowy
/// podpis aplikacji i kolejne pytanie macOS o Dostępność.
final class Settings: ObservableObject {
    static let shared = Settings()

    @Published var barHeight: Double       { didSet { write() } }
    @Published var startWidth: Double      { didSet { write() } }
    @Published var startColumns: Int       { didSet { write() } }
    @Published var listColumns: Int        { didSet { write() } }
    @Published var startSymbol: String     { didSet { write() } }
    @Published var showDesktopButton: Bool { didSet { write() } }
    @Published var windowPeek: Bool        { didSet { write() } }
    @Published var windowThumbs: Bool      { didSet { write() } }
    /// Rozmowy z nieprzeczytanymi jako kółeczka w podglądzie Wiadomości (RozmowyPodglad.swift).
    @Published var rozmowyWPodgladzie: Bool { didSet { write(); NieprzeczytaneWiadomosci.shared.odswiez() } }
    @Published var showTrash: Bool         { didSet { write() } }
    @Published var showDownloads: Bool     { didSet { write() } }
    @Published var showPower: Bool         { didSet { write() } }
    /// Tabletka „Nie usypiaj" w zasobniku (NieUsypiaj.swift). Schowana — przestaje działać,
    /// bo nie byłoby czym jej wyłączyć.
    @Published var showNieUsypiaj: Bool    { didSet { write(); if !showNieUsypiaj { NieUsypiaj.shared.wylacz() } } }
    /// Ikony zasobnika schowane pod strzałką ˄ (`IkonaZasobnika.rawValue`).
    @Published var schowaneWZasobniku: [String] { didSet { write() } }
    /// Przy „Nie usypiaj" ekran gaśnie jak zwykle — nie śpi tylko sam Mac.
    @Published var nieUsypiajEkranGasnie: Bool { didSet { write(); NieUsypiaj.shared.zmienionoEkran() } }
    /// „Nie usypiaj" także po zamknięciu klapy (zgoda administratora — `NieUsypiaj.ustawTrybKlapy`).
    @Published var nieUsypiajKlapa: Bool   { didSet { write() } }
    /// Wydarzenia z aplikacji Kalendarz w kalendarzu pod zegarem (Wydarzenia.swift).
    @Published var wydarzeniaWKalendarzu: Bool { didSet { write() } }
    /// Kalendarze pominięte pod zegarem; `nil` — domyślnie: wszystkie poza kalendarzami świąt.
    @Published var pominieteKalendarze: [String]? { didSet { write() } }
    /// Ikona znikająca z paska rozsypuje się w pył (Rozsypanie.swift).
    @Published var animacjaZnikania: Bool  { didSet { write() } }
    /// Dopóki użytkownik sam nie wybierze: animacja jest, chyba że w systemie włączone jest
    /// „Ogranicz ruch".
    private static var domyslnieAnimacjaZnikania: Bool { !OgraniczonyRuch.wlaczony }
    /// Skrót przełącznika okien z miniaturami (Przelacznik.swift).
    @Published var przelacznikOkien: SkrotPrzelacznika {
        didSet {
            write()
            // Najpierw zwalniamy stare skróty przełącznika, potem rozmieszczanie przelicza
            // konflikty (mógł się zwolnić albo zająć skrót któregoś układu), na końcu
            // przełącznik bierze nowe.
            PrzelacznikOkien.shared.przywroc()
            Rozmieszczanie.shared.zarejestruj()
            PrzelacznikOkien.shared.zarejestruj()
        }
    }
    /// ⌘Spacja (i ⌥⌘Spacja) otwiera wyszukiwanie Varty zamiast Spotlight.
    @Published var zamiastSpotlight: Bool  { didSet { write() } }
    /// Klawisz Spotlight (F4 z lupą) otwiera wyszukiwanie Varty.
    @Published var klawiszSpotlight: Bool  { didSet { write() } }
    /// Wyszukiwanie w menu Start obejmuje pliki i foldery (najpierw ostatnio otwierane).
    @Published var szukajPlikow: Bool      { didSet { write() } }
    @Published var allScreens: Bool        { didSet { write() } }
    @Published var hotKey: HotKeyChoice    { didSet { write(); onHotKeyChange?() } }

    /// Ustawia AppDelegate — skrót trzeba przerejestrować w Carbonie.
    var onHotKeyChange: (() -> Void)?

    static let symbols = ["circle.grid.3x3.fill", "square.grid.2x2.fill", "rectangle.3.group.fill",
                          "command", "sparkle", "apple.logo"]

    private init() {
        let d = UserDefaults.standard
        barHeight = Self.clamp(d.object(forKey: "barHeight") as? Double ?? 48, 36, 72)
        startWidth = Self.clamp(d.object(forKey: "startWidth") as? Double ?? 720, 560, 1000)
        startColumns = Self.clampInt(d.object(forKey: "startColumns") as? Int ?? 6, 3, 9)
        listColumns = Self.clampInt(d.object(forKey: "listColumns") as? Int ?? 2, 1, 3)
        startSymbol = d.string(forKey: "startSymbol") ?? Self.symbols[0]
        showDesktopButton = d.object(forKey: "showDesktopButton") as? Bool ?? true
        windowPeek = d.object(forKey: "windowPeek") as? Bool ?? true
        windowThumbs = d.object(forKey: "windowThumbs") as? Bool ?? true
        rozmowyWPodgladzie = d.object(forKey: "rozmowyWPodgladzie") as? Bool ?? true
        showTrash = d.object(forKey: "showTrash") as? Bool ?? true
        showDownloads = d.object(forKey: "showDownloads") as? Bool ?? true
        showPower = d.object(forKey: "showPower") as? Bool ?? true
        showNieUsypiaj = d.object(forKey: "showNieUsypiaj") as? Bool ?? true
        schowaneWZasobniku = d.stringArray(forKey: "schowaneWZasobniku") ?? []
        nieUsypiajEkranGasnie = d.bool(forKey: "nieUsypiajEkranGasnie")
        nieUsypiajKlapa = d.object(forKey: "nieUsypiajKlapa") as? Bool ?? true
        wydarzeniaWKalendarzu = d.object(forKey: "wydarzeniaWKalendarzu") as? Bool ?? true
        pominieteKalendarze = d.stringArray(forKey: "pominieteKalendarze")
        animacjaZnikania = d.object(forKey: "animacjaZnikania") as? Bool ?? Self.domyslnieAnimacjaZnikania
        // Wcześniej przełącznik tak/nie na ⌥Tab; wyłączony zostaje wyłączony.
        przelacznikOkien = SkrotPrzelacznika(rawValue: d.string(forKey: "przelacznikSkrot") ?? "")
            ?? ((d.object(forKey: "przelacznikOkien") as? Bool) == false ? .wylaczony : .command)
        zamiastSpotlight = d.object(forKey: "zamiastSpotlight") as? Bool ?? true
        klawiszSpotlight = d.object(forKey: "klawiszSpotlight") as? Bool ?? true
        szukajPlikow = d.object(forKey: "szukajPlikow") as? Bool ?? true
        allScreens = d.bool(forKey: "allScreens")
        zastepujeDock = d.bool(forKey: "dockJakoRezerwacja")
        ukryjDock = d.object(forKey: "dockSchowanyCalkiem") as? Bool ?? true
        hotKey = HotKeyChoice(rawValue: d.string(forKey: "hotKey") ?? "") ?? .optionSpace
    }

    // Wartości z defaults mogą być dowolne (edycja z terminala, starsza wersja),
    // a pasek wysoki na 4000 px nie da się już naprawić z interfejsu.
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
    private static func clampInt(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }

    private func write() {
        let d = UserDefaults.standard
        d.set(barHeight, forKey: "barHeight")
        d.set(startWidth, forKey: "startWidth")
        d.set(startColumns, forKey: "startColumns")
        d.set(listColumns, forKey: "listColumns")
        d.set(startSymbol, forKey: "startSymbol")
        d.set(showDesktopButton, forKey: "showDesktopButton")
        d.set(windowPeek, forKey: "windowPeek")
        d.set(windowThumbs, forKey: "windowThumbs")
        d.set(rozmowyWPodgladzie, forKey: "rozmowyWPodgladzie")
        d.set(showTrash, forKey: "showTrash")
        d.set(showDownloads, forKey: "showDownloads")
        d.set(showPower, forKey: "showPower")
        d.set(showNieUsypiaj, forKey: "showNieUsypiaj")
        d.set(schowaneWZasobniku, forKey: "schowaneWZasobniku")
        d.set(nieUsypiajEkranGasnie, forKey: "nieUsypiajEkranGasnie")
        d.set(nieUsypiajKlapa, forKey: "nieUsypiajKlapa")
        d.set(wydarzeniaWKalendarzu, forKey: "wydarzeniaWKalendarzu")
        d.set(pominieteKalendarze, forKey: "pominieteKalendarze")   // nil usuwa klucz
        d.set(animacjaZnikania, forKey: "animacjaZnikania")
        d.set(przelacznikOkien.rawValue, forKey: "przelacznikSkrot")
        d.set(zamiastSpotlight, forKey: "zamiastSpotlight")
        d.set(klawiszSpotlight, forKey: "klawiszSpotlight")
        d.set(szukajPlikow, forKey: "szukajPlikow")
        d.set(allScreens, forKey: "allScreens")
        d.set(hotKey.rawValue, forKey: "hotKey")
    }

    /// Czy Varta zastępuje Dock: Dock leży wtedy schowany pod paskiem i rezerwuje mu
    /// miejsce (patrz `Integracja`). Przełącznik od razu zakłada albo cofa zmiany w systemie.
    @Published var zastepujeDock: Bool {
        didSet {
            guard zastepujeDock != oldValue else { return }
            UserDefaults.standard.set(zastepujeDock, forKey: "dockJakoRezerwacja")
            if zastepujeDock { Integracja.wlacz(wysokoscPaska: barHeight) } else { Integracja.wylacz() }
            PilnowanieDolu.shared.odswiez()
        }
    }

    /// Dock schowany na stałe (autoukrywanie z bardzo długim opóźnieniem) zamiast leżeć
    /// pod paskiem: nie prześwituje, a okien pilnuje Varta (PilnowanieDolu.swift).
    /// Wyłączone — Dock jak dotąd rezerwuje miejsce, leżąc pod paskiem.
    @Published var ukryjDock: Bool {
        didSet {
            guard ukryjDock != oldValue else { return }
            UserDefaults.standard.set(ukryjDock, forKey: "dockSchowanyCalkiem")
            if zastepujeDock { Integracja.wlacz(wysokoscPaska: barHeight) }
            PilnowanieDolu.shared.odswiez()
        }
    }

    /// Każdy przycisk paska ma jego pełną wysokość — podświetlenie po najechaniu
    /// wypełnia całe pole, od górnej do dolnej krawędzi paska.
    var buttonHeight: CGFloat { CGFloat(barHeight) }

    /// Jeden opis zastąpienia Docka — w ustawieniach i na ekranie powitalnym.
    static let opisZastapieniaDocka = "Okna innych aplikacji kończą się nad paskiem: rezerwuje dla niego "
        + "miejsce Dock leżący pod paskiem albo — gdy Dock jest schowany całkiem — sama Varta."

    func reset() {
        barHeight = 48
        startWidth = 720
        startColumns = 6
        listColumns = 2
        startSymbol = Self.symbols[0]
        showDesktopButton = true
        windowPeek = true
        windowThumbs = true
        rozmowyWPodgladzie = true
        showTrash = true
        showDownloads = true
        showPower = true
        showNieUsypiaj = true
        schowaneWZasobniku = []
        nieUsypiajEkranGasnie = false
        nieUsypiajKlapa = true
        wydarzeniaWKalendarzu = true
        pominieteKalendarze = nil
        animacjaZnikania = Self.domyslnieAnimacjaZnikania
        przelacznikOkien = .command
        zamiastSpotlight = true
        klawiszSpotlight = true
        szukajPlikow = true
        allScreens = false
        hotKey = .optionSpace
    }
}

/// Skrót przełącznika okien. ⌘Tab zastępuje systemowy przełącznik aplikacji.
enum SkrotPrzelacznika: String, CaseIterable, Identifiable {
    case command, option, wylaczony
    var id: String { rawValue }
    var etykieta: String {
        switch self {
        case .command: return "⌘Tab (zamiast systemowego)"
        case .option: return "⌥Tab"
        case .wylaczony: return "Wyłączony"
        }
    }

    /// Skróty zajęte przez przełącznik na cały czas działania: Tab i ⇧Tab z wybranym
    /// klawiszem. Rozmieszczanie okien ich nie bierze (`Rozmieszczanie.konflikt`).
    var skroty: [Skrot] {
        let m: Int
        switch self {
        case .command: m = cmdKey
        case .option: m = optionKey
        case .wylaczony: return []
        }
        return [Skrot(kVK_Tab, m), Skrot(kVK_Tab, m | shiftKey)]
    }
}

/// Gotowe kombinacje zamiast łapania klawiszy: ⌘Spacja należy do Spotlighta, a własny
/// rejestrator skrótów to osobny moduł — tu wystarczy kilka bezpiecznych opcji.
enum HotKeyChoice: String, CaseIterable, Identifiable {
    case optionSpace, controlSpace, controlOptionSpace, optionA, off

    var id: String { rawValue }

    var label: String {
        switch self {
        case .optionSpace: return "⌥Spacja"
        case .controlSpace: return "⌃Spacja"
        case .controlOptionSpace: return "⌃⌥Spacja"
        case .optionA: return "⌥A"
        case .off: return "bez skrótu"
        }
    }

    /// nil = skrót wyłączony
    var binding: (code: UInt32, modifiers: UInt32)? {
        switch self {
        case .optionSpace: return (UInt32(kVK_Space), UInt32(optionKey))
        case .controlSpace: return (UInt32(kVK_Space), UInt32(controlKey))
        case .controlOptionSpace: return (UInt32(kVK_Space), UInt32(controlKey | optionKey))
        case .optionA: return (UInt32(kVK_ANSI_A), UInt32(optionKey))
        case .off: return nil
        }
    }
}

enum Config {
    // Wygląd siedzi w `Settings` (menu Start → ikona koła zębatego). Tutaj tylko dojście
    // dla kodu spoza widoków, który nie obserwuje zmian.
    static var barHeight: CGFloat { CGFloat(Settings.shared.barHeight) }
    static var startColumns: Int { Settings.shared.startColumns }
    static var startSymbol: String { Settings.shared.startSymbol }

    /// Wysokość dobierana do ekranu: na małym menu nie wyjdzie poza krawędź,
    /// na dużym widać od razu początek listy A–Z pod przypiętymi i skrótami.
    /// Rozmiar menu Start na danym ekranie. Przy kilku monitorach menu otwiera się
    /// na tym z kursorem, a mniejszy ekran nie może dostać wysokości liczonej z głównego —
    /// górna część menu wystawałaby poza ekran.
    static func startSize(na ekran: NSRect) -> NSSize {
        let dostepne = ekran.height - barHeight - 90
        let wysokosc = min(860, max(520, dostepne), ekran.height - barHeight - 20)
        return NSSize(width: min(CGFloat(Settings.shared.startWidth), ekran.width - 40),
                      height: max(200, wysokosc))
    }

    // Ścieżki/identyfikatory systemowe powtarzane w kilku miejscach
    static let finderPath = "/System/Library/CoreServices/Finder.app"
    static let finderBundleID = "com.apple.finder"
    static let systemSettingsPath = "/System/Applications/System Settings.app"
}

/// Ekran główny = ten, którego układ współrzędnych zaczyna się w (0,0).
/// `NSScreen.main` to ekran z fokusem klawiatury, więc zmienia się w trakcie pracy
/// i nie nadaje się na stałe miejsce dla paska.
var barScreenFrame: NSRect {
    let ekrany = NSScreen.screens
    let glowny = ekrany.first { $0.frame.origin == .zero } ?? ekrany.first
    return glowny?.frame ?? .zero
}

/// Wszystkie ekrany we współrzędnych CGWindowList — do porównań z ramkami okien.
/// Tylko z głównego wątku (NSScreen).
var ekranyCG: [CGRect] {
    let h = barScreenFrame.height
    let wynik = NSScreen.screens.map { Reguly.ramkaCG($0.frame, wysokoscGlownego: h) }
    ekranyBlokada.lock(); _ekranyCGzTla = wynik; ekranyBlokada.unlock()
    return wynik
}

/// Kopia `ekranyCG` dla kodu w tle (NSScreen tylko z głównego wątku). Odświeżana przy
/// każdym odczycie na głównym wątku i przy zmianie monitorów.
private let ekranyBlokada = NSLock()
private var _ekranyCGzTla: [CGRect] = []
var ekranyCGzTla: [CGRect] {
    if Thread.isMainThread { return ekranyCG }
    ekranyBlokada.lock(); defer { ekranyBlokada.unlock() }
    return _ekranyCGzTla
}

/// Ekran, na którym jest teraz kursor — a więc i pasek, w który kliknięto. Menu,
/// podgląd okien i menu Start mają się otwierać tam, a nie zawsze na ekranie głównym.
/// Gdy pasek jest tylko na głównym ekranie, zostaje główny.
var ekranPodKursorem: NSRect {
    guard Settings.shared.allScreens else { return barScreenFrame }
    let m = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) }?.frame ?? barScreenFrame
}

extension URL {
    /// Jedna reguła na „ta sama aplikacja": rozwinięte aliasy + znormalizowana ścieżka.
    /// Używana jako klucz w indeksie, w cache ikon i przy porównywaniu przypiętych.
    var canonicalPath: String { standardizedFileURL.resolvingSymlinksInPath().path }
}

/// "Kalkulator.app" -> "Kalkulator" (tylko to rozszerzenie – nazwy mogą zawierać kropki)
func stripAppSuffix(_ s: String) -> String {
    s.hasSuffix(".app") ? String(s.dropLast(4)) : s
}
