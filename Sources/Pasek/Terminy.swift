import Foundation

// MARK: - Wydarzenia z Kalendarza w kalendarzu pod zegarem — czysta logika
//
// Bez EventKit, z testami: na które dni przypada wydarzenie, jak opisać jego godzinę,
// ile kropek pod dniem. Czytanie z aplikacji Kalendarz — Wydarzenia.swift.

/// Wydarzenie z aplikacji Kalendarz, niezależne od EventKit.
struct Termin: Equatable {
    let tytul: String
    let poczatek: Date
    let koniec: Date
    let calyDzien: Bool
    /// Identyfikator kalendarza — po nim kolor kropki i wybór w ustawieniach.
    let kalendarz: String
}

enum Terminy {
    /// Najwięcej wydarzeń wypisanych w dymku; reszta jako „i jeszcze N". Więcej nie zmieści
    /// się nad ani pod dniem w środku miesiąca — cały dzień pokazuje klik (Kalendarz).
    static let wDymku = 3

    /// Dni, w które wydarzenie trwa. Koniec równo o północy należy do dnia wcześniej
    /// (tak kończą się wydarzenia całodniowe i spotkania do 24:00).
    static func dni(_ t: Termin, kalendarz k: Calendar) -> [Dzien] {
        let pierwszy = KalendarzPolski.dzis(t.poczatek, kalendarz: k)
        let ostatni = KalendarzPolski.dzis(max(t.poczatek, t.koniec.addingTimeInterval(-1)), kalendarz: k)
        var wynik = [pierwszy]
        while let d = wynik.last, d < ostatni, wynik.count < 366 { wynik.append(KalendarzPolski.przesun(d, o: 1)) }
        return wynik
    }

    /// Dzień → wydarzenia (od `od` do `do` włącznie): całodniowe najpierw, potem według godziny.
    static func wedlugDni(_ terminy: [Termin], od: Dzien, do: Dzien, kalendarz k: Calendar) -> [Dzien: [Termin]] {
        var wynik: [Dzien: [Termin]] = [:]
        for t in terminy {
            for d in dni(t, kalendarz: k) where d >= od && d <= `do` { wynik[d, default: []].append(t) }
        }
        for (d, lista) in wynik {
            wynik[d] = lista.sorted { a, b in
                // Wydarzenie z poprzedniego dnia liczy się tu jak całodniowe.
                let ca = a.calyDzien || dni(a, kalendarz: k).first != d
                let cb = b.calyDzien || dni(b, kalendarz: k).first != d
                if ca != cb { return ca }
                if a.poczatek != b.poczatek { return a.poczatek < b.poczatek }
                return a.tytul < b.tytul
            }
        }
        return wynik
    }

    /// „cały dzień", „09:30" (zaczyna się tego dnia), „do 10:00" (kończy się tego dnia).
    static func godzina(_ t: Termin, dzien d: Dzien, kalendarz k: Calendar) -> String {
        func hm(_ data: Date) -> String {
            let c = k.dateComponents([.hour, .minute], from: data)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }
        let dni = dni(t, kalendarz: k)
        if t.calyDzien { return "cały dzień" }
        if dni.first == d { return hm(t.poczatek) }
        if dni.last == d { return "do " + hm(t.koniec) }
        return "cały dzień"
    }

    /// Kropki pod dniem: różne kalendarze w kolejności wydarzeń, najwyżej trzy.
    static func kropki(_ terminy: [Termin]) -> [String] {
        var wynik: [String] = []
        for t in terminy where !wynik.contains(t.kalendarz) {
            wynik.append(t.kalendarz)
            if wynik.count == 3 { break }
        }
        return wynik
    }

    /// Kalendarz świąt („Święta w Polsce", „Holidays") — domyślnie pominięty, bo dublowałby
    /// niebieskie kółka.
    static func kalendarzSwiat(tytul: String) -> Bool {
        let t = tytul.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pl_PL"))
            .replacingOccurrences(of: "ł", with: "l")
        return ["swiet", "swiat", "holiday"].contains { t.contains($0) }
    }

    // MARK: Dziś i jutro — lista pod miesiącem

    /// Najwięcej wydarzeń jednego dnia na liście; resztę pokazuje „i jeszcze N" (klik — Kalendarz).
    static let wAgendzie = 4

    /// Wiersze listy „Dziś" i „Jutro". Dzień bez wydarzeń — „Brak wydarzeń"; oba bez —
    /// jeden wiersz zamiast dwóch pustych nagłówków.
    static func agenda(_ wedlugDni: [Dzien: [Termin]], dzis: Dzien, jutro: Dzien) -> [WierszAgendy] {
        let lista = [(dzis, "Dziś"), (jutro, "Jutro")]
        guard lista.contains(where: { !(wedlugDni[$0.0] ?? []).isEmpty }) else { return [.pusto] }
        var wynik: [WierszAgendy] = []
        for (d, tytul) in lista {
            wynik.append(.naglowek(tytul: tytul, dzien: d))
            let terminy = wedlugDni[d] ?? []
            if terminy.isEmpty { wynik.append(.brak(dzien: d)); continue }
            wynik += terminy.prefix(wAgendzie).map { .termin($0, dzien: d) }
            if terminy.count > wAgendzie { wynik.append(.wiecej(terminy.count - wAgendzie, dzien: d)) }
        }
        return wynik
    }

    /// Wydarzenie, które już się skończyło — na liście przygaszone. Całodniowe trwa do końca dnia.
    static func minelo(_ t: Termin, teraz: Date) -> Bool {
        !t.calyDzien && t.koniec <= teraz
    }
}

/// Wiersz listy pod miesiącem w kalendarzu pod zegarem.
enum WierszAgendy: Equatable {
    case naglowek(tytul: String, dzien: Dzien)
    case termin(Termin, dzien: Dzien)
    case brak(dzien: Dzien)
    case wiecej(Int, dzien: Dzien)
    /// Dziś i jutro bez wydarzeń.
    case pusto
    /// Wydarzenia włączone, ale bez zgody na Kalendarze — klik prowadzi do zgody.
    case zgoda

    /// Dzień, który otwiera klik w wiersz (Kalendarz), albo `nil`.
    var dzien: Dzien? {
        switch self {
        case .termin(_, let d), .brak(let d), .wiecej(_, let d), .naglowek(_, let d): return d
        case .pusto, .zgoda: return nil
        }
    }
}

/// Czy pod miesiącem jest lista „Dziś i jutro".
enum DostepTerminow {
    /// Wydarzenia wyłączone w ustawieniach — listy nie ma.
    case wylaczone
    /// Bez zgody na Kalendarze — w miejscu listy podpowiedź.
    case brakZgody
    case jest
}
