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
    /// Widoczne teraz na którymś ekranie (bieżące biurko).
    var naEkranie = false
    /// Okno na pełnym ekranie — ma własne biurko.
    var pelnyEkran = false

    /// `element` celowo poza porównaniem: AX oddaje przy każdym odczycie nowy uchwyt
    /// do tego samego okna, więc porównywanie go znaczyłoby „zawsze się zmieniło".
    static func == (a: WindowInfo, b: WindowInfo) -> Bool {
        a.id == b.id && a.title == b.title && a.minimized == b.minimized && a.frame == b.frame
            && a.naEkranie == b.naEkranie && a.pelnyEkran == b.pelnyEkran
            && (a.element == nil) == (b.element == nil)
    }
}

/// Elementy Dostępności okien z innych biurek, znalezione przez `PrywatneAPI`.
/// Szukanie kosztuje kilkaset zapytań do aplikacji, więc robimy je raz na okno:
/// znalezione trzymamy, a nieznalezione zapamiętujemy, żeby nie szukać co 3 sekundy.
final class ZdalneOkna {
    static let shared = ZdalneOkna()
    private let blokada = NSLock()
    private var znane: [pid_t: [CGWindowID: AXUIElement]] = [:]
    private var bezSkutku: [pid_t: [CGWindowID: Date]] = [:]

