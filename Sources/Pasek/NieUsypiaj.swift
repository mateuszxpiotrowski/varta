import AppKit
import IOKit.pwr_mgt
import os
import SwiftUI

// MARK: - Nie usypiaj (jak Amphetamine)
//
// Dwa poziomy:
// 1. Blokady uśpienia (IOPMAssertion, jak `caffeinate`): Mac nie zasypia z bezczynności,
//    a ekran — zależnie od ustawienia — gaśnie albo świeci. Bez żadnych uprawnień.
// 2. Także po zamknięciu klapy: systemowe `SleepDisabled` (`pmset disablesleep 1`).
//    Wymaga roota — Varta raz, za hasłem administratora, dopisuje regułę sudo
//    (NieUsypiajReguly), a potem przełącza je przez `sudo -n` bez pytania.
//
// `SleepDisabled` przeżywa Vartę, więc Varta sama po sobie sprząta: przy zamknięciu,
// a gdyby padła — przy następnym starcie (flaga w UserDefaults mówi, że to ona je ustawiła).

private let dziennik = Logger(subsystem: "pl.mateusz.varta", category: "nie-usypiaj")

final class NieUsypiaj: ObservableObject {
    static let shared = NieUsypiaj()

    @Published private(set) var wlaczony = false
    /// `SleepDisabled` ustawione przez Vartę — Mac nie zaśnie po zamknięciu klapy.
    @Published private(set) var klapa = false
    /// Reguła sudo jest — tryb z klapą działa bez pytania o hasło.
    @Published private(set) var zgoda = NieUsypiaj.jestRegula

    private var blokady: [IOPMAssertionID] = []
    /// Szeregowa: polecenia `pmset` wykonują się w kolejności kliknięć.
    private let kolejka = DispatchQueue(label: "pl.mateusz.varta.nie-usypiaj", qos: .userInitiated)
    private static let flagaKlapy = "nieUsypiajUstawilaSleepDisabled"

    private static var jestRegula: Bool { FileManager.default.fileExists(atPath: NieUsypiajReguly.plikReguly) }
    private var ustawionaFlaga: Bool { UserDefaults.standard.bool(forKey: Self.flagaKlapy) }

    private init() {}

    var opis: String {
        NieUsypiajReguly.opis(wlaczony: wlaczony, klapa: klapa, ekranGasnie: Settings.shared.nieUsypiajEkranGasnie)
    }

    // MARK: Włącznik

    func przelacz() { wlaczony ? wylacz() : wlacz() }

    func wlacz() {
        guard !wlaczony else { return }
        wlaczony = true
        zalozBlokady()
        if Settings.shared.nieUsypiajKlapa { ustawKlape(true) }
        dziennik.notice("nie usypiaj: włączone (ekran gaśnie: \(Settings.shared.nieUsypiajEkranGasnie), klapa: \(Settings.shared.nieUsypiajKlapa))")
    }

    func wylacz() {
        guard wlaczony else { return }
        wlaczony = false
        zdejmijBlokady()
        ustawKlape(false)
        dziennik.notice("nie usypiaj: wyłączone")
    }

    /// Ustawienie „Ekran może gasnąć" zmienione — blokady od nowa.
    func zmienionoEkran() {
        guard wlaczony else { return }
        zdejmijBlokady()
        zalozBlokady()
    }

    /// Z menu: tryb „także po zamknięciu klapy". Bez zgody najpierw o nią prosi — od razu,
    /// przy decyzji, a nie przy najbliższym włączeniu.
    func ustawTrybKlapy(_ chce: Bool) {
        guard chce, !zgoda else {
            Settings.shared.nieUsypiajKlapa = chce
            if wlaczony { ustawKlape(chce) }
            return
        }
        poprosOZgode { [weak self] ok in
            guard let self, ok else { return }
            Settings.shared.nieUsypiajKlapa = true
            if self.wlaczony { self.ustawKlape(true) }
        }
    }

    // MARK: Blokady uśpienia

    private func zalozBlokady() {
        var typy = [kIOPMAssertionTypePreventUserIdleSystemSleep]
        if !Settings.shared.nieUsypiajEkranGasnie { typy.append(kIOPMAssertionTypePreventUserIdleDisplaySleep) }
        for typ in typy {
            var id = IOPMAssertionID(0)
            let wynik = IOPMAssertionCreateWithName(typ as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                    "Varta: Nie usypiaj" as CFString, &id)
            if wynik == kIOReturnSuccess {
                blokady.append(id)
            } else {
                dziennik.error("nie usypiaj: blokada \(typ, privacy: .public) — błąd \(wynik)")
            }
        }
    }

