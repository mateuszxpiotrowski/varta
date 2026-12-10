import AppKit
import Combine
import Carbon.HIToolbox

// MARK: - Rozmieszczanie okien: ustawienia, skróty, własne układy

/// Układ zdefiniowany przez użytkownika w edytorze.
struct WlasnyUklad: Codable, Identifiable, Hashable {
    var id = UUID()
    var nazwa: String
    /// Jeden krok to zwykły układ; kilka — kolejne naciśnięcia przechodzą po nich w kółko.
    var kroki: [Prostokat]
}

/// Ustawienia i stan funkcji „jak Spectacle". Jedno źródło dla edytora, menu na pasku
/// i rejestracji skrótów; każda zmiana zapisuje się i przerejestrowuje skróty.
final class Rozmieszczanie: ObservableObject {
    static let shared = Rozmieszczanie()

    @Published var wlaczone: Bool { didSet { zmiana() } }
    /// Odstęp między oknami i od krawędzi ekranu, w punktach.
    @Published var odstep: Double { didSet { zapisz() } }
    /// Ponowne naciśnięcie przechodzi do kolejnego kroku (½ → ⅔ → ⅓).
    @Published var cykl: Bool { didSet { zapisz() } }
    /// Akcje także w menu aplikacji na pasku (klik w nazwę aktywnej aplikacji).
    @Published var wMenuPaska: Bool { didSet { zapisz() } }
    /// Skróty: identyfikator akcji wbudowanej albo `UUID` własnego układu → skrót.
    @Published var skroty: [String: Skrot] { didSet { zmiana() } }
    @Published var wlasne: [WlasnyUklad] { didSet { zmiana() } }
    /// Gęstość siatki w edytorze własnych układów.
    @Published var kolumny: Int { didSet { zapisz() } }
    @Published var wiersze: Int { didSet { zapisz() } }

    /// Skróty, których system nie przyjął (zajęte przez inną aplikację).
    @Published private(set) var odrzucone: Set<String> = []

    private var numery: [UInt32] = []
    private var wczytywanie = true
    private static let klucz = "rozmieszczanieOkien"

    private struct Zapis: Codable {
        var wlaczone: Bool
        var odstep: Double
        var cykl: Bool
        var wMenuPaska: Bool
        var skroty: [String: Skrot]
        var wlasne: [WlasnyUklad]
        var kolumny: Int
        var wiersze: Int
        var wersja: Int?
    }

    /// 2 — dodane główne akcje „W lewo" / „W prawo".
    private static let wersja = 2

    private init() {
        let z = UserDefaults.standard.data(forKey: Self.klucz)
            .flatMap { try? JSONDecoder().decode(Zapis.self, from: $0) }
        wlaczone = z?.wlaczone ?? true
        odstep = z?.odstep ?? 0
        cykl = z?.cykl ?? true
        wMenuPaska = z?.wMenuPaska ?? true
        skroty = z?.skroty ?? Self.zestawVarta
        // Układy bez kroków (mógł je zapisać import sprzed sprawdzania) odpadają —
        // edytor by się na nich wywrócił.
        wlasne = (z?.wlasne ?? []).compactMap { u in
            Geometria.krokiZPliku(u.kroki).map { var u = u; u.kroki = $0; return u }
        }
        kolumny = z?.kolumny ?? 12
        wiersze = z?.wiersze ?? 6
        // Ustawienia zapisane przed dodaniem głównych akcji dostają ich skróty, o ile
        // kombinacja jest wolna — nie odbieramy jej niczemu, co użytkownik ustawił sam.
        if let z, (z.wersja ?? 1) < 2 {
            for id in ["wLewo", "wPrawo"] where skroty[id] == nil {
                if let s = Self.zestawVarta[id], !skroty.values.contains(s) { skroty[id] = s }
            }
        }
        wczytywanie = false
        if z != nil && (z?.wersja ?? 1) < Self.wersja { zapisz() }
    }

    private func zapisz() {
        guard !wczytywanie else { return }
        let z = Zapis(wlaczone: wlaczone, odstep: odstep, cykl: cykl, wMenuPaska: wMenuPaska,
                      skroty: skroty, wlasne: wlasne, kolumny: kolumny, wiersze: wiersze,
                      wersja: Self.wersja)
        if let d = try? JSONEncoder().encode(z) { UserDefaults.standard.set(d, forKey: Self.klucz) }
    }

    private func zmiana() {
        zapisz()
        guard !wczytywanie else { return }
        // Po bieżącym obiegu: @Published zgłasza zmianę przed zapisem wartości.
        DispatchQueue.main.async { [weak self] in self?.zarejestruj() }
    }

    // MARK: Skróty

    /// Przy starcie aplikacji i po każdej zmianie.
    func zarejestruj() {
        numery.forEach { SkrotyGlobalne.shared.wyrejestruj($0) }
        numery = []
        var odrzucone = Set<String>()
        if wlaczone {
            for (id, skrot) in skroty where konflikt(id) == nil {
                guard let akcja = akcjaDla(id) else { continue }
                if let n = SkrotyGlobalne.shared.zarejestruj(skrot, akcja: akcja) {
                    numery.append(n)
                } else {
                    odrzucone.insert(id)
                }
            }
        }
        if odrzucone != self.odrzucone { self.odrzucone = odrzucone }
    }

