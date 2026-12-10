import AppKit
import ApplicationServices

// MARK: - Rozmieszczanie okien: wykonanie przez Dostępność

/// Przestawia aktywne okno aktywnej aplikacji. Wszystko przez Dostępność (tę samą
/// zgodę, z której korzysta pasek) — innego publicznego sposobu na cudze okno nie ma.
final class Wykonawca {
    static let shared = Wykonawca()

    /// AX to synchroniczne IPC do obcej aplikacji; zajęta potrafi nie odpowiadać przez
    /// chwilę, więc nigdy na głównym wątku. Kolejka szeregowa: szybko naciśnięte skróty
    /// wykonują się po kolei, a nie przeplatają.
    private let kolejka = DispatchQueue(label: "pl.mateusz.varta.rozmieszczanie", qos: .userInteractive)

    private struct Wpis {
        let okno: AXUIElement
        let ramka: CGRect
    }
    private var historia: [Wpis] = []
    private var ponowienia: [Wpis] = []

    /// Ostatnie użycie akcji z krokami — tylko na kolejce `kolejka`.
    private var ostatni: (okno: AXUIElement, klucz: String, pamiec: Geometria.Pamiec)?

    func wykonaj(_ a: AkcjaOkna) {
        if let s = a.specjalna {
            wykonaj(specjalna: s)
        } else {
            wykonaj(kroki: a.kroki, klucz: a.id, zawszeCykl: a.zawszeCykl)
        }
    }

    /// `klucz` rozróżnia akcje w pamięci cyklu (identyfikator akcji albo układu).
    func wykonaj(kroki: [Prostokat], klucz: String, zawszeCykl: Bool = false) {
        let r = Rozmieszczanie.shared
        let odstep = CGFloat(r.odstep), cykl = r.cykl || zawszeCykl
        var krok = 0
        var cel = CGRect.zero
        przestaw({ [weak self] okno, obecna, obszar, _ in
            let pamiec = self?.ostatni.flatMap { o in
                CFEqual(o.okno, okno) && o.klucz == klucz ? o.pamiec : nil
            }
            guard let i = Geometria.indeksKroku(kroki, obecna: obecna, obszar: obszar, odstep: odstep,
                                                cykl: cykl, pamiec: pamiec) else { return nil }
            krok = i
            cel = Geometria.ramka(kroki[i], w: obszar, odstep: odstep)
            return cel
        }, po: { [weak self] okno in
            let stoi = axFrame(okno) ?? cel
            self?.ostatni = (okno, klucz, Geometria.Pamiec(krok: krok, cel: cel, po: stoi))
        })
    }

    func wykonaj(specjalna s: Specjalna) {
        let odstep = CGFloat(Rozmieszczanie.shared.odstep)
        switch s {
        case .cofnij: cofnij(); return
        case .ponow: ponow(); return
        default: break
        }
        przestaw { _, obecna, obszar, obszary in
            switch s {
            case .wysrodkuj: return Geometria.wysrodkuj(obecna, w: obszar)
            case .maksWysokosc: return Geometria.pelnaWysokosc(obecna, w: obszar, odstep: odstep)
            case .wieksze: return Geometria.zmienRozmiar(obecna, w: obszar, wieksze: true)
            case .mniejsze: return Geometria.zmienRozmiar(obecna, w: obszar, wieksze: false)
            case .nastepnyEkran, .poprzedniEkran:
                guard let cel = Geometria.sasiedniEkran(obszar, ekrany: obszary, nastepny: s == .nastepnyEkran)
                else { return nil }
                return Geometria.przeniesNaEkran(obecna, z: obszar, na: cel)
            case .cofnij, .ponow: return nil
            }
        }
    }

    // MARK: Wspólna ścieżka

    /// Obszary robocze ekranów (bez paska menu i miejsca na pasek Varty) we współrzędnych
    /// Dostępności. Czytane na głównym wątku, bo NSScreen.
    private static func obszaryRobocze() -> [CGRect] {
        let glowny = barScreenFrame
        let wszystkie = Settings.shared.allScreens
        return NSScreen.screens.map { s in
            // Pasek stoi na ekranie głównym, a z „Pasek na wszystkich monitorach" — na każdym.
            let pasek: CGFloat? = s.frame == glowny || wszystkie ? Config.barHeight : nil
            let v = Geometria.bezPaska(widoczny: s.visibleFrame, ekran: s.frame, wysokoscPaska: pasek)
            return Reguly.ramkaCG(v, wysokoscGlownego: glowny.height)
        }
    }

