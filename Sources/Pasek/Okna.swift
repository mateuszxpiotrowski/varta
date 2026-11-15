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

// MARK: - Menu aktywnej aplikacji (przez Accessibility API)

func axValue(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
}
func axString(_ el: AXUIElement, _ attr: String) -> String? { axValue(el, attr) as? String }
func axBool(_ el: AXUIElement, _ attr: String) -> Bool? { (axValue(el, attr) as? NSNumber)?.boolValue }
func axInt(_ el: AXUIElement, _ attr: String) -> Int? { (axValue(el, attr) as? NSNumber)?.intValue }
func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    (axValue(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}
func axFrame(_ el: AXUIElement) -> CGRect? {
    guard let pv = axValue(el, kAXPositionAttribute), CFGetTypeID(pv) == AXValueGetTypeID(),
          let sv = axValue(el, kAXSizeAttribute), CFGetTypeID(sv) == AXValueGetTypeID()
    else { return nil }
    var p = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p)
    AXValueGetValue(sv as! AXValue, .cgSize, &size)
    return CGRect(origin: p, size: size)
}

func axElement(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
    guard let v = axValue(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

/// Okno obcej aplikacji. Kręgosłupem jest CGWindowList: nie wymaga żadnej zgody i daje
/// numer okna, czyli klucz do miniatury. Tytuł dokłada Nagrywanie ekranu (kCGWindowName)
/// albo Dostępność (AX); podniesienie konkretnego okna potrafi wyłącznie AX.
struct WindowInfo: Identifiable, Equatable {
    let id: CGWindowID
    let title: String
    let minimized: Bool
    let frame: CGRect
    let element: AXUIElement?

    /// `element` celowo poza porównaniem: AX oddaje przy każdym odczycie nowy uchwyt
    /// do tego samego okna, więc porównywanie go znaczyłoby „zawsze się zmieniło".
    static func == (a: WindowInfo, b: WindowInfo) -> Bool {
        a.id == b.id && a.title == b.title && a.minimized == b.minimized && a.frame == b.frame
    }
}

enum WindowList {
    /// Jeden wpis CGWindowList, już po odsianiu warstw pomocniczych.
    struct Raw {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
        let name: String
        let onscreen: Bool
    }

    /// Każda aplikacja AppKit trzyma okna pomocnicze: bezimienną ramkę 500×500
    /// w rogu ekranu (domyślny `NSWindow`, nigdy niepokazany) i kilka pasków
    /// szerokości ekranu pod menu. Mają warstwę 0 i PID aplikacji, więc po samym
    /// CGWindowList nie sposób ich odróżnić od okien dokumentów — fałszowały
    /// i podwójny wskaźnik pod ikoną, i listę podglądu („Okno 1" bez miniatury).
    /// Prawdziwe okno zdradza to, że jest na ekranie albo ma tytuł; tytuł wymaga
    /// zgody na Nagrywanie ekranu, więc bez niej zostają same okna widoczne.
    /// Okna zminimalizowane dokłada z powrotem AX — ale tylko tam, gdzie wolno
    /// zapłacić za IPC, czyli w `windows(pid:)`, nigdy w liczeniu na timerze.
    static func raw(pid: pid_t? = nil) -> [Raw] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]]
        else { return [] }

        var out: [Raw] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let wpid = (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init),
                  pid == nil || wpid == pid,
                  let num = w[kCGWindowNumber as String] as? UInt32,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let frame = CGRect(dictionaryRepresentation: b as CFDictionary),
                  Reguly.dosycWysokie(frame)
            else { continue }
            out.append(Raw(id: CGWindowID(num), pid: wpid, frame: frame,
                           name: (w[kCGWindowName as String] as? String) ?? "",
                           onscreen: (w[kCGWindowIsOnscreen as String] as? Bool) ?? false))
        }
        return out
    }

    /// Czy aplikacja ma okno widoczne na bieżącej przestrzeni i czy jest ono pełnoekranowe.
    /// Sam CGWindowList, bez pytania aplikacji — tanie, więc wolno na głównym wątku przy kliku.
    static func naBiezacejPrzestrzeni(pid: pid_t) -> (widoczne: Bool, pelnoekranowe: Bool) {
        guard let lista = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]]
        else { return (false, false) }
        var widoczne = false, pelne = false
        for w in lista {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let f = CGRect(dictionaryRepresentation: b as CFDictionary),
                  Reguly.dosycWysokie(f) else { continue }
            widoczne = true
            if Reguly.kandydatNaPelnyEkran(okno: f, ekran: barScreenFrame) { pelne = true }
        }
        return (widoczne, pelne)
    }

    static func windows(pid: pid_t) -> [WindowInfo] {
        windows(pid: pid, surowe: raw(pid: pid))
    }

    private static func windows(pid: pid_t, surowe: [Raw]) -> [WindowInfo] {
        let ax = AXMenuMirror.shared.axWindows(pid: pid)
        var out: [WindowInfo] = []
        for r in surowe {
            let dopasowane = ax.first { Reguly.taSamaRamka($0.frame, r.frame) }
            guard Reguly.oknoPrawdziwe(naEkranie: r.onscreen, tytul: r.name,
                                       znaneAX: dopasowane != nil) else { continue }
            let tytul = Reguly.tytulOkna(cg: r.name, ax: dopasowane?.title ?? "",
                                         numer: out.count + 1)
            out.append(WindowInfo(id: r.id,
                                  title: tytul,
                                  minimized: dopasowane?.minimized ?? !r.onscreen,
                                  frame: r.frame,
                                  element: dopasowane?.element))
        }
        return out
    }

    /// Okna wielu aplikacji naraz — jedyny odczyt, z którego żyje cały pasek.
    /// `CGWindowListCopyWindowInfo` zwraca okna całego systemu, więc idzie raz, a nie
    /// raz na aplikację; zapytanie AX i tak musi pójść osobno do każdej. Aplikacji
    /// bez żadnego wpisu nie pytamy wcale: AX potrafi okno tylko uratować, nigdy dodać.
    static func wszystkie(pidy: [pid_t]) -> [pid_t: [WindowInfo]] {
        let poPid = Dictionary(grouping: raw(), by: \.pid)
        var out: [pid_t: [WindowInfo]] = [:]
        for pid in pidy {
            guard let surowe = poPid[pid], !surowe.isEmpty else { continue }
            let okna = windows(pid: pid, surowe: surowe)
            if !okna.isEmpty { out[pid] = okna }
        }
        return out
    }
}