    private func akcjaDla(_ id: String) -> (() -> Void)? {
        if let a = Uklady.akcja(id) { return { Wykonawca.shared.wykonaj(a) } }
        if let u = wlasne.first(where: { $0.id.uuidString == id }) {
            return { [weak self] in
                // Świeża wersja układu — mógł się zmienić od rejestracji.
                let aktualny = self?.wlasne.first { $0.id == u.id } ?? u
                Wykonawca.shared.wykonaj(kroki: aktualny.kroki, klucz: u.id.uuidString)
            }
        }
        return nil
    }

    /// Nazwa akcji (albo skrótu menu Start czy przełącznika okien), która ma ten sam skrót co `id`.
    /// Pierwsza w kolejności wygrywa, kolejne czekają, aż użytkownik to rozstrzygnie.
    func konflikt(_ id: String) -> String? {
        guard let s = skroty[id] else { return nil }
        if let start = Settings.shared.hotKey.binding, start.code == s.kod, start.modifiers == s.modyfikatory {
            return "menu Start"
        }
        if Settings.shared.przelacznikOkien.skroty.contains(s) { return "przełącznik okien" }
        if ZamiastSpotlight.skroty.contains(s) { return "menu Start (zamiast Spotlight)" }
        let moj = kolejnosc.firstIndex(of: id) ?? kolejnosc.count
        return kolejnosc.prefix(moj).first { skroty[$0] == s }.map(nazwa)
    }

    /// Wszystkie akcje w kolejności edytora — od niej zależy, kto wygrywa konflikt.
    var kolejnosc: [String] { Uklady.wbudowane.map(\.id) + wlasne.map(\.id.uuidString) }

    func nazwa(_ id: String) -> String {
        Uklady.akcja(id)?.nazwa ?? wlasne.first { $0.id.uuidString == id }?.nazwa ?? id
    }

    // MARK: Zestawy

    private static let co = controlKey | optionKey
    /// Domyślny: dwa główne skróty ⌥⌘← / ⌥⌘→ (cykl podziałów po jednej stronie ekranu),
    /// reszta na ⌃⌥, jak w Rectangle. ⌥⌘←/→ zabiera przeglądarkom przełączanie kart —
    /// to wybór użytkownika; karty przełącza też ⌃⇥.
    static let zestawVarta: [String: Skrot] = [
        "wLewo": Skrot(kVK_LeftArrow, optionKey | cmdKey), "wPrawo": Skrot(kVK_RightArrow, optionKey | cmdKey),
        "lewaPolowa": Skrot(kVK_LeftArrow, co), "prawaPolowa": Skrot(kVK_RightArrow, co),
        "gornaPolowa": Skrot(kVK_UpArrow, co), "dolnaPolowa": Skrot(kVK_DownArrow, co),
        "lewaGorna": Skrot(kVK_ANSI_U, co), "prawaGorna": Skrot(kVK_ANSI_I, co),
        "lewaDolna": Skrot(kVK_ANSI_J, co), "prawaDolna": Skrot(kVK_ANSI_K, co),
        "lewaTrzecia": Skrot(kVK_ANSI_D, co), "srodkowaTrzecia": Skrot(kVK_ANSI_F, co),
        "prawaTrzecia": Skrot(kVK_ANSI_G, co), "leweDwieTrzecie": Skrot(kVK_ANSI_E, co),
        "praweDwieTrzecie": Skrot(kVK_ANSI_T, co),
        "maksymalizuj": Skrot(kVK_Return, co), "prawieCaly": Skrot(kVK_Return, co | shiftKey),
        "wysrodkuj": Skrot(kVK_ANSI_C, co), "maksWysokosc": Skrot(kVK_UpArrow, co | shiftKey),
        "wieksze": Skrot(kVK_ANSI_Equal, co), "mniejsze": Skrot(kVK_ANSI_Minus, co),
        "nastepnyEkran": Skrot(kVK_RightArrow, co | cmdKey), "poprzedniEkran": Skrot(kVK_LeftArrow, co | cmdKey),
        "cofnij": Skrot(kVK_ANSI_Z, co), "ponow": Skrot(kVK_ANSI_Z, co | shiftKey),
    ]