    /// Znajduje aktywne okno, liczy nową ramkę i ją ustawia. `oblicz` dostaje okno, jego
    /// obecną ramkę, obszar roboczy ekranu, na którym leży, i obszary wszystkich ekranów;
    /// `po` — okno już po przestawieniu.
    private func przestaw(_ oblicz: @escaping (AXUIElement, CGRect, CGRect, [CGRect]) -> CGRect?,
                          po: ((AXUIElement) -> Void)? = nil) {
        guard AXIsProcessTrusted() else { poprosOZgode(); return }
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let pid = app.processIdentifier
        let obszary = Self.obszaryRobocze()
        kolejka.async { [weak self] in
            guard let self, let okno = Self.aktywneOkno(pid: pid) else { NSSound.beep(); return }
            // Okno na pełnym ekranie ma własne biurko i stały rozmiar — przestawianie
            // go nie ma sensu, a próba potrafi wyrzucić aplikację z pełnego ekranu.
            if axBool(okno, "AXFullScreen") == true { NSSound.beep(); return }
            guard let obecna = axFrame(okno) else { NSSound.beep(); return }
            let obszar = Self.obszar(dla: obecna, wsrod: obszary)
            guard let nowa = oblicz(okno, obecna, obszar, obszary) else { NSSound.beep(); return }
            self.historia.append(Wpis(okno: okno, ramka: obecna))
            if self.historia.count > 50 { self.historia.removeFirst() }
            self.ponowienia.removeAll()
            Self.ustaw(okno, pid: pid, ramka: nowa)
            po?(okno)
        }
    }

    private static func aktywneOkno(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        return axElement(app, kAXFocusedWindowAttribute) ?? axElement(app, kAXMainWindowAttribute)
    }

    /// Ekran z największą częścią okna — okno na styku dwóch monitorów należy do tego,
    /// na którym widać go więcej.
    private static func obszar(dla okno: CGRect, wsrod obszary: [CGRect]) -> CGRect {
        func wspolne(_ e: CGRect) -> CGFloat {
            let c = e.intersection(okno)
            return c.isNull ? 0 : c.width * c.height
        }
        return obszary.max { wspolne($0) < wspolne($1) } ?? obszary.first ?? .zero
    }

    /// Najpierw położenie, potem rozmiar, potem jeszcze raz położenie: przy przenoszeniu
    /// na mniejszy monitor aplikacja przycina rozmiar do ekranu, na którym okno akurat
    /// stoi, a część z nich po zmianie rozmiaru przesuwa okno sama.
    ///
    /// Chrome, Electron i inne z włączonym „AXEnhancedUserInterface" animują każdą
    /// zmianę i gubią kolejne — na czas przestawiania wyłączamy, potem przywracamy.
    private static func ustaw(_ okno: AXUIElement, pid: pid_t, ramka: CGRect) {
        let app = AXUIElementCreateApplication(pid)
        let wzbogacone = axBool(app, "AXEnhancedUserInterface") == true
        if wzbogacone { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        defer {
            if wzbogacone { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
        }
        var p = ramka.origin
        var s = ramka.size
        guard let pozycja = AXValueCreate(.cgPoint, &p), let rozmiar = AXValueCreate(.cgSize, &s) else { return }
        AXUIElementSetAttributeValue(okno, kAXPositionAttribute as CFString, pozycja)
        AXUIElementSetAttributeValue(okno, kAXSizeAttribute as CFString, rozmiar)
        AXUIElementSetAttributeValue(okno, kAXPositionAttribute as CFString, pozycja)
    }

    // MARK: Historia

    private func cofnij() {
        kolejka.async { [weak self] in
            guard let self, let w = self.historia.popLast() else { NSSound.beep(); return }
            if let teraz = axFrame(w.okno) { self.ponowienia.append(Wpis(okno: w.okno, ramka: teraz)) }
            var pid: pid_t = 0
            AXUIElementGetPid(w.okno, &pid)
            Self.ustaw(w.okno, pid: pid, ramka: w.ramka)
        }
    }

    private func ponow() {
        kolejka.async { [weak self] in
            guard let self, let w = self.ponowienia.popLast() else { NSSound.beep(); return }
            if let teraz = axFrame(w.okno) { self.historia.append(Wpis(okno: w.okno, ramka: teraz)) }
            var pid: pid_t = 0
            AXUIElementGetPid(w.okno, &pid)
            Self.ustaw(w.okno, pid: pid, ramka: w.ramka)
        }
    }

    private func poprosOZgode() {
        let opcje = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opcje)
    }
}