/// Czy na bieżącej przestrzeni jest okno pełnoekranowe. Pasek wisi na poziomie
/// `.statusBar` i dołącza do wszystkich przestrzeni, więc bez tego zasłaniałby dolny
/// pas aplikacji otwartej na pełnym ekranie — tak jak robiłby Dock, gdyby się nie chował.
enum PelnyEkran {
    /// Sama geometria nie wystarczy: okno zmaksymalizowane przy schowanym pasku menu ma
    /// niemal te same wymiary co pełnoekranowe. Dlatego kandydat wyłoniony z rozmiaru jest
    /// potwierdzany przez AX, który zna prawdziwy stan okna. AX pytamy dopiero wtedy —
    /// przy zwykłym pulpicie żaden kandydat się nie znajdzie i nie ma żadnego kosztu.
    ///
    /// Woła AX, więc nigdy z głównego wątku.
    ///
    /// `nil` znaczy „nie wiadomo": jest okno wielkości ekranu, ale jego aplikacja nie
    /// odpowiedziała na AX (np. przeglądarka zajęta wideo). Wtedy wołający trzyma
    /// poprzedni stan — inaczej pasek wyskakiwałby na chwilę nad pełnym ekranem.
    static func naBiezacejPrzestrzeni() -> Bool? {
        let ekran = barScreenFrame
        guard ekran.width > 0,
              let lista = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                      kCGNullWindowID) as? [[String: Any]]
        else { return false }

        var nieWiadomo = false
        for w in lista {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init),
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let f = CGRect(dictionaryRepresentation: b as CFDictionary),
                  Reguly.kandydatNaPelnyEkran(okno: f, ekran: ekran)
            else { continue }
            switch oknoPelnoekranowe(pid: pid) {
            case true?: return true
            case nil: nieWiadomo = true
            case false?: continue
            }
        }
        return nieWiadomo ? nil : false
    }

    private static func oknoPelnoekranowe(pid: pid_t) -> Bool? {
        guard AXMenuMirror.isTrusted else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let okna = axValue(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return okna.contains { axBool($0, "AXFullScreen") == true }
    }
}

