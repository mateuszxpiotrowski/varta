import Foundation
import SQLite3

// MARK: - Nieprzeczytane rozmowy z Wiadomości — odczyt bazy
//
// Wiadomości nie mają API dla innych aplikacji, więc rozmowy z nieprzeczytanymi czytamy
// z ich bazy `~/Library/Messages/chat.db` — tylko do odczytu, za Pełnym dostępem do dysku.
// Czysta logika, z testami na sztucznej bazie o tym samym układzie tabel. Obraz (koła
// w gronie podglądu), kontakty i otwieranie rozmów — RozmowyPodglad.swift.
//
// Układ bazy (od lat ten sam, kolumny sprawdzamy mimo to, żeby nowsza wersja nie psuła
// zapytania): `message` (is_read, is_from_me, date w ns od 2001, text, attributedBody),
// `chat` (chat_identifier, display_name, style 43 — grupa), `handle` (numer albo e-mail),
// łączniki `chat_message_join` i `chat_handle_join`.

/// Rozmowa z nieprzeczytanymi wiadomościami.
struct Rozmowa: Identifiable, Equatable {
    /// `chat.ROWID`.
    let id: Int64
    /// Numer, e-mail albo identyfikator grupy (`chat123…`).
    let identyfikator: String
    /// Nazwa nadana grupie; dla rozmów jeden na jeden pusta.
    let nazwa: String
    let grupowa: Bool
    /// „iMessage", „SMS", „RCS".
    let usluga: String
    /// Numery i e-maile uczestników (bez nas).
    let uczestnicy: [String]
    let nieprzeczytane: Int
    let ostatnia: Date
    /// Początek ostatniej nieprzeczytanej wiadomości (albo „Załącznik").
    let tekst: String
    /// Kto ją napisał — w grupie ważne.
    let nadawca: String
    /// `message.guid` ostatniej nieprzeczytanej — po nim link otwiera Wiadomości dokładnie
    /// na tej wiadomości.
    var wiadomosc: String = ""
}