    private func zdejmijBlokady() {
        for id in blokady { IOPMAssertionRelease(id) }
        blokady = []
    }

    // MARK: Zamknięta klapa

    /// Bez zgody najpierw o nią prosi; odmowa wyłącza samo ustawienie, a blokady zostają.
    private func ustawKlape(_ wlacz: Bool) {
        guard wlacz else {
            guard klapa || ustawionaFlaga else { return }
            pmset(NieUsypiajReguly.przywrocUsypianie) { [weak self] ok, _ in
                guard let self else { return }
                self.klapa = false
                if ok { UserDefaults.standard.removeObject(forKey: Self.flagaKlapy) }
                else { dziennik.error("nie usypiaj: sudo pmset disablesleep 0 nie przeszło") }
            }
            return
        }
        guard zgoda else {
            poprosOZgode { [weak self] ok in
                guard let self else { return }
                if ok { self.ustawKlape(true) } else { Settings.shared.nieUsypiajKlapa = false }
            }
            return
        }
        // Flaga przed poleceniem: gdyby Varta padła w trakcie, następny start i tak posprząta.
        UserDefaults.standard.set(true, forKey: Self.flagaKlapy)
        pmset(NieUsypiajReguly.wylaczUsypianie) { [weak self] ok, wylaczone in
            guard let self else { return }
            // `pmset -g` potwierdza, że ustawienie naprawdę weszło (gdy w ogóle je pokazuje).
            self.klapa = ok && wylaczone != false && self.wlaczony
            if !ok {
                UserDefaults.standard.removeObject(forKey: Self.flagaKlapy)
                // Reguły już nie ma (usunięta ręcznie) — następnym razem zapytamy od nowa.
                self.zgoda = Self.jestRegula
                dziennik.error("nie usypiaj: sudo pmset disablesleep 1 nie przeszło")
            } else if !self.wlaczony {
                // Wyłączono w trakcie — cofamy od razu.
                self.ustawKlape(false)
            }
        }
    }

    /// `sudo -n pmset …` — nigdy nie pyta o hasło; bez reguły po prostu się nie uda.
    /// Drugi argument: `SleepDisabled` odczytane potem z `pmset -g`.
    private func pmset(_ polecenie: [String], gotowe: @escaping (Bool, Bool?) -> Void) {
        kolejka.async {
            let ok = Self.uruchom("/usr/bin/sudo", ["-n"] + polecenie).ok
            let stan = Self.uruchom("/usr/bin/pmset", ["-g"]).wyjscie.flatMap(NieUsypiajReguly.usypianieWylaczone)
            DispatchQueue.main.async { gotowe(ok, stan) }
        }
    }