final class AXSubmenu: NSMenu {
    let element: AXUIElement
    init(title: String, element: AXUIElement) {
        self.element = element
        super.init(title: title)
        self.autoenablesItems = false
    }
    required init(coder: NSCoder) { fatalError("not supported") }
}

final class AXMenuMirror: NSObject, NSMenuDelegate {
    static let shared = AXMenuMirror()
    private var pid: pid_t = 0
    private var askedThisLaunch = false

    static let accessibilityPane = "com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Systemowe okno „chce sterować tym komputerem" pokazujemy tylko wtedy, gdy użytkownik
    /// sam sięgnie po menu aplikacji – i raz na uruchomienie. Pasek działa bez Dostępności,
    /// a podpis ad-hoc zmienia się przy każdej przebudowie, więc pytanie przy starcie
    /// wracało po każdej przebudowie.
    private func requestTrust() {
        guard !askedThisLaunch else { return }
        askedThisLaunch = true
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    func popUp(pid: pid_t, x: CGFloat) {
        guard Self.isTrusted else {
            // Pierwsze kliknięcie: poproś systemowym oknem. Kolejne: nie nękaj,
            // tylko pokaż skrót do ustawień, żeby przycisk nie był martwy.
            if askedThisLaunch {
                let m = NSMenu()
                m.addItem(ActionItem("Brak zgody na Dostępność – otwórz ustawienia…", symbol: "lock") {
                    openSettings(Self.accessibilityPane)
                })
                popUpAboveBar(m, x: x)
            } else {
                requestTrust()
            }
            return
        }
        self.pid = pid
        let appEl = AXUIElementCreateApplication(pid)
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let bar = axElement(appEl, kAXMenuBarAttribute) {
            for (i, item) in axChildren(bar).enumerated() where i > 0 {   // 0 = menu Apple
                let title = axString(item, kAXTitleAttribute) ?? ""
                guard !title.isEmpty, let sub = axChildren(item).first else { continue }
                menu.addItem(submenuItem(title: title, element: sub))
            }
        }
        if menu.items.isEmpty {
            // Mamy zgodę, więc puste menu znaczy, że ta aplikacja po prostu go nie ma.
            let mi = NSMenuItem(title: "Ta aplikacja nie ma menu", action: nil, keyEquivalent: "")
            mi.isEnabled = false
            menu.addItem(mi)
        }
        popUpAboveBar(menu, x: x)
    }

    struct AXWindow {
        let element: AXUIElement
        let frame: CGRect
        let title: String
        let minimized: Bool
    }

    /// Okna widziane przez Dostępność. Czytane dopiero na żądanie: zapytania AX to
    /// synchroniczne IPC do obcego procesu, więc nie mogą trafić na ścieżkę rysowania
    /// paska. Limit czasu jest konieczny — domyślne kilka sekund zawiesiłoby pasek,
    /// gdyby pytana aplikacja była zajęta.
    func axWindows(pid: pid_t) -> [AXWindow] {
        guard Self.isTrusted else { return [] }
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.4)
        guard let all = axValue(appEl, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        // Pomiń palety i panele – interesują nas zwykłe okna dokumentów.
        //
        // Zminimalizowane okno zgłasza subrole AXDialog, a nie AXStandardWindow:
        // sprawdzone na tym samym oknie TextEdit przed minimalizacją, po niej i po
        // przywróceniu. Sam filtr po subrole wycinałby więc wszystko, co leży w Docku,
        // czyli dokładnie te okna, których CGWindowList nie umie nazwać.
        return all.compactMap { w in
            let zminimalizowane = axBool(w, kAXMinimizedAttribute) ?? false
            guard zminimalizowane
                    || axString(w, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String),
                  let frame = axFrame(w) else { return nil }
            return AXWindow(element: w, frame: frame,
                            title: axString(w, kAXTitleAttribute) ?? "",
                            minimized: zminimalizowane)
        }
    }

    /// Zwraca nil, gdy jest co najwyżej jedno okno – wtedy klik w przycisk ma po prostu
    /// przełączyć aplikację.
    func windowsMenu(pid: pid_t) -> NSMenu? {
        let okna = AppModel.shared.okna[pid] ?? []
        guard okna.count > 1 else { return nil }
        let m = NSMenu()
        m.autoenablesItems = false
        for w in okna {
            m.addItem(ActionItem(w.title, symbol: w.minimized ? "macwindow.badge.plus" : "macwindow") {
                Self.raise(w, pid: pid)
            })
        }
        return m
    }

    /// Zamknięcie okna jego własnym przyciskiem — tak, jakby kliknął go użytkownik, więc
    /// aplikacja zapyta o niezapisane zmiany jak zwykle. W tle: to IPC do obcego procesu.
    static func zamknij(_ w: WindowInfo) {
        guard let el = w.element else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let przycisk = axElement(el, kAXCloseButtonAttribute) else { return }
            AXUIElementPerformAction(przycisk, kAXPressAction as CFString)
        }
    }

