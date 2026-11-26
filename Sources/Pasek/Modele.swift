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

// MARK: - Modele

struct AppEntry: Identifiable, Hashable, Codable {
    let url: URL            // ścieżka do uruchomienia
    let iconPath: String    // ścieżka po rozwinięciu aliasów (ikona bez strzałki)
    let name: String        // nazwa wyświetlana, zlokalizowana (np. "Kalkulator")
    let fileName: String    // nazwa pliku (np. "Calculator")
    let bundleID: String?
    let keys: [SearchKey]   // wszystkie nazwy, po których da się znaleźć aplikację
    let lastUsed: Date?
    let dateAdded: Date?
    var id: String { url.path }
}

/// Panel Ustawień systemowych jako wynik wyszukiwania: „bluetooth" ma otwierać panel,
/// a nie szukać aplikacji o tej nazwie. Ta sama tabela zasila menu zasobnika.
struct SettingsPane: Identifiable, Hashable {
    let title: String
    let symbol: String
    let pane: String
    let keys: [SearchKey]

    var id: String { pane }

    init(_ title: String, _ symbol: String, _ pane: String, _ extra: [String] = []) {
        self.title = title
        self.symbol = symbol
        self.pane = pane
        self.keys = ([title] + extra).map(SearchKey.init)
    }

    static let all: [SettingsPane] = [
        SettingsPane("Wi‑Fi", "wifi", "com.apple.wifi-settings-extension", ["wifi", "siec", "internet", "network"]),
        SettingsPane("Bluetooth", "dot.radiowaves.left.and.right", "com.apple.BluetoothSettings", ["bt", "sluchawki"]),
        SettingsPane("Dźwięk", "speaker.wave.2", "com.apple.Sound-Settings.extension", ["glosnosc", "audio", "sound", "volume"]),
        SettingsPane("Bateria", "battery.75", "com.apple.Battery-Settings.extension", ["energia", "zasilanie", "battery", "power"]),
        SettingsPane("Wyświetlacze", "display", "com.apple.Displays-Settings.extension", ["ekran", "monitor", "rozdzielczosc", "display", "jasnosc"]),
        SettingsPane("Prywatność i ochrona", "lock.shield", "com.apple.settings.PrivacySecurity.extension", ["uprawnienia", "privacy", "bezpieczenstwo"]),
        SettingsPane("Dostępność aplikacji", "accessibility", AXMenuMirror.accessibilityPane, ["accessibility", "sterowanie", "uprawnienia", "zgoda"]),
        SettingsPane("Klawiatura", "keyboard", "com.apple.Keyboard-Settings.extension", ["skroty", "keyboard", "klawisze"]),
        SettingsPane("Gładzik", "rectangle.and.hand.point.up.left", "com.apple.Trackpad-Settings.extension", ["trackpad", "touchpad", "mysz"]),
        SettingsPane("Sieć", "network", "com.apple.Network-Settings.extension", ["vpn", "proxy", "ethernet"]),
        SettingsPane("Powiadomienia", "bell.badge", "com.apple.Notifications-Settings.extension", ["notifications", "alerty"]),
        SettingsPane("Tapeta", "photo", "com.apple.Wallpaper-Settings.extension", ["pulpit", "wallpaper", "tlo"]),
        SettingsPane("Data i godzina", "clock", "com.apple.Date-Time-Settings.extension", ["zegar", "czas", "strefa"]),
        SettingsPane("Użytkownicy i grupy", "person.2", "com.apple.Users-Groups-Settings.extension", ["konta", "users", "haslo"]),
        SettingsPane("Uaktualnienie oprogramowania", "arrow.triangle.2.circlepath", "com.apple.Software-Update-Settings.extension", ["update", "aktualizacja", "system"]),
        SettingsPane("Pamięć masowa", "internaldrive", "com.apple.settings.Storage", ["dysk", "storage", "miejsce"]),
        SettingsPane("Drukarki i skanery", "printer", "com.apple.Print-Scan-Settings.extension", ["printer", "drukarka", "skaner"]),
    ]

