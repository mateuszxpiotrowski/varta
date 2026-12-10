import Foundation

/// Pozycja listy zapisana jako obiekt obcej klasy (w pliku systemowym może to być
/// prywatna klasa macOS) — czytnik ma ją przejść bez odtwarzania obiektu.
final class ProbnaPozycjaListy: NSObject, NSCoding {
    let zakladka: Data
    init(_ z: Data) { zakladka = z }
    func encode(with coder: NSCoder) {
        coder.encode(zakladka, forKey: "Bookmark")
        coder.encode(UUID().uuidString, forKey: "uuid")
    }
    init?(coder: NSCoder) { return nil }
}

/// Ostatnie dokumenty: czytanie listy, którą macOS prowadzi dla każdej aplikacji.
func ostatnieTests() {
    Check.suite("Ostatnie dokumenty: lista systemowa") {
        let a = Data("book-pierwsza".utf8), b = Data("book-druga".utf8)
        // Jak .sfl2/.sfl3: słownik z tablicą `items`, w pozycjach `Bookmark`.
        let slownik: [String: Any] = ["items": [["Bookmark": a, "uuid": "1"], ["Bookmark": b, "uuid": "2"]],
                                      "properties": ["x": 1]]
        let dane1 = try! NSKeyedArchiver.archivedData(withRootObject: slownik, requiringSecureCoding: false)
        Check.equal("zakładki ze słowników, w kolejności z pliku", ListaOstatnich.zakladki(z: dane1), [a, b])

        let archiwizator = NSKeyedArchiver(requiringSecureCoding: false)
        archiwizator.setClassName("SFLListItem", for: ProbnaPozycjaListy.self)
        archiwizator.encode(["items": [ProbnaPozycjaListy(b), ProbnaPozycjaListy(a)]] as NSDictionary,
                            forKey: NSKeyedArchiveRootObjectKey)
        archiwizator.finishEncoding()
        Check.equal("zakładki z obiektów obcej klasy", ListaOstatnich.zakladki(z: archiwizator.encodedData), [b, a])

        Check.equal("uszkodzony plik — pusta lista, bez wywrotki", ListaOstatnich.zakladki(z: Data("xyz".utf8)), [])
        Check.equal("nazwy pliku: małe litery i oryginał, nowszy format pierwszy",
                    ListaOstatnich.nazwyPlikow(identyfikator: "com.apple.Preview"),
                    ["com.apple.preview.sfl3", "com.apple.preview.sfl2", "com.apple.Preview.sfl3", "com.apple.Preview.sfl2"])
    }
}