    /// Domyślne skróty Spectacle — dla przyzwyczajonych.
    static let zestawSpectacle: [String: Skrot] = [
        "wysrodkuj": Skrot(kVK_ANSI_C, optionKey | cmdKey), "maksymalizuj": Skrot(kVK_ANSI_F, optionKey | cmdKey),
        "lewaPolowa": Skrot(kVK_LeftArrow, optionKey | cmdKey), "prawaPolowa": Skrot(kVK_RightArrow, optionKey | cmdKey),
        "gornaPolowa": Skrot(kVK_UpArrow, optionKey | cmdKey), "dolnaPolowa": Skrot(kVK_DownArrow, optionKey | cmdKey),
        "lewaGorna": Skrot(kVK_LeftArrow, controlKey | cmdKey), "lewaDolna": Skrot(kVK_LeftArrow, controlKey | shiftKey | cmdKey),
        "prawaGorna": Skrot(kVK_RightArrow, controlKey | cmdKey), "prawaDolna": Skrot(kVK_RightArrow, controlKey | shiftKey | cmdKey),
        "nastepnyEkran": Skrot(kVK_RightArrow, co | cmdKey), "poprzedniEkran": Skrot(kVK_LeftArrow, co | cmdKey),
        "nastepnaTrzecia": Skrot(kVK_RightArrow, co), "poprzedniaTrzecia": Skrot(kVK_LeftArrow, co),
        "wieksze": Skrot(kVK_RightArrow, co | shiftKey), "mniejsze": Skrot(kVK_LeftArrow, co | shiftKey),
        "cofnij": Skrot(kVK_ANSI_Z, optionKey | cmdKey), "ponow": Skrot(kVK_ANSI_Z, optionKey | shiftKey | cmdKey),
    ]

    /// Podmienia skróty akcji wbudowanych; skróty własnych układów zostają.
    func uzyjZestawu(_ zestaw: [String: Skrot]) {
        var nowe = skroty.filter { k, _ in Uklady.akcja(k) == nil }
        for (k, v) in zestaw { nowe[k] = v }
        skroty = nowe
    }

    func wyczyscWbudowane() {
        skroty = skroty.filter { k, _ in Uklady.akcja(k) == nil }
    }

    // MARK: Własne układy

    func dodajUklad(_ u: WlasnyUklad) { wlasne.append(u) }

    func usunUklad(_ id: UUID) {
        wlasne.removeAll { $0.id == id }
        skroty[id.uuidString] = nil
    }

    /// Plik z własnymi układami i ich skrótami — do przeniesienia na inny komputer.
    struct PlikUkladow: Codable {
        var uklady: [WlasnyUklad]
        var skroty: [String: Skrot]
    }

    func eksport() -> Data? {
        let s = skroty.filter { k, _ in wlasne.contains { $0.id.uuidString == k } }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(PlikUkladow(uklady: wlasne, skroty: s))
    }

    /// Dokłada układy z pliku; te o tym samym identyfikatorze podmienia. Plik może pochodzić
    /// od kogoś innego albo być poprawiany ręcznie, więc sprawdzamy to, czego pilnuje edytor:
    /// układ ma od 1 do 8 kroków, a skrót ma ⌃/⌥/⌘ (albo jest klawiszem funkcyjnym) —
    /// sama litera zabrałaby ją każdemu polu tekstowemu w systemie. Skróty tylko dla
    /// układów z tego pliku, jak w `eksport` — nie dla wbudowanych akcji.
    @discardableResult
    func importuj(_ d: Data) -> Int {
        guard let p = try? JSONDecoder().decode(PlikUkladow.self, from: d) else { return 0 }
        var w = wlasne
        var wczytane: Set<String> = []
        for u in p.uklady {
            guard let kroki = Geometria.krokiZPliku(u.kroki) else { continue }
            var u = u
            u.kroki = kroki
            wczytane.insert(u.id.uuidString)
            if let i = w.firstIndex(where: { $0.id == u.id }) { w[i] = u } else { w.append(u) }
        }
        var s = skroty
        for (k, v) in p.skroty where wczytane.contains(k) && v.bezpieczny { s[k] = v }
        wlasne = w
        skroty = s
        return wczytane.count
    }

    // MARK: Menu na pasku

    /// Podmenu „Rozmieść okno" — te same akcje co skróty, dla myszy.
    func menu() -> NSMenuItem {
        let glowne = NSMenuItem(title: "Rozmieść okno", action: nil, keyEquivalent: "")
        glowne.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)
        let m = NSMenu()
        var poprzednia: String?
        for a in Uklady.wbudowane {
            if let p = poprzednia, p != a.grupa { m.addItem(.separator()) }
            poprzednia = a.grupa
            m.addItem(ActionItem(tytul(a.nazwa, a.id)) { Wykonawca.shared.wykonaj(a) })
        }
        if !wlasne.isEmpty {
            m.addItem(.separator())
            for u in wlasne {
                m.addItem(ActionItem(tytul(u.nazwa, u.id.uuidString)) {
                    Wykonawca.shared.wykonaj(kroki: u.kroki, klucz: u.id.uuidString)
                })
            }
        }
        m.addItem(.separator())
        m.addItem(ActionItem("Ustawienia rozmieszczania…", symbol: "slider.horizontal.3") {
            SettingsWindow.shared.show(panel: .okna)
        })
        glowne.submenu = m
        return glowne
    }

    private func tytul(_ nazwa: String, _ id: String) -> String {
        guard let s = skroty[id] else { return nazwa }
        return nazwa + "\t" + s.etykieta
    }
}