enum BazaWiadomosci {
    static var sciezka: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages/chat.db").path
    }

    /// Starsze nieprzeczytane się nie liczą — w bazie zostają czasem na zawsze (rozmowa
    /// usunięta na innym urządzeniu), choć Wiadomości ich już nie pokazują.
    static let najstarsze: TimeInterval = 90 * 24 * 3600

    /// Rozmowy z nieprzeczytanymi, od najświeższej. `nil` — bazy nie da się otworzyć
    /// (brak Pełnego dostępu do dysku) albo zapytanie się nie udało.
    static func nieprzeczytane(sciezka: String = sciezka, teraz: Date = Date(), najwyzej: Int = 6) -> [Rozmowa]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2("file:\(sciezka)?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              let db else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 300)

        let kolumny = (message: kolumny(db, "message"), chat: kolumny(db, "chat"))
        guard ["is_read", "is_from_me", "date", "handle_id"].allSatisfy(kolumny.message.contains) else { return nil }
        // Warunek „nieprzeczytana od kogoś" — ten sam, którym Wiadomości liczą plakietkę
        // (wiadomość dostarczona w całości, nie systemowa), do tego bez reakcji (tapbacków).
        var warunek = "m.is_from_me = 0 AND m.is_read = 0 AND m.date > ?1"
        for (kolumna, wartosc) in [("item_type", "= 0"), ("associated_message_type", "= 0"),
                                   ("is_system_message", "= 0"), ("is_finished", "!= 0")]
        where kolumny.message.contains(kolumna) {
            warunek += " AND IFNULL(m.\(kolumna), 0) \(wartosc)"
        }
        // Rozmowy, których plakietka nie liczy: zarchiwizowane i odfiltrowane (is_filtered = 2 —
        // m.in. wiadomości od nieznanych i śmieci). Klik w nie i tak nie trafiłby na listę.
        var warunekCzatu = ""
        if kolumny.chat.contains("is_archived") { warunekCzatu += " AND IFNULL(c.is_archived, 0) = 0" }
        if kolumny.chat.contains("is_filtered") { warunekCzatu += " AND IFNULL(c.is_filtered, 0) != 2" }
        let nazwa = kolumny.chat.contains("display_name") ? "IFNULL(c.display_name, '')" : "''"
        let styl = kolumny.chat.contains("style") ? "IFNULL(c.style, 0)" : "0"
        let usluga = kolumny.chat.contains("service_name") ? "IFNULL(c.service_name, '')" : "''"
        let tekst = kolumny.message.contains("text") ? "m.text" : "NULL"
        let cialo = kolumny.message.contains("attributedBody") ? "m.attributedBody" : "NULL"
        let zalacznik = kolumny.message.contains("cache_has_attachments") ? "IFNULL(m.cache_has_attachments, 0)" : "0"
        let guid = kolumny.message.contains("guid") ? "IFNULL(m.guid, '')" : "''"

        let prog = Int64((teraz.addingTimeInterval(-najstarsze).timeIntervalSinceReferenceDate * 1e9).rounded())
        let czaty = zapytanie(db, """
            SELECT c.ROWID, IFNULL(c.chat_identifier, ''), \(nazwa), \(styl), \(usluga), COUNT(*), MAX(m.date)
            FROM chat c
            JOIN chat_message_join cmj ON cmj.chat_id = c.ROWID
            JOIN message m ON m.ROWID = cmj.message_id
            WHERE \(warunek)\(warunekCzatu)
            GROUP BY c.ROWID
            ORDER BY MAX(m.date) DESC
            LIMIT ?2
            """, [.int(prog), .int(Int64(najwyzej))])
        guard let czaty else { return nil }

        return czaty.compactMap { w -> Rozmowa? in
            guard case let .int(id) = w[0], case let .tekst(ident) = w[1], case let .tekst(nazwaCzatu) = w[2],
                  case let .int(styl) = w[3], case let .tekst(uslugaCzatu) = w[4], case let .int(liczba) = w[5],
                  case let .int(data) = w[6] else { return nil }
            let uczestnicy = (zapytanie(db, """
                SELECT h.id FROM chat_handle_join chj JOIN handle h ON h.ROWID = chj.handle_id
                WHERE chj.chat_id = ?1 ORDER BY h.ROWID
                """, [.int(id)]) ?? []).compactMap { if case let .tekst(t) = $0.first { return t } else { return nil } }
            let ostatnia = zapytanie(db, """
                SELECT \(tekst), \(cialo), \(zalacznik), IFNULL(h.id, ''), \(guid)
                FROM chat_message_join cmj JOIN message m ON m.ROWID = cmj.message_id
                LEFT JOIN handle h ON h.ROWID = m.handle_id
                WHERE cmj.chat_id = ?2 AND \(warunek)
                ORDER BY m.date DESC LIMIT 1
                """, [.int(prog), .int(id)])?.first
            var opis = ""
            var nadawca = ""
            var wiadomosc = ""
            if let o = ostatnia {
                let t: String? = { if case let .tekst(s) = o[0] { return s } else { return nil } }()
                let c: Data? = { if case let .dane(d) = o[1] { return d } else { return nil } }()
                let z: Bool = { if case let .int(n) = o[2] { return n != 0 } else { return false } }()
                opis = Self.tekst(text: t, attributedBody: c, zalacznik: z)
                if case let .tekst(h) = o[3] { nadawca = h }
                if case let .tekst(g) = o[4] { wiadomosc = g }
            }
            return Rozmowa(id: id, identyfikator: ident, nazwa: nazwaCzatu, grupowa: styl == 43 || uczestnicy.count > 1,
                           usluga: uslugaCzatu, uczestnicy: uczestnicy.isEmpty ? [ident] : uczestnicy,
                           nieprzeczytane: Int(liczba), ostatnia: Self.data(data), tekst: opis, nadawca: nadawca,
                           wiadomosc: wiadomosc)
        }
    }

    /// Ile kółeczek najwyżej: każda rozmowa ma choć jedną nieprzeczytaną, więc rozmów nie
    /// może być więcej, niż mówi plakietka Wiadomości (liczba nieprzeczytanych wiadomości).
    /// Bez liczby na plakietce (nie czytamy plakietek albo to kropka) — `domyslnie`.
    static func limit(plakietka: String?, domyslnie: Int = 6) -> Int {
        guard let p = plakietka?.trimmingCharacters(in: .whitespaces), let n = Int(p) else { return domyslnie }
        return min(domyslnie, max(0, n))
    }

    // MARK: Treść

    /// Daty w bazie: nanosekundy od 2001 r. (od macOS 10.13), wcześniej sekundy.
    static func data(_ wartosc: Int64) -> Date {
        Date(timeIntervalSinceReferenceDate: wartosc > 100_000_000_000 ? Double(wartosc) / 1e9 : Double(wartosc))
    }

    /// Tekst wiadomości: kolumna `text`, a gdy pusta (nowsze macOS) — wyłuskany z
    /// `attributedBody`; sam załącznik — „Załącznik".
    static func tekst(text: String?, attributedBody: Data?, zalacznik: Bool) -> String {
        let surowy = text.flatMap { $0.isEmpty ? nil : $0 } ?? attributedBody.flatMap(zAttributedBody) ?? ""
        let czysty = fragment(surowy)
        if !czysty.isEmpty { return czysty }
        return zalacznik ? "Załącznik" : ""
    }

    /// Tekst z `attributedBody` — NSAttributedString zapisany starym formatem NSArchiver
    /// („typedstream"). Bez NSUnarchiver, który na nietypowych danych rzuca wyjątkiem
    /// Objective-C i kładzie aplikację: po nazwie klasy `NSString` jest krótki wstęp
    /// zakończony bajtem `+`, potem długość (1 bajt; 0x81 — 2 bajty, 0x82 — 4 bajty,
    /// little-endian) i tekst w UTF-8.
    static func zAttributedBody(_ d: Data) -> String? {
        let b = [UInt8](d)
        let znacznik = Array("NSString".utf8)
        guard let start = (0...(max(0, b.count - znacznik.count))).first(where: { Array(b[$0..<min(b.count, $0 + znacznik.count)]) == znacznik })
        else { return nil }
        var i = start + znacznik.count
        // Wstęp: kilka bajtów zakończonych `+` (0x2B).
        guard let plus = (i..<min(b.count, i + 12)).first(where: { b[$0] == 0x2B }) else { return nil }
        i = plus + 1
        guard i < b.count else { return nil }
        var dlugosc = Int(b[i])
        i += 1
        if dlugosc == 0x81 {
            guard i + 2 <= b.count else { return nil }
            dlugosc = Int(b[i]) | Int(b[i + 1]) << 8
            i += 2
        } else if dlugosc == 0x82 {
            guard i + 4 <= b.count else { return nil }
            dlugosc = Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24
            i += 4
        }
        guard dlugosc > 0, i + dlugosc <= b.count else { return nil }
        return String(bytes: b[i..<i + dlugosc], encoding: .utf8)
    }

    /// Jedna linijka: bez znaków załączników (U+FFFC), łamania wierszy i nadmiaru spacji.
    static func fragment(_ s: String, najwyzej: Int = 120) -> String {
        let bez = s.replacingOccurrences(of: "\u{FFFC}", with: "")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return bez.count > najwyzej ? String(bez.prefix(najwyzej - 1)) + "…" : bez
    }

    // MARK: Do wyświetlenia

    /// Link otwierający rozmowę w Wiadomościach — na jej ostatniej nieprzeczytanej
    /// wiadomości (`sms://open?message-guid=`, ten sam, którym Kalendarz wraca do SMS-a,
    /// z którego powstało wydarzenie; działa i dla grup). Bez identyfikatora wiadomości —
    /// `imessage:`/`sms:` z numerem, ale to otwiera okno nowej wiadomości, a grupa nie ma
    /// nawet tego (`nil` — otwiera się sama aplikacja).
    static func link(_ r: Rozmowa) -> URL? {
        if !r.wiadomosc.isEmpty,
           let g = r.wiadomosc.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-"))) {
            return URL(string: "sms://open?message-guid=" + g)
        }
        let adres = (r.uczestnicy.first ?? r.identyfikator).replacingOccurrences(of: " ", with: "")
        guard !r.grupowa, !adres.isEmpty else { return nil }
        return URL(string: (r.usluga == "iMessage" ? "imessage://" : "sms:") + adres)
    }

    /// Czy adres z Wiadomości da się znaleźć w Kontaktach: e-mail albo numer (co najmniej
    /// 6 cyfr i nic poza znakami numeru). Nadawcy usług („InPost", „8080") — nie.
    static func doSzukaniaWKontaktach(_ adres: String) -> Bool {
        let a = adres.trimmingCharacters(in: .whitespaces)
        if a.contains("@") { return a.split(separator: "@").count == 2 }
        let dozwolone = CharacterSet(charactersIn: "+0123456789 ()-.")
        return a.unicodeScalars.allSatisfy(dozwolone.contains) && a.filter(\.isNumber).count >= 6
    }

    /// Inicjały z imienia i nazwiska („Ania Kowalska" → „AK"); numer telefonu albo e-mail
    /// inicjałów nie ma.
    static func inicjaly(_ nazwa: String) -> String? {
        let slowa = nazwa.split(whereSeparator: { $0 == " " || $0 == "-" }).filter { $0.first?.isLetter == true }
        guard let pierwsze = slowa.first, !nazwa.contains("@") else { return nil }
        return (String(pierwsze.prefix(1)) + (slowa.dropFirst().last.map { String($0.prefix(1)) } ?? "")).uppercased()
    }

    /// Nazwa grupy bez nazwy: „Ania, Janek +3".
    static func nazwaGrupy(_ osoby: [String]) -> String {
        guard osoby.count > 2 else { return osoby.joined(separator: ", ") }
        return osoby.prefix(2).joined(separator: ", ") + " +\(osoby.count - 2)"
    }

    // MARK: SQLite

    enum Pole: Equatable { case int(Int64), tekst(String), dane(Data), brak }

    private static func kolumny(_ db: OpaquePointer, _ tabela: String) -> Set<String> {
        Set((zapytanie(db, "PRAGMA table_info(\(tabela))", []) ?? []).compactMap {
            if $0.count > 1, case let .tekst(n) = $0[1] { return n } else { return nil }
        })
    }

    private static func zapytanie(_ db: OpaquePointer, _ sql: String, _ parametry: [Pole]) -> [[Pole]]? {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return nil }
        defer { sqlite3_finalize(st) }
        for (i, p) in parametry.enumerated() {
            if case let .int(v) = p { sqlite3_bind_int64(st, Int32(i + 1), v) }
        }
        var wiersze: [[Pole]] = []
        while true {
            let krok = sqlite3_step(st)
            if krok == SQLITE_DONE { break }
            guard krok == SQLITE_ROW else { return nil }
            wiersze.append((0..<sqlite3_column_count(st)).map { k in
                switch sqlite3_column_type(st, k) {
                case SQLITE_INTEGER: return .int(sqlite3_column_int64(st, k))
                case SQLITE_TEXT: return .tekst(String(cString: sqlite3_column_text(st, k)))
                case SQLITE_BLOB:
                    guard let p = sqlite3_column_blob(st, k) else { return .brak }
                    return .dane(Data(bytes: p, count: Int(sqlite3_column_bytes(st, k))))
                default: return .brak
                }
            })
        }
        return wiersze
    }
}
