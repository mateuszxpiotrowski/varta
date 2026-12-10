import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Przeciąganie aplikacji na pasek i z paska
//
// Jak w Docku: aplikację z Findera albo z menu Start przypina się, upuszczając ją na pasek —
// w miejscu upuszczenia (przed ikoną, na którą trafiła, albo na końcu przypiętych, gdy
// trafiła w puste miejsce). Przypiętą ikonę odpina się, wyciągając ją z paska i puszczając
// wyżej; w drodze przy kursorze stoi „Odepnij z paska". Kolejność liczy
// `KolejnoscPrzypietych` (Reguly.swift), a przypięcie i odpięcie — AppModel.
//
// Przeciąganie wewnątrz Varty niesie własny typ, widoczny tylko dla niej. Wcześniej niosło
// tekst ścieżki — upuszczony na biurko tworzył wycinek tekstu, a nieudane przeciągnięcie
// zostawiało `dragging` ustawione i następny plik z Findera upuszczony na ikonę zamiast się
// otworzyć, przestawiał ikony.

extension UTType {
    /// Aplikacja przeciągana wewnątrz Varty (pasek, menu Start). Zadeklarowany w Info.plist.
    static let przeciaganaAplikacja = UTType(exportedAs: "pl.mateusz.varta.przeciagana-aplikacja", conformingTo: .data)
    /// Co przyjmują cele na pasku i w menu Start.
    static let doPaska: [UTType] = [.przeciaganaAplikacja, .fileURL]
}

/// Skąd ruszyło przeciąganie: tylko ikonę z paska wolno odpiąć, puszczając ją poza nim.
enum ZrodloPrzeciagania { case pasek, start }

final class Przeciaganie {
    static let shared = Przeciaganie()

    private var timer: Timer?
    /// Przeciągana jest przypięta ikona z paska — tylko taką puszczenie nad paskiem odpina.
    private var mozeOdpiac = false
    private var etykieta: NSPanel?
    /// Odstęp nad paskiem, od którego puszczenie odpina — kilka punktów nad nim to jeszcze
    /// niecelne trafienie w pasek, nie decyzja.
    private static let marginesOdpiecia: CGFloat = 24

    /// Dostawca dla przeciąganej aplikacji. Zaczyna śledzić mysz: SwiftUI nie mówi, gdzie
    /// przeciąganie się skończyło, gdy żaden cel go nie przyjął.
    func rozpocznij(_ url: URL, z zrodlo: ZrodloPrzeciagania) -> NSItemProvider {
        AppModel.shared.dragging = url
        mozeOdpiac = zrodlo == .pasek && AppModel.shared.isPinned(url)
        sledz()
        let p = NSItemProvider()
        p.registerDataRepresentation(forTypeIdentifier: UTType.przeciaganaAplikacja.identifier,
                                     visibility: .ownProcess) { gotowe in
            gotowe(Data(url.path.utf8), nil)
            return nil
        }
        p.suggestedName = url.deletingPathExtension().lastPathComponent
        return p
    }

    /// Czy punkt (współrzędne ekranu, AppKit) leży wyraźnie nad paskiem, a nie nad menu Start.
    static func nadPaskiem(_ p: NSPoint) -> Bool {
        if let start = StartMenu.shared.ramka, start.contains(p) { return false }
        guard let ekran = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return true }
        return p.y > ekran.frame.minY + Config.barHeight + marginesOdpiecia
    }

    // MARK: Śledzenie myszy

    private func sledz() {
        timer?.invalidate()
        // W trybie `.common`: w trakcie przeciągania pętla działa w trybie śledzenia zdarzeń,
        // w którym zwykły timer nie tyka.
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.krok() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func krok() {
        let p = NSEvent.mouseLocation
        let odpiecie = mozeOdpiac && Self.nadPaskiem(p)
        if NSEvent.pressedMouseButtons & 1 != 0 {
            if odpiecie { pokazEtykiete(przy: p) } else { schowajEtykiete() }
            return
        }
        timer?.invalidate()
        timer = nil
        schowajEtykiete()
        // Mysz puszczona. Cel na pasku albo w menu Start przejmuje przeciąganie (i zeruje
        // `dragging`) chwilę po puszczeniu — dajemy mu ten czas.
        guard let url = AppModel.shared.dragging else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let m = AppModel.shared
            guard let teraz = m.dragging, teraz == url else { return }   // przejął je cel upuszczenia
            m.dragging = nil
            if odpiecie, m.isPinned(url) {
                dziennikPaska.notice("odpięto przeciągnięciem: \(url.lastPathComponent, privacy: .public)")
                m.odepnij(url)
            }
        }
    }

    // MARK: „Odepnij z paska" przy kursorze

    private func pokazEtykiete(przy p: NSPoint) {
        let panel = etykieta ?? zrobEtykiete()
        etykieta = panel
        let r = panel.frame
        // Pod prawym dolnym rogiem obrazka przeciąganej ikony — nie zasłania go.
        panel.setFrameOrigin(NSPoint(x: p.x + 20, y: p.y - r.height - 18))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func schowajEtykiete() {
        etykieta?.orderOut(nil)
    }

    private func zrobEtykiete() -> NSPanel {
        let widok = HStack(spacing: 5) {
            Image(systemName: "pin.slash.fill")
            Text("Odepnij z paska")
        }
        .font(.system(size: 11.5, weight: .medium))
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(VisualEffect(material: .popover, cornerRadius: 12))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        let rozmiar = NSHostingView(rootView: widok).fittingSize
        let p = makePanel(NSPanel.self, contentRect: NSRect(origin: .zero, size: rozmiar),
                          level: .popUpMenu, behavior: [.canJoinAllSpaces, .transient, .ignoresCycle],
                          root: widok)
        p.ignoresMouseEvents = true
        return p
    }
}

extension AppModel {
    /// Przypina aplikację przed ikoną `cel` (albo na końcu przypiętych); już przypiętą
    /// przenosi w to miejsce.
    func przypnij(_ url: URL, przed cel: URL?) {
        pinned = KolejnoscPrzypietych.wstaw(pinned, url, przed: cel) { self.same($0, $1) }
        savePins()
    }

    func odepnij(_ url: URL) {
        guard isPinned(url) else { return }
        togglePin(url)
    }

    /// Pliki upuszczone na pasek z zewnątrz (Finder). Aplikacje przypina przed `przed`;
    /// pozostałe pliki otwiera aplikacją z ikony `naIkone` — gdy upadły na ikonę.
    /// `false` — nie było czego przyjąć.
    func upuszczone(_ providers: [NSItemProvider], naIkone item: TaskItem?, przed: URL?) -> Bool {
        let plikowe = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !plikowe.isEmpty else { return false }
        var urls: [URL] = []
        let grupa = DispatchGroup()
        for p in plikowe {
            grupa.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    if let url, url.isFileURL { urls.append(url) }
                    grupa.leave()
                }
            }
        }
        grupa.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let aplikacje = urls.filter(KolejnoscPrzypietych.czyAplikacja)
            for a in aplikacje { self.przypnij(a, przed: przed) }
            let pliki = urls.filter { !KolejnoscPrzypietych.czyAplikacja($0) }
            if !pliki.isEmpty, let item, let aplikacja = item.app?.bundleURL ?? item.url {
                NSWorkspace.shared.open(pliki, withApplicationAt: aplikacja,
                                        configuration: NSWorkspace.OpenConfiguration())
            }
        }
        return true
    }
}