    /// Podniesienie okna: najpierw aplikacja na wierzch, potem konkretne okno.
    /// Bez zgody na Dostępność zostaje samo przełączenie aplikacji — wyboru okna
    /// nie da się zrobić żadnym publicznym API.
    ///
    /// Kolejność ma znaczenie: najpierw okno zostaje głównym oknem aplikacji, dopiero potem
    /// aktywujemy aplikację. macOS przełącza wtedy na przestrzeń jej głównego okna — więc
    /// trafia do wybranego, także pełnoekranowego. Odwrotnie (jak było wcześniej) aktywacja
    /// zabierała na przestrzeń poprzedniego okna, a samo podniesienie nie zmienia przestrzeni.
    static func raise(_ w: WindowInfo, pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        guard let el = w.element else {
            AppModel.shared.przywolaj(app)
            return
        }
        // AX to synchroniczne IPC do obcego procesu — nie na głównym wątku.
        DispatchQueue.global(qos: .userInitiated).async {
            if w.minimized {
                AXUIElementSetAttributeValue(el, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(el, kAXRaiseAction as CFString)
            DispatchQueue.main.async {
                AppModel.shared.przywolaj(app)
                // Po aktywacji jeszcze raz: część aplikacji przy aktywacji wysuwa na wierzch
                // własne „ostatnie" okno i przykrywa nim wybrane.
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
                    AXUIElementPerformAction(el, kAXRaiseAction as CFString)
                }
            }
        }
    }

    /// Podmenu musi dostać delegata, inaczej nigdy się nie wypełni – stąd jedno miejsce.
    private func submenuItem(title: String, element: AXUIElement) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sm = AXSubmenu(title: title, element: element)
        sm.delegate = self
        mi.submenu = sm
        return mi
    }

    // Podmenu budowane leniwie, dopiero przy otwarciu
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let m = menu as? AXSubmenu else { return }
        m.removeAllItems()
        for child in axChildren(m.element) {
            let title = axString(child, kAXTitleAttribute) ?? ""
            if title.isEmpty { m.addItem(.separator()); continue }

            let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            mi.isEnabled = axBool(child, kAXEnabledAttribute) ?? true

            if let subEl = axChildren(child).first {
                mi.submenu = submenuItem(title: title, element: subEl).submenu
            } else {
                mi.target = self
                mi.action = #selector(press(_:))
                mi.representedObject = child
                if let mark = axString(child, kAXMenuItemMarkCharAttribute), !mark.isEmpty { mi.state = .on }
                if let ch = axString(child, kAXMenuItemCmdCharAttribute), ch.count == 1 {
                    let mods = axInt(child, kAXMenuItemCmdModifiersAttribute) ?? 0
                    var flags: NSEvent.ModifierFlags = []
                    if mods & 8 == 0 { flags.insert(.command) }
                    if mods & 1 != 0 { flags.insert(.shift) }
                    if mods & 2 != 0 { flags.insert(.option) }
                    if mods & 4 != 0 { flags.insert(.control) }
                    mi.keyEquivalent = ch.lowercased()
                    mi.keyEquivalentModifierMask = flags
                }
            }
            m.addItem(mi)
        }
    }

    @objc func press(_ sender: NSMenuItem) {
        guard let obj = sender.representedObject else { return }
        let el = obj as! AXUIElement
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            _ = AXUIElementPerformAction(el, kAXPressAction as CFString)
        }
    }
}