    static func find(_ pane: String) -> SettingsPane? { all.first { $0.pane == pane } }

    /// Dopasowanie świadomie węższe niż przy aplikacjach: panel ma się pokazać, gdy
    /// użytkownik faktycznie pisze jego nazwę, a nie przy każdej zbieżnej literze.
    static func matching(_ q: String, qc: String) -> [SettingsPane] {
        all.filter { pane in
            pane.keys.contains { k in
                k.full.hasPrefix(q) || k.compact.hasPrefix(qc) || k.words.contains { $0.hasPrefix(q) }
            }
        }
    }
}

/// Mały parser zamiast NSExpression: na tekście w rodzaju „1++2" NSExpression rzuca
/// wyjątkiem Objective‑C, którego w Swifcie nie da się przechwycić — aplikacja znika.
enum Calc {
    static func evaluate(_ raw: String) -> String? {
        let t = raw.replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
        // Bez operatora to nie rachunek, a sama liczba nie jest ciekawym wynikiem.
        guard t.count >= 3, t.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/^")) != nil
        else { return nil }
        var parser = Parser(Array(t))
        guard let v = parser.expr(), parser.done, v.isFinite else { return nil }
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        return String(format: "%.10g", v)
    }

    private struct Parser {
        let c: [Character]
        var i = 0
        init(_ c: [Character]) { self.c = c }
        var done: Bool { i == c.count }

        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while i < c.count, c[i] == "+" || c[i] == "-" {
                let op = c[i]
                i += 1
                guard let r = term() else { return nil }
                v = op == "+" ? v + r : v - r
            }
            return v
        }

        mutating func term() -> Double? {
            guard var v = power() else { return nil }
            while i < c.count, c[i] == "*" || c[i] == "/" {
                let op = c[i]
                i += 1
                guard let r = power() else { return nil }
                if op == "/" {
                    guard r != 0 else { return nil }
                    v /= r
                } else {
                    v *= r
                }
            }
            return v
        }

        mutating func power() -> Double? {
            guard let b = unary() else { return nil }
            guard i < c.count, c[i] == "^" else { return b }
            i += 1
            guard let e = power() else { return nil }   // 2^3^2 = 2^(3^2)
            return pow(b, e)
        }

        mutating func unary() -> Double? {
            guard i < c.count else { return nil }
            if c[i] == "-" { i += 1; return unary().map { -$0 } }
            if c[i] == "+" { i += 1; return unary() }
            return atom()
        }

        mutating func atom() -> Double? {
            guard i < c.count else { return nil }
            if c[i] == "(" {
                i += 1
                guard let v = expr(), i < c.count, c[i] == ")" else { return nil }
                i += 1
                return v
            }
            var s = ""
            while i < c.count, c[i].isNumber || c[i] == "." {
                s.append(c[i])
                i += 1
            }
            return Double(s)
        }
    }
}

/// Wynik wyszukiwania. Wcześniej lista była tablicą aplikacji, a wiersz „szukaj w internecie"
/// osobnym przypadkiem w trzech miejscach (ranking, strzałki, Enter) — teraz jest jednym z typów.
enum StartRow: Identifiable {
    case app(AppEntry)
    case calc(expression: String, result: String)
    case pane(SettingsPane)
    case plik(PlikWynik)
    /// Otwiera wyszukiwanie zaawansowane (w treści plików) z tym tekstem.
    case wZawartosci(String)
    case web(String)

    var id: String {
        switch self {
        case .app(let e): return "app-" + e.id
        case .calc(_, let r): return "calc-" + r
        case .pane(let p): return "pane-" + p.id
        case .plik(let p): return "plik-" + p.id
        case .wZawartosci: return "wZawartosci"
        case .web: return "web"
        }
    }
}
