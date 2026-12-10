import Foundation
import SQLite3

func rozmowyTests() {
    Check.suite("Wiadomości: nieprzeczytane rozmowy z bazy") {
        let plik = FileManager.default.temporaryDirectory.appendingPathComponent("varta-chat-\(getpid()).db").path
        try? FileManager.default.removeItem(atPath: plik)
        defer { try? FileManager.default.removeItem(atPath: plik) }

        let teraz = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func ns(_ minutTemu: Double) -> Int64 { Int64((teraz.timeIntervalSinceReferenceDate - minutTemu * 60) * 1e9) }
        let typedstream = NSArchiver.archivedData(withRootObject: NSAttributedString(string: "Będę o 18, kupić chleb?"))
        let dlugi = String(repeating: "Długa wiadomość ", count: 20)
        let typedstreamDlugi = NSArchiver.archivedData(withRootObject: NSAttributedString(string: dlugi))

        var db: OpaquePointer?
        sqlite3_open(plik, &db)
        func sql(_ s: String) { sqlite3_exec(db, s, nil, nil, nil) }
        func wstaw(_ id: Int, czat: Int, handle: Int, tekst: String?, cialo: Data?, data: Int64,
                   odeMnie: Int = 0, przeczytana: Int = 0, reakcja: Int = 0, zalacznik: Int = 0,
                   gotowa: Int = 1, systemowa: Int = 0) {
            var st: OpaquePointer?
            sqlite3_prepare_v2(db, """
                INSERT INTO message (ROWID, text, attributedBody, handle_id, date, is_from_me, is_read, item_type,
                                     associated_message_type, cache_has_attachments, is_finished, is_system_message, guid)
                VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, 'GUID-' || ?1)
                """, -1, &st, nil)
            sqlite3_bind_int64(st, 1, Int64(id))
            if let tekst { sqlite3_bind_text(st, 2, tekst, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            if let cialo { _ = cialo.withUnsafeBytes { sqlite3_bind_blob(st, 3, $0.baseAddress, Int32(cialo.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) } }
            sqlite3_bind_int64(st, 4, Int64(handle))
            sqlite3_bind_int64(st, 5, data)
            sqlite3_bind_int64(st, 6, Int64(odeMnie))
            sqlite3_bind_int64(st, 7, Int64(przeczytana))
            sqlite3_bind_int64(st, 8, Int64(reakcja))
            sqlite3_bind_int64(st, 9, Int64(zalacznik))
            sqlite3_bind_int64(st, 10, Int64(gotowa))
            sqlite3_bind_int64(st, 11, Int64(systemowa))
            sqlite3_step(st)
            sqlite3_finalize(st)
            sql("INSERT INTO chat_message_join (chat_id, message_id) VALUES (\(czat), \(id))")
        }
        sql("""
            CREATE TABLE chat (ROWID INTEGER PRIMARY KEY, guid TEXT, chat_identifier TEXT, display_name TEXT, style INTEGER, service_name TEXT,
                               is_archived INTEGER DEFAULT 0, is_filtered INTEGER DEFAULT 0);
            CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT, service TEXT);
            CREATE TABLE message (ROWID INTEGER PRIMARY KEY, guid TEXT, text TEXT, attributedBody BLOB, handle_id INTEGER, date INTEGER,
                                  is_from_me INTEGER, is_read INTEGER, item_type INTEGER, associated_message_type INTEGER,
                                  cache_has_attachments INTEGER, is_finished INTEGER, is_system_message INTEGER);
            CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
            CREATE TABLE chat_handle_join (chat_id INTEGER, handle_id INTEGER);
            INSERT INTO handle VALUES (1, '+48111222333', 'iMessage'), (2, 'ola@example.com', 'iMessage'), (3, '+48600700800', 'SMS'),
                                      (4, '+48500500500', 'SMS');
            INSERT INTO chat (ROWID, guid, chat_identifier, display_name, style, service_name) VALUES
                (1, 'g1', '+48111222333', '', 45, 'iMessage'), (2, 'g2', 'chat9876', 'Rodzina', 43, 'iMessage'),
                (3, 'g3', '+48600700800', NULL, 45, 'SMS'), (4, 'g4', '+48500500500', '', 45, 'SMS'),
                (5, 'g5', 'ola@example.com', '', 45, 'iMessage');
            INSERT INTO chat (ROWID, guid, chat_identifier, display_name, style, service_name, is_archived, is_filtered) VALUES
                (6, 'g6', '+48700000001', '', 45, 'SMS', 1, 0), (7, 'g7', '+48700000002', '', 45, 'SMS', 0, 2),
                (8, 'g8', '+48700000003', '', 45, 'SMS', 0, 1);
            INSERT INTO chat_handle_join VALUES (1, 1), (2, 2), (2, 3), (3, 3), (4, 4), (5, 2), (8, 4);
            """)
        // Rozmowa 1: trzy nieprzeczytane (ostatnia tylko w attributedBody), jedna przeczytana, jedna moja.
        wstaw(1, czat: 1, handle: 1, tekst: "Cześć", cialo: nil, data: ns(30))
        wstaw(2, czat: 1, handle: 1, tekst: "Jesteś?", cialo: nil, data: ns(20))
        wstaw(3, czat: 1, handle: 1, tekst: nil, cialo: typedstream, data: ns(5))
        wstaw(4, czat: 1, handle: 1, tekst: "stara", cialo: nil, data: ns(60), przeczytana: 1)
        wstaw(5, czat: 1, handle: 0, tekst: "moja", cialo: nil, data: ns(1), odeMnie: 1)
        // Rozmowa 2 (grupa): jedno zdjęcie bez tekstu.
        wstaw(6, czat: 2, handle: 3, tekst: "\u{FFFC}", cialo: nil, data: ns(10), zalacznik: 1)
        // Rozmowa 3: tylko reakcja — nie liczy się.
        wstaw(7, czat: 3, handle: 3, tekst: "Polubiono „ok”", cialo: nil, data: ns(2), reakcja: 2000)
        // Rozmowa 4: nieprzeczytana sprzed pół roku — nie liczy się.
        wstaw(8, czat: 4, handle: 4, tekst: "Twój kod: 1234", cialo: nil, data: ns(60 * 24 * 180))
        // Rozmowa 5: długi tekst w attributedBody (długość na dwóch bajtach).
        wstaw(9, czat: 5, handle: 2, tekst: "", cialo: typedstreamDlugi, data: ns(40))
        // Tego plakietka Wiadomości nie liczy: wpis systemowy, wiadomość niedokończona,
        // rozmowa zarchiwizowana i odfiltrowana (is_filtered = 2).
        wstaw(10, czat: 3, handle: 3, tekst: "Ania dołączyła", cialo: nil, data: ns(3), systemowa: 1)
        wstaw(11, czat: 4, handle: 4, tekst: "…", cialo: nil, data: ns(4), gotowa: 0)
        wstaw(12, czat: 6, handle: 4, tekst: "archiwum", cialo: nil, data: ns(6))
        wstaw(13, czat: 7, handle: 4, tekst: "Wygrałeś!", cialo: nil, data: ns(7))
        // is_filtered = 1 plakietka liczy — ta rozmowa zostaje.
        wstaw(14, czat: 8, handle: 4, tekst: "Kod: 5678", cialo: nil, data: ns(50))
        sqlite3_close(db)

        let r = BazaWiadomosci.nieprzeczytane(sciezka: plik, teraz: teraz) ?? []
        Check.equal("od najświeższej; bez reakcji, starych, systemowych, niedokończonych, archiwum i odfiltrowanych",
                    r.map(\.id), [1, 2, 5, 8])
        Check.equal("rozmowa 1: trzy nieprzeczytane", r.first?.nieprzeczytane, 3)
        Check.equal("tekst z attributedBody", r.first?.tekst, "Będę o 18, kupić chleb?")
        Check.equal("autor ostatniej", r.first?.nadawca, "+48111222333")
        Check.equal("identyfikator ostatniej nieprzeczytanej", r.first?.wiadomosc, "GUID-3")
        Check.equal("link prosto do tej wiadomości", r.first.flatMap(BazaWiadomosci.link)?.absoluteString,
                    "sms://open?message-guid=GUID-3")
        Check.equal("grupa też ma link", r.first { $0.id == 2 }.flatMap(BazaWiadomosci.link)?.absoluteString,
                    "sms://open?message-guid=GUID-6")
        Check.that("rozmowa 1 nie jest grupą", r.first?.grupowa == false)
        let grupa = r.first { $0.id == 2 }
        Check.that("grupa z nazwą i dwiema osobami", grupa?.grupowa == true && grupa?.nazwa == "Rodzina" && grupa?.uczestnicy.count == 2)
        Check.equal("samo zdjęcie — „Załącznik”", grupa?.tekst, "Załącznik")
        let dluga = r.first { $0.id == 5 }
        Check.that("długi tekst skrócony do linijki", dluga.map { $0.tekst.hasPrefix("Długa wiadomość Długa") && $0.tekst.hasSuffix("…") } ?? false,
                   dluga?.tekst ?? "brak")
        Check.equal("limit rozmów", BazaWiadomosci.nieprzeczytane(sciezka: plik, teraz: teraz, najwyzej: 1)?.count, 1)
        Check.that("bez bazy — nil", BazaWiadomosci.nieprzeczytane(sciezka: plik + ".brak", teraz: teraz) == nil)

        Check.equal("plakietka 1 — jedno kółeczko", BazaWiadomosci.limit(plakietka: "1"), 1)
        Check.equal("plakietka 25 — najwyżej 6", BazaWiadomosci.limit(plakietka: "25"), 6)
        Check.equal("bez liczby na plakietce — 6", BazaWiadomosci.limit(plakietka: "•"), 6)
        Check.equal("plakietki nie czytamy — 6", BazaWiadomosci.limit(plakietka: nil), 6)
    }

    Check.suite("Wiadomości: tekst, linki, nazwy") {
        Check.equal("attributedBody krótki", BazaWiadomosci.zAttributedBody(
            NSArchiver.archivedData(withRootObject: NSAttributedString(string: "Hej 👋"))), "Hej 👋")
        Check.equal("attributedBody zepsuty — nic", BazaWiadomosci.zAttributedBody(Data("NSString+\u{7F}".utf8)), nil)
        Check.equal("data w nanosekundach", BazaWiadomosci.data(700_000_000_000_000_000).timeIntervalSinceReferenceDate, 700_000_000)
        Check.equal("data w sekundach (stare bazy)", BazaWiadomosci.data(500_000_000).timeIntervalSinceReferenceDate, 500_000_000)
        Check.equal("fragment w jednej linijce", BazaWiadomosci.fragment("Ala\n\nma  \u{FFFC} kota"), "Ala ma kota")

        func rozmowa(_ uczestnicy: [String], usluga: String, grupa: Bool = false) -> Rozmowa {
            Rozmowa(id: 1, identyfikator: uczestnicy[0], nazwa: "", grupowa: grupa, usluga: usluga, uczestnicy: uczestnicy,
                    nieprzeczytane: 1, ostatnia: Date(), tekst: "", nadawca: "")
        }
        Check.equal("iMessage — link imessage", BazaWiadomosci.link(rozmowa(["+48111222333"], usluga: "iMessage"))?.absoluteString,
                    "imessage://+48111222333")
        Check.equal("SMS — link sms", BazaWiadomosci.link(rozmowa(["+48 600 700 800"], usluga: "SMS"))?.absoluteString, "sms:+48600700800")
        Check.equal("grupa bez identyfikatora wiadomości — bez linku",
                    BazaWiadomosci.link(rozmowa(["a", "b"], usluga: "iMessage", grupa: true)), nil)
        var zGuid = rozmowa(["+48111222333"], usluga: "SMS")
        zGuid.wiadomosc = "p:0/AB12-CD34"
        Check.equal("identyfikator zakodowany w linku", BazaWiadomosci.link(zGuid)?.absoluteString,
                    "sms://open?message-guid=p%3A0%2FAB12-CD34")

        Check.that("numer do szukania w Kontaktach", BazaWiadomosci.doSzukaniaWKontaktach("+48 600 700 800"))
        Check.that("e-mail do szukania w Kontaktach", BazaWiadomosci.doSzukaniaWKontaktach("ola@example.com"))
        Check.that("nadawca „InPost” — nie", !BazaWiadomosci.doSzukaniaWKontaktach("InPost"))
        Check.that("krótki numer usługi — nie", !BazaWiadomosci.doSzukaniaWKontaktach("8080"))
        Check.that("pusty — nie", !BazaWiadomosci.doSzukaniaWKontaktach(""))
        Check.equal("inicjały", BazaWiadomosci.inicjaly("Ania Kowalska"), "AK")
        Check.equal("inicjały z trzech słów", BazaWiadomosci.inicjaly("Jan Maria Rokita"), "JR")
        Check.equal("jedno imię", BazaWiadomosci.inicjaly("Mama"), "M")
        Check.equal("numer — bez inicjałów", BazaWiadomosci.inicjaly("+48 111 222 333"), nil)
        Check.equal("e-mail — bez inicjałów", BazaWiadomosci.inicjaly("ola@example.com"), nil)
        Check.equal("grupa bez nazwy", BazaWiadomosci.nazwaGrupy(["Ania", "Janek", "Ola", "Piotr"]), "Ania, Janek +2")
        Check.equal("grupa z dwojga", BazaWiadomosci.nazwaGrupy(["Ania", "Janek"]), "Ania, Janek")
    }
}