    /// Elementy dla okien `szukane`; brakujące dociąga, o ile nie szukano ich niedawno.
    func elementy(pid: pid_t, szukane: Set<CGWindowID>) -> [CGWindowID: AXUIElement] {
        blokada.lock()
        var juz = znane[pid] ?? [:]
        let niedawno = (bezSkutku[pid] ?? [:]).filter { Date().timeIntervalSince($0.value) < 30 }
        blokada.unlock()

        let brakujace = szukane.subtracting(juz.keys).subtracting(niedawno.keys)
        if !brakujace.isEmpty {
            let nowe = PrywatneAPI.elementyOkien(pid: pid, szukane: brakujace)
            juz.merge(nowe) { _, n in n }
            blokada.lock()
            // Okna, których już nie ma, wypadają z pamięci razem z ich numerami.
            znane[pid] = juz.filter { szukane.contains($0.key) }
            var nieudane = niedawno
            for id in brakujace where nowe[id] == nil { nieudane[id] = Date() }
            bezSkutku[pid] = nieudane
            blokada.unlock()
        }
        return juz.filter { szukane.contains($0.key) }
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
    /// Tu odpadają tylko warstwy inne niż 0 i paski za niskie na okno; o tym, co jest
    /// prawdziwym oknem, rozstrzyga dopiero `windows(pid:)` regułą
    /// `Reguly.oknoPrawdziwe` (tytuł, Dostępność, obecność na ekranie).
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

    /// Czy serwer okien rysuje to okno na bieżącym biurku. `nil` — takiego okna nie ma.
    static func naEkranie(_ id: CGWindowID) -> Bool? {
        guard let opis = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first
        else { return nil }
        return (opis[kCGWindowIsOnscreen as String] as? Bool) ?? false
    }

    /// Czy aplikacja ma okno widoczne na bieżącej przestrzeni i czy jest ono pełnoekranowe.
    /// Sam CGWindowList, bez pytania aplikacji — tanie, więc wolno na głównym wątku przy kliku.
    static func naBiezacejPrzestrzeni(pid: pid_t) -> (widoczne: Bool, pelnoekranowe: Bool) {
        guard let lista = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]]
        else { return (false, false) }
        var widoczne = false, pelne = false
        let ekrany = ekranyCG
        for w in lista {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let f = CGRect(dictionaryRepresentation: b as CFDictionary),
                  Reguly.dosycWysokie(f) else { continue }
            widoczne = true
            if let e = Reguly.ekranOkna(f, ekrany: ekrany),
               Reguly.kandydatNaPelnyEkran(okno: f, ekran: e) { pelne = true }
        }
        return (widoczne, pelne)
    }

    static func windows(pid: pid_t) -> [WindowInfo] {
        windows(pid: pid, surowe: raw(pid: pid))
    }

    private static func windows(pid: pid_t, surowe: [Raw]) -> [WindowInfo] {
        var ax = AXMenuMirror.shared.axWindows(pid: pid)
        let ekrany = ekranyCGzTla
        // Dla okien poza ekranem: czy leżą na jakimś biurku (schowane przez aplikację — nie).
        var biurko: [CGWindowID: Bool] = [:]
        for r in surowe where !r.onscreen { biurko[r.id] = PrywatneAPI.naBiurku(r.id) }
        // Okna poza bieżącym biurkiem, których Dostępność nie pokazała, a które wyglądają
        // na prawdziwe: mają tytuł albo są wielkości ekranu (pełny ekran). Ich elementy
        // dociągamy osobno — bez nich nie da się do nich przełączyć ani ich nazwać.
        if AXMenuMirror.isTrusted {
            let znaneNumery = Set(ax.compactMap(\.id))
            let doSzukania = Set(surowe.filter { r in
                guard !r.onscreen, !znaneNumery.contains(r.id) else { return false }
                // Schowanych przez aplikację nie szukamy — to nie są okna dla użytkownika.
                if biurko[r.id] == false { return false }
                if !r.name.isEmpty { return true }
                guard let e = Reguly.ekranOkna(r.frame, ekrany: ekrany) else { return false }
                return Reguly.kandydatNaPelnyEkran(okno: r.frame, ekran: e)
            }.map(\.id))
            if !doSzukania.isEmpty {
                for (_, el) in ZdalneOkna.shared.elementy(pid: pid, szukane: doSzukania) {
                    if let w = AXMenuMirror.oknoAX(el) { ax.append(w) }
                }
            }
        }
        var out: [WindowInfo] = []
        for r in surowe {
            // Najpierw po numerze okna (pewne), po ramce tylko dla elementów bez numeru.
            let dopasowane = ax.first { $0.id == r.id }
                ?? ax.first { $0.id == nil && Reguly.taSamaRamka($0.frame, r.frame) }
            guard Reguly.oknoPrawdziwe(naEkranie: r.onscreen, tytul: r.name,
                                       znaneAX: dopasowane != nil,
                                       axOdpowiedzialo: !ax.isEmpty,
                                       naBiurku: biurko[r.id],
                                       zminimalizowane: dopasowane?.minimized ?? false) else { continue }
            let tytul = Reguly.tytulOkna(cg: r.name, ax: dopasowane?.title ?? "",
                                         numer: out.count + 1)
            let pelny = dopasowane?.pelnyEkran
                ?? Reguly.ekranOkna(r.frame, ekrany: ekrany).map {
                    Reguly.kandydatNaPelnyEkran(okno: r.frame, ekran: $0)
                } ?? false
            // Okno poza ekranem to nie to samo co zminimalizowane: leży też na innym biurku
            // albo na pełnym ekranie. Traktowane jak zminimalizowane traciło miniaturę i nie
            // dawało się do niego przełączyć. Gdy Dostępność odpowiedziała, a okna nie zna,
            // nie jest zminimalizowane (te zna zawsze); gdy nie odpowiedziała — rozstrzyga
            // biurko i wymiary okna.
            let zminimalizowane = dopasowane?.minimized
                ?? (ax.isEmpty
                    ? Reguly.zminimalizowaneBezAX(naEkranie: r.onscreen, pelnyEkran: pelny,
                                                   naInnymBiurku: r.onscreen ? false : PrywatneAPI.naInnymBiurku(r.id))
                    : false)
            out.append(WindowInfo(id: r.id,
                                  title: tytul,
                                  minimized: zminimalizowane,
                                  frame: r.frame,
                                  element: dopasowane?.element,
                                  naEkranie: r.onscreen,
                                  pelnyEkran: pelny))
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
    ///
    /// Wynik dla każdego ekranu osobno (ramki we współrzędnych CGWindowList, w kolejności
    /// pasków). Lista okien czytana raz; AX tylko dla kandydatów.
    ///
    /// `zwykleBiurko` — ekrany, o których serwer okien wie, że pokazują zwykłe biurko. Tam
    /// pełnego ekranu nie ma na pewno, więc nie pytamy aplikacji. Wcześniej wystarczyło, że
    /// na biurku leżało okno wielkości ekranu zawieszonej aplikacji: po wyjściu z pełnego
    /// ekranu innej odpowiedź brzmiała „nie wiadomo" i pasek nie wracał, dopóki tamta wisiała.
    static func naEkranach(_ ekrany: [CGRect], zwykleBiurko: [Bool]) -> [Bool?] {
        guard let lista = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]]
        else { return ekrany.map { _ in false } }

        let okna: [(pid: pid_t, ramka: CGRect)] = lista.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = (w[kCGWindowOwnerPID as String] as? Int).map(pid_t.init),
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let f = CGRect(dictionaryRepresentation: b as CFDictionary)
            else { return nil }
            return (pid, f)
        }
        return zip(ekrany, zwykleBiurko).map { ekran, zwykle in
            guard ekran.width > 0, !zwykle else { return false }
            var nieWiadomo = false
            for o in okna where Reguly.kandydatNaPelnyEkran(okno: o.ramka, ekran: ekran) {
                switch oknoPelnoekranowe(pid: o.pid, ramka: o.ramka) {
                case true?:
                    let nazwa = NSRunningApplication(processIdentifier: o.pid)?.localizedName ?? "pid \(o.pid)"
                    dziennikPaska.debug("pełny ekran: \(nazwa, privacy: .public) \(NSStringFromRect(o.ramka), privacy: .public)")
                    return true
                case nil: nieWiadomo = true
                case false?: continue
                }
            }
            return nieWiadomo ? nil : false
        }
    }

    /// Pytamy o okno o tej samej ramce co kandydat. Wcześniej wystarczało, że DOWOLNE
    /// okno aplikacji jest pełnoekranowe — a przeglądarka z jednym oknem na pełnym
    /// ekranie i drugim, dużym na pulpicie, chowała pasek na zwykłym pulpicie.
    ///
    /// Najpierw `AXFullScreen` (jedno zapytanie na okno), ramka tylko dla okien
    /// pełnoekranowych. „Nie wiadomo" (`nil`) tylko wtedy, gdy aplikacja nie zdążyła
    /// odpowiedzieć; atrybut nieobsługiwany to zwykłe „nie". Potwierdzona niezgodność
    /// ramki (np. w trakcie animacji) to „nie" — kolejne sprawdzenie to poprawi.
    private static func oknoPelnoekranowe(pid: pid_t, ramka: CGRect) -> Bool? {
        guard AXMenuMirror.isTrusted else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var lista: CFTypeRef?
        let blad = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &lista)
        guard blad == .success, let okna = lista as? [AXUIElement] else {
            return bezOdpowiedzi(blad) ? nil : false
        }
        var nieWiadomo = false
        for w in okna {
            var v: CFTypeRef?
            let e = AXUIElementCopyAttributeValue(w, "AXFullScreen" as CFString, &v)
            guard e == .success else {
                if bezOdpowiedzi(e) { nieWiadomo = true }
                continue
            }
            guard (v as? NSNumber)?.boolValue == true else { continue }
            guard let f = axFrame(w) else { nieWiadomo = true; continue }
            if Reguly.taSamaRamka(f, ramka) { return true }
        }
        return nieWiadomo ? nil : false
    }

    /// Błędy, po których nie wiemy nic o oknie — aplikacja zajęta albo w trakcie zmiany.
    private static func bezOdpowiedzi(_ e: AXError) -> Bool {
        e == .cannotComplete || e == .failure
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
                m.addItem(ActionItem("Nadaj zgodę na Dostępność…", symbol: "lock") {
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
        let r = Rozmieszczanie.shared
        if r.wlaczone && r.wMenuPaska {
            menu.addItem(.separator())
            menu.addItem(r.menu())
        }
        popUpAboveBar(menu, x: x)
    }

    struct AXWindow {
        let element: AXUIElement
        let frame: CGRect
        let title: String
        let minimized: Bool
        /// Numer okna w CGWindowList, gdy system go zdradził.
        let id: CGWindowID?
        let pelnyEkran: Bool
    }

    /// Jedno okno z Dostępności albo `nil`, gdy to paleta, panel czy dymek.
    ///
    /// Zminimalizowane okno zgłasza subrole AXDialog, a nie AXStandardWindow:
    /// sprawdzone na tym samym oknie TextEdit przed minimalizacją, po niej i po
    /// przywróceniu. Sam filtr po subrole wycinałby więc wszystko, co leży w Docku,
    /// czyli dokładnie te okna, których CGWindowList nie umie nazwać.
    static func oknoAX(_ w: AXUIElement) -> AXWindow? {
        let zminimalizowane = axBool(w, kAXMinimizedAttribute) ?? false
        guard zminimalizowane
                || axString(w, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String),
              let frame = axFrame(w) else { return nil }
        return AXWindow(element: w, frame: frame,
                        title: axString(w, kAXTitleAttribute) ?? "",
                        minimized: zminimalizowane,
                        id: PrywatneAPI.numerOkna(w),
                        pelnyEkran: axBool(w, "AXFullScreen") ?? false)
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
        return all.compactMap(Self.oknoAX)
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
            var pid: pid_t = 0
            if AXUIElementGetPid(el, &pid) == .success { zakonczJesliBezOkien(pid: pid) }
        }
    }

    /// Jak w Windows: zamknięcie z podglądu OSTATNIEGO okna zamyka aplikację, więc jej
    /// ikona znika z paska. W macOS Safari, Podgląd czy TextEdit zostają bez okien
    /// uruchomione — i ikona zostawała na pasku, choć użytkownik „zamknął aplikację".
    ///
    /// Sprawdzamy po chwili i kilka razy: okno znika z animacją. Gdy aplikacja zapytała
    /// o zapisanie zmian, okno wciąż jest — wtedy nic nie robimy; tak samo, gdy zostało
    /// jakiekolwiek inne okno (także na innym biurku). Finder zawsze działa, a Varty
    /// nie zamykamy z jej własnego podglądu.
    private static func zakonczJesliBezOkien(pid: pid_t, proba: Int = 0) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.6) {
            guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
                  app.bundleIdentifier != Config.finderBundleID, pid != getpid() else { return }
            if WindowList.windows(pid: pid).isEmpty {
                dziennikPaska.notice("zamknięto ostatnie okno z podglądu — zamykam \(app.localizedName ?? "?", privacy: .public)")
                DispatchQueue.main.async { app.terminate() }
            } else if proba < 2 {
                zakonczJesliBezOkien(pid: pid, proba: proba + 1)
            }
        }
    }

    /// Serwer okien potrafi przyjąć przełączenie na okno z innego biurka i go nie wykonać
    /// (widziane przy wyjściu z pełnego ekranu): klik w ikonę nic nie robił, pomagał dopiero
    /// drugi. Po chwili sprawdzamy, czy okno jest na ekranie, i w razie czego powtarzamy —
    /// raz. Samo przełączenie, bez `przywolaj`: ono wysyła aplikacji „otwórz ponownie",
    /// a przeglądarka potrafi odpowiedzieć na to nowym oknem.
    private static func dopilnujPrzelaczenia(pid: pid_t, id: CGWindowID, przedtem: pid_t?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            guard let app = NSRunningApplication(processIdentifier: pid),
                  Reguly.ponowicPrzelaczenie(naEkranie: WindowList.naEkranie(id), schowana: app.isHidden,
                                             cel: pid, przedtem: przedtem,
                                             teraz: NSWorkspace.shared.frontmostApplication?.processIdentifier)
            else { return }
            dziennikPaska.notice("przełączenie na okno \(id) (\(app.localizedName ?? "?", privacy: .public)) bez skutku — ponawiam")
            DispatchQueue.global(qos: .userInitiated).async {
                PrywatneAPI.przelaczNaOkno(pid: pid, id: id)
            }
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
        let przedtem = NSWorkspace.shared.frontmostApplication?.processIdentifier
        app.unhide()
        // AX i serwer okien to IPC — nie na głównym wątku.
        DispatchQueue.global(qos: .userInitiated).async {
            if let el = w.element {
                if w.minimized {
                    AXUIElementSetAttributeValue(el, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                }
                AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(el, kAXRaiseAction as CFString)
            }
            // Przełączenie na TO okno, razem z jego biurkiem — także pełnoekranowym.
            // Nie potrzebuje Dostępności, więc działa nawet bez elementu.
            let przelaczone = !w.minimized || w.element != nil
                ? PrywatneAPI.przelaczNaOkno(pid: pid, id: w.id) : false
            dziennikPaska.notice("podgląd → okno \(w.id) (\(app.localizedName ?? "?", privacy: .public)): pełny ekran=\(w.pelnyEkran), element=\(w.element != nil), przełączone=\(przelaczone)")
            DispatchQueue.main.async {
                // Aktywacja aplikacji przeniosłaby na biurko jej OSTATNIEGO okna, więc
                // tylko wtedy, gdy przełączenie na okno się nie udało.
                if przelaczone {
                    dopilnujPrzelaczenia(pid: pid, id: w.id, przedtem: przedtem)
                } else {
                    AppModel.shared.przywolaj(app)
                }
                // Po aktywacji jeszcze raz: część aplikacji przy aktywacji wysuwa na wierzch
                // własne „ostatnie" okno i przykrywa nim wybrane.
                if let el = w.element {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
                        AXUIElementPerformAction(el, kAXRaiseAction as CFString)
                    }
                }
            }
        }
    }

    /// Przywołanie aplikacji, której nie widać na tej przestrzeni. Aktywacja nie wyciąga
    /// okien z Docka: przeglądarka zminimalizowana z pełnego ekranu zostawała w Docku
    /// i klik w ikonę nic nie pokazywał. Gdy WSZYSTKIE okna znane Dostępności są
    /// zminimalizowane, przywracamy najpierw jedno z nich (wraca też na pełny ekran).
    /// Stan czytamy świeżo, nie z `AppModel.okna` — ten bywa sprzed 3 sekund.
    ///
    /// Dostępność nie widzi okien z innych przestrzeni, więc sama jej lista nie wystarcza:
    /// Safari z oknem na pełnym ekranie i drugim w Docku wyglądałoby na „same
    /// zminimalizowane" i zamiast przejścia na pełny ekran wyciągalibyśmy okno z Docka.
    /// Dlatego liczymy okna jak cały pasek (CGWindowList + AX) i osobno szukamy okna
    /// wielkości ekranu poza bieżącą przestrzenią, które nie jest tym zminimalizowanym.
    static func przywrocAplikacje(_ app: NSRunningApplication) {
        guard isTrusted else { AppModel.shared.przywolaj(app); return }
        let pid = app.processIdentifier
        let ekrany = ekranyCG            // NSScreen tylko z głównego wątku
        let przedtem = NSWorkspace.shared.frontmostApplication?.processIdentifier
        app.unhide()
        DispatchQueue.global(qos: .userInitiated).async {
            let okna = WindowList.windows(pid: pid)
            let zminimalizowane = Set(okna.filter(\.minimized).map(\.id))
            let pelnoekranoweGdzieIndziej = WindowList.raw(pid: pid).contains { r in
                guard !r.onscreen, !zminimalizowane.contains(r.id),
                      let e = Reguly.ekranOkna(r.frame, ekrany: ekrany) else { return false }
                return Reguly.kandydatNaPelnyEkran(okno: r.frame, ekran: e)
            }
            let tylkoWDocku = !okna.isEmpty && okna.allSatisfy(\.minimized) && !pelnoekranoweGdzieIndziej
            let doPrzywrocenia = tylkoWDocku ? okna.first { $0.element != nil } : nil
            // Okno na innym biurku (np. pełny ekran): przełączamy prosto na nie, jak Dock.
            // CGWindowList podaje okna od najwyżej leżącego, więc pierwsze to ostatnio używane.
            // Bez tego aktywacja wysyłała aplikacji „otwórz ponownie", na co przeglądarka
            // potrafi odpowiedzieć nowym pustym oknem na bieżącym biurku.
            if doPrzywrocenia == nil, let cel = okna.first(where: { !$0.minimized }),
               PrywatneAPI.przelaczNaOkno(pid: pid, id: cel.id) {
                dziennikPaska.notice("ikona → okno \(cel.id) na innym biurku (\(app.localizedName ?? "?", privacy: .public)), pełny ekran=\(cel.pelnyEkran)")
                dopilnujPrzelaczenia(pid: pid, id: cel.id, przedtem: przedtem)
                if let el = cel.element {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
                        AXUIElementPerformAction(el, kAXRaiseAction as CFString)
                    }
                }
                return
            }
            if let w = doPrzywrocenia, let el = w.element {
                AXUIElementSetAttributeValue(el, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
                dziennikPaska.notice("przywracam zminimalizowane okno: \(app.localizedName ?? "?", privacy: .public)")
            }
            DispatchQueue.main.async {
                AppModel.shared.przywolaj(app)
                if let el = doPrzywrocenia?.element {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
                        AXUIElementPerformAction(el, kAXRaiseAction as CFString)
                    }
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