    private static func uruchom(_ program: String, _ argumenty: [String]) -> (ok: Bool, wyjscie: String?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = argumenty
        let rura = Pipe()
        p.standardOutput = rura
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (false, nil) }
        let dane = rura.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(data: dane, encoding: .utf8))
    }

    private func poprosOZgode(gotowe: @escaping (Bool) -> Void) {
        // Po zamknięciu menu, z którego przyszło kliknięcie.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let a = NSAlert()
            a.messageText = "Nie usypiać także po zamknięciu klapy?"
            a.informativeText = """
                Po zamknięciu klapy macOS usypia Maca, a powstrzymać to może tylko ustawienie \
                systemowe (pmset disablesleep), zmieniane przez administratora. Varta raz, za Twoim \
                hasłem, doda regułę, która pozwala jej bez hasła wyłącznie wyłączać i przywracać \
                usypianie. Zgodę cofniesz w tym samym menu.

                Zamknięty, pracujący Mac w torbie albo pod przykryciem mocno się nagrzewa i szybko \
                rozładowuje — z tego trybu korzystaj na biurku, najlepiej na zasilaczu.
                """
            a.addButton(withTitle: "Dalej…")
            a.addButton(withTitle: "Anuluj")
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { gotowe(false); return }
            guard let skrypt = NieUsypiajReguly.skryptInstalacji(uzytkownik: NSUserName()) else {
                dziennik.error("nie usypiaj: nazwa użytkownika nie nadaje się do reguły sudo")
                gotowe(false)
                return
            }
            self.jakoAdministrator(skrypt, pytanie: "Varta chce dodać regułę, dzięki której Mac nie zaśnie po zamknięciu klapy.") { [weak self] ok in
                guard let self else { return }
                self.zgoda = ok && Self.jestRegula
                dziennik.notice("nie usypiaj: zgoda administratora \(self.zgoda ? "dodana" : "nie dodana", privacy: .public)")
                gotowe(self.zgoda)
            }
        }
    }

    /// Sprawdza, czy reguła sudo wciąż jest (np. dla zakładki Zgody).
    func odswiezZgode() {
        if zgoda != Self.jestRegula { zgoda = Self.jestRegula }
    }

    /// Cofa zgodę: usypianie wraca, reguła sudo znika (znowu za hasłem administratora).
    /// Z Ustawień Varty → Zgody.
    func cofnijZgode() {
        jakoAdministrator(NieUsypiajReguly.skryptUsuniecia,
                          pytanie: "Varta chce usunąć swoją regułę dotyczącą usypiania Maca.") { [weak self] ok in
            guard let self else { return }
            if ok {
                self.klapa = false
                UserDefaults.standard.removeObject(forKey: Self.flagaKlapy)
                Settings.shared.nieUsypiajKlapa = false
            }
            self.zgoda = Self.jestRegula
            dziennik.notice("nie usypiaj: cofnięcie zgody \(ok ? "udane" : "przerwane", privacy: .public)")
        }
    }

    /// Skrypt jako root przez `osascript` — hasło wpisuje się w systemowym oknie macOS.
    private func jakoAdministrator(_ skrypt: String, pytanie: String, gotowe: @escaping (Bool) -> Void) {
        let tekst = NieUsypiajReguly.appleScript(skrypt, pytanie: pytanie)
        kolejka.async {
            let ok = Self.uruchom("/usr/bin/osascript", ["-e", tekst]).ok
            DispatchQueue.main.async { gotowe(ok) }
        }
    }

    // MARK: Sprzątanie

    /// Przy starcie Varty: jeśli poprzednio ustawiła `SleepDisabled` i nie zdążyła go
    /// cofnąć (padła, odcięto prąd), usypianie wraca.
    func posprzatajPoPoprzednim() {
        zgoda = Self.jestRegula
        guard ustawionaFlaga else { return }
        dziennik.notice("nie usypiaj: przywracam usypianie po poprzednim uruchomieniu")
        pmset(NieUsypiajReguly.przywrocUsypianie) { ok, _ in
            if ok { UserDefaults.standard.removeObject(forKey: Self.flagaKlapy) }
        }
    }

    /// Przy zamknięciu Varty — od razu, bez kolejki: proces zaraz się skończy.
    func przywrocPrzyZamknieciu() {
        zdejmijBlokady()
        guard klapa || ustawionaFlaga else { return }
        if Self.uruchom("/usr/bin/sudo", ["-n"] + NieUsypiajReguly.przywrocUsypianie).ok {
            UserDefaults.standard.removeObject(forKey: Self.flagaKlapy)
        }
    }
}

/// Tabletka w zasobniku: pełna, gdy Mac ma nie zasypiać. Menu — włącznik i ustawienia.
struct NieUsypiajButton: View {
    @ObservedObject private var stan = NieUsypiaj.shared

    var body: some View {
        ZasobnikPrzycisk(help: stan.opis, menu: { Zasobnik.menuNieUsypiaj() }) {
            Image(systemName: stan.wlaczony ? "pill.fill" : "pill")
                .foregroundStyle(stan.wlaczony ? Color.accentColor : Color.primary)
                .frame(width: 22)
        }
    }
}

extension Zasobnik {
    static func menuNieUsypiaj() -> NSMenu {
        let n = NieUsypiaj.shared
        let s = Settings.shared
        let m = NSMenu()
        let stan = NSMenuItem(title: n.opis, action: nil, keyEquivalent: "")
        stan.isEnabled = false
        m.addItem(stan)
        m.addItem(.separator())

        let wlacznik = ActionItem("Nie usypiaj", symbol: "pill") { n.przelacz() }
        wlacznik.state = n.wlaczony ? .on : .off
        m.addItem(wlacznik)

        let ekran = ActionItem("Ekran może gasnąć", symbol: "display") { s.nieUsypiajEkranGasnie.toggle() }
        ekran.state = s.nieUsypiajEkranGasnie ? .on : .off
        m.addItem(ekran)

        // Bez zgody „…" — kliknięcie najpierw o nią zapyta.
        let zKlapa = s.nieUsypiajKlapa && n.zgoda
        let klapa = ActionItem("Także po zamknięciu klapy" + (n.zgoda ? "" : "…"), symbol: "laptopcomputer") {
            n.ustawTrybKlapy(!zKlapa)
        }
        klapa.state = zKlapa ? .on : .off
        m.addItem(klapa)
        // Zgodę administratora cofa się w Ustawieniach Varty → Zgody, razem z resztą zgód.
        return m
    }
}
