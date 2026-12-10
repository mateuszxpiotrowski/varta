import AppKit
import EventKit

// MARK: - Wydarzenia z aplikacji Kalendarz
//
// Kalendarz pod zegarem (Kalendarz.swift) dostaje wydarzenia stąd: EventKit, tylko odczyt,
// za zgodą „Kalendarze". Wszystkie wywołania magazynu na jednej kolejce — EKEventStore
// nie lubi równoległego użycia. Co z wydarzeniami robić (dni, godziny, kropki) — Terminy.swift.

/// Miesiąc w menu pod zegarem.
final class CalendarItem: NSMenuItem {
    init() {
        super.init(title: "", action: nil, keyEquivalent: "")
        view = WidokMiesiaca(zrodlo: KalendarzApple.shared)
    }

    required init(coder: NSCoder) { fatalError("not supported") }
}

final class KalendarzApple: ZrodloTerminow {
    static let shared = KalendarzApple()

    enum Dostep { case jest, brak, nieZapytano }

    private let magazyn = EKEventStore()
    private let kolejka = DispatchQueue(label: "pl.mateusz.varta.kalendarz", qos: .userInitiated)
    /// Panel Ustawień systemowych ze zgodą na kalendarze.
    static let panelZgody = "com.apple.settings.PrivacySecurity.extension?Privacy_Calendars"

    private init() {}

    static var dostep: Dostep {
        let s = EKEventStore.authorizationStatus(for: .event)
        switch s {
        case .notDetermined: return .nieZapytano
        case .restricted, .denied: return .brak
        // 3 to `.authorized` (do macOS 13) i `.fullAccess` (od 14); `.writeOnly` nie pozwala czytać.
        default: return s.rawValue == 3 ? .jest : .brak
        }
    }

    func poprosODostep(gotowe: @escaping (Bool) -> Void = { _ in }) {
        kolejka.async { [magazyn] in
            let koniec: (Bool, Error?) -> Void = { ok, _ in
                if ok { magazyn.reset() }
                DispatchQueue.main.async { gotowe(ok) }
            }
            if #available(macOS 14, *) {
                magazyn.requestFullAccessToEvents(completion: koniec)
            } else {
                magazyn.requestAccess(to: .event, completion: koniec)
            }
        }
    }

    struct Kalendarz: Identifiable, Equatable {
        let id: String
        let tytul: String
        let zrodlo: String
        let kolor: NSColor
    }

    /// Wszystkie kalendarze wydarzeń, pogrupowane według konta.
    func kalendarze(gotowe: @escaping ([Kalendarz]) -> Void) {
        guard Self.dostep == .jest else { gotowe([]); return }
        kolejka.async { [magazyn] in
            let lista = magazyn.calendars(for: .event)
                .map { Kalendarz(id: $0.calendarIdentifier, tytul: $0.title, zrodlo: $0.source?.title ?? "",
                                 kolor: $0.color ?? .systemGray) }
                .sorted { ($0.zrodlo, $0.tytul) < ($1.zrodlo, $1.tytul) }
            DispatchQueue.main.async { gotowe(lista) }
        }
    }

    /// Pominięte w kalendarzu pod zegarem: wybór z ustawień, a bez niego kalendarze świąt.
    static func pominiete(_ kalendarze: [(id: String, tytul: String)]) -> Set<String> {
        if let wybor = Settings.shared.pominieteKalendarze { return Set(wybor) }
        return Set(kalendarze.filter { Terminy.kalendarzSwiat(tytul: $0.tytul) }.map(\.id))
    }

    // MARK: ZrodloTerminow

    var dostep: DostepTerminow {
        guard Settings.shared.wydarzeniaWKalendarzu else { return .wylaczone }
        // Jeszcze nie pytano — lista jest; pierwsze wczytanie samo zapyta macOS.
        return Self.dostep == .brak ? .brakZgody : .jest
    }

    func nadajZgode() {
        switch Self.dostep {
        case .nieZapytano: poprosODostep()
        case .brak, .jest: openSettings(Self.panelZgody)
        }
    }

    func wczytaj(od: Dzien, do koniec: Dzien, gotowe: @escaping ([Dzien: [Termin]], [String: NSColor]) -> Void) {
        guard Settings.shared.wydarzeniaWKalendarzu else { return }
        switch Self.dostep {
        case .brak: return
        case .nieZapytano:
            // Pierwsze otwarcie kalendarza — macOS pyta o zgodę; po zgodzie od razu wczytujemy.
            poprosODostep { [weak self] ok in if ok { self?.wczytaj(od: od, do: koniec, gotowe: gotowe) } }
            return
        case .jest: break
        }
        let wybor = Settings.shared.pominieteKalendarze.map(Set.init)
        kolejka.async { [magazyn] in
            let k = Calendar.current
            guard let start = k.date(from: DateComponents(year: od.rok, month: od.miesiac, day: od.dzien)),
                  let ostatni = k.date(from: DateComponents(year: koniec.rok, month: koniec.miesiac, day: koniec.dzien)),
                  let stop = k.date(byAdding: .day, value: 1, to: ostatni) else { return }
            let wszystkie = magazyn.calendars(for: .event)
            let pominiete = wybor ?? Set(wszystkie.filter { Terminy.kalendarzSwiat(tytul: $0.title) }.map(\.calendarIdentifier))
            let kalendarze = wszystkie.filter { !pominiete.contains($0.calendarIdentifier) }
            let kolory = Dictionary(kalendarze.map { ($0.calendarIdentifier, $0.color ?? .systemGray) }) { a, _ in a }
            guard !kalendarze.isEmpty else {
                DispatchQueue.main.async { gotowe([:], [:]) }
                return
            }
            let terminy = magazyn.events(matching: magazyn.predicateForEvents(withStart: start, end: stop, calendars: kalendarze))
                .map { e in
                    Termin(tytul: (e.title ?? "").isEmpty ? "(bez tytułu)" : e.title, poczatek: e.startDate, koniec: e.endDate,
                           calyDzien: e.isAllDay, kalendarz: e.calendar.calendarIdentifier)
                }
            let wynik = Terminy.wedlugDni(terminy, od: od, do: koniec, kalendarz: k)
            DispatchQueue.main.async { gotowe(wynik, kolory) }
        }
    }

    /// Aplikacja Kalendarz na widoku tego dnia (AppleScript — za pierwszym razem macOS pyta
    /// o zgodę na sterowanie Kalendarzem).
    func otworz(_ d: Dzien) {
        Power.appleScript("""
            tell application "Calendar"
                activate
                switch view to day view
                set d to current date
                set day of d to 1
                set year of d to \(d.rok)
                set month of d to \(d.miesiac)
                set day of d to \(d.dzien)
                set time of d to 12 * hours
                view calendar at d
            end tell
            """)
    }
}
