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

// MARK: - Pomocnicze

func openSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
}

/// Menu wyrasta nad paskiem tego ekranu, na którym kliknięto — przy kilku monitorach
/// każdy ma własny pasek. `x` to współrzędna globalna lewej krawędzi menu.
func popUpAboveBar(_ menu: NSMenu, x: CGFloat, ekran: NSRect? = nil) {
    let f = ekran ?? ekranPodKursorem
    let pt = NSPoint(x: x, y: f.minY + Config.barHeight + wysokoscWidoczna(menu) + 6)
    menu.popUp(positioning: nil, at: pt, in: nil)
}

/// `NSMenu.size` liczy też pozycje alternatywne (te pod klawiszem Option), choć menu
/// ich nie rysuje — w Pobranych to trzy wiersze, przez co menu wisiało wysoko nad
/// paskiem. Na czas pomiaru wyjmujemy je i od razu wkładamy z powrotem.
func wysokoscWidoczna(_ menu: NSMenu) -> CGFloat {
    let alternatywne = menu.items.enumerated().filter { $0.element.isAlternate }
    guard !alternatywne.isEmpty else { return menu.size.height }
    for (i, _) in alternatywne.reversed() { menu.removeItem(at: i) }
    let h = menu.size.height
    for (i, item) in alternatywne { menu.insertItem(item, at: i) }
    return h
}

final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String? = nil, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.target = self
        if let symbol { self.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError("not supported") }

    @objc private func fire() { handler() }
}

/// Suwak w menu zasobnika – NSMenuItem z własnym widokiem.
final class VolumeSliderItem: NSMenuItem {
    private let slider = NSSlider()
    private let icon = NSImageView()

    init(width: CGFloat = 230) {
        super.init(title: "", action: nil, keyEquivalent: "")
        let v = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 32))

        icon.frame = NSRect(x: 14, y: 6, width: 20, height: 20)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.image = NSImage(systemSymbolName: VolumeMonitor.shared.symbol,
                             accessibilityDescription: "Głośność")
        icon.contentTintColor = .labelColor

        slider.frame = NSRect(x: 42, y: 5, width: width - 58, height: 22)
        slider.minValue = 0
        slider.maxValue = 1
        slider.floatValue = VolumeMonitor.shared.level
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(przesuniety)

        v.addSubview(icon)
        v.addSubview(slider)
        self.view = v
    }

    required init(coder: NSCoder) { fatalError("not supported") }

    @objc private func przesuniety() {
        VolumeMonitor.shared.set(slider.floatValue)
        icon.image = NSImage(systemSymbolName: VolumeMonitor.shared.symbol,
                             accessibilityDescription: "Głośność")
    }
}

enum Power {
    private static let queue = DispatchQueue(label: "pl.mateusz.varta.power", qos: .userInitiated)

    /// W tle: `waitUntilExit()` i zdarzenia Apple na głównym wątku zamrażają pasek
    /// (uruchomienie System Events potrafi zająć sekundy).
    static func run(_ launchPath: String, _ args: [String], then done: (() -> Void)? = nil) {
        queue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: launchPath)
            p.arguments = args
            try? p.run()
            p.waitUntilExit()
            if let done { DispatchQueue.main.async(execute: done) }
        }
    }

    static func appleScript(_ source: String) {
        queue.async {
            var err: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&err)
            if let err { NSLog("Varta AppleScript: \(err)") }
        }
    }

    static func sleep() { run("/usr/bin/pmset", ["sleepnow"]) }
    static func lock() {
        appleScript("tell application \"System Events\" to keystroke \"q\" using {control down, command down}")
    }
    // Te trzy pokazują standardowe okno potwierdzenia macOS
    static func restart() { appleScript("tell application \"loginwindow\" to «event aevtrrst»") }
    static func shutdown() { appleScript("tell application \"loginwindow\" to «event aevtrsdn»") }
    static func logout() { appleScript("tell application \"loginwindow\" to «event aevtrlgo»") }

    /// Zamyka Vartę i uruchamia ją od nowa — po nadaniu zgody, która działa dopiero
    /// w nowym procesie. Uruchomienie zleca powłoka, która przeżywa zamknięcie Varty.
    static func uruchomPonownie() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    static func restoreBarsAndQuit() {
        // Bez `didSet` przełącznika: cofamy i od razu kończymy, żeby pasek nie mignął
        // w trybie bez rezerwacji.
        UserDefaults.standard.set(false, forKey: "dockJakoRezerwacja")
        Integracja.wylacz { NSApp.terminate(nil) }
    }
}

/// Czy na ekranie nie ma teraz biurka: trwa blokada albo monitor śpi. Okno logowania zasłania
/// wtedy wszystko, więc serwer okien nie rysuje paska — i tak ma być. Pytamy o stan za każdym
/// razem, zamiast pamiętać go z powiadomień: zgubione „odblokowano" wyłączyłoby pilnowanie paska.
enum EkranNiedostepny {
    static var teraz: Bool {
        let sesja = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (sesja?["CGSSessionScreenIsLocked"] as? Bool) == true || CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }
}

/// „Ogranicz ruch" z Ustawień systemowych → Dostępność → Wyświetlacz. Varta słucha go
/// w gronie podglądu, karuzeli ⌘Tab i przy wysuwaniu paneli (zamiast wysuwania —
/// przenikanie). Pył przy znikaniu ma własny przełącznik — patrz `Rozsypanie.wlaczone`.
enum OgraniczonyRuch {
    static var wlaczony: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
