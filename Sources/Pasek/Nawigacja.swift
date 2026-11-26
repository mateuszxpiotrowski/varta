import Foundation
import CoreGraphics

// MARK: - Strzałki w menu Start (tryb przeglądania, puste pole szukania)
//
// Czysta logika bez widoków — testowana w Tests/PasekTests.swift.

/// Jedna pozycja do zaznaczania: kafelek przypiętej aplikacji albo wiersz listy.
/// `wiersz` i `kolumna` to miejsce w układzie na ekranie — każda sekcja zaczyna
/// nowy wiersz, siatki mają po kilka kolumn.
struct ElementSiatki: Equatable {
    let id: String
    let wiersz: Int
    let kolumna: Int
}

enum NawigacjaPrzegladania {
    struct Sekcja {
        let ids: [String]
        let kolumny: Int
    }

    /// Układa sekcje jedna pod drugą, tak jak menu Start: przypięte (siatka),
    /// najczęściej używane, ostatnio dodane, potem litery A–Z (każda od nowego wiersza).
    static func uloz(_ sekcje: [Sekcja]) -> [ElementSiatki] {
        var out: [ElementSiatki] = []
        var wiersz = 0
        for s in sekcje where !s.ids.isEmpty {
            let k = max(1, s.kolumny)
            for (i, id) in s.ids.enumerated() {
                out.append(ElementSiatki(id: id, wiersz: wiersz + i / k, kolumna: i % k))
            }
            wiersz += (s.ids.count + k - 1) / k
        }
        return out
    }

    /// ↑/↓: wiersz wyżej/niżej, w nim pozycja w najbliższej kolumnie. Z siatki
    /// czterech kafelków na listę jednokolumnową trafia się więc w jej jedyny wiersz,
    /// a z listy w siatkę — w pierwszy kafelek. Na końcu listy zostaje na miejscu.
    static func pion(_ e: [ElementSiatki], od id: String, krok: Int) -> String? {
        guard let teraz = e.first(where: { $0.id == id }) else { return nil }
        let kandydaci = e.filter { $0.wiersz == teraz.wiersz + krok }
        return kandydaci.min {
            let a = abs($0.kolumna - teraz.kolumna), b = abs($1.kolumna - teraz.kolumna)
            return a != b ? a < b : $0.kolumna < $1.kolumna
        }?.id ?? id
    }

    /// ←/→: poprzednia/następna pozycja w kolejności czytania.
    static func poziom(_ e: [ElementSiatki], od id: String, krok: Int) -> String? {
        guard let i = e.firstIndex(where: { $0.id == id }) else { return nil }
        return e[min(max(i + krok, 0), e.count - 1)].id
    }

    /// Pierwsze naciśnięcie strzałki: najwyższa pozycja, którą teraz widać (co najmniej
    /// w połowie). Przy menu otwartym od góry to pierwszy przypięty kafelek, a po
    /// przewinięciu listy — pierwszy wiersz na ekranie, a nie litera A gdzieś wyżej.
    /// `ramki` — położenie pozycji względem góry widocznego obszaru listy.
    static func najwyzejWidoczny(_ e: [ElementSiatki], ramki: [String: CGRect], wysokoscWidoku: CGFloat) -> String? {
        let kolejnosc = Dictionary(uniqueKeysWithValues: e.enumerated().map { ($1.id, $0) })
        let widoczne = ramki.filter { id, r in
            kolejnosc[id] != nil && r.midY >= 0 && (wysokoscWidoku <= 0 || r.midY <= wysokoscWidoku)
        }
        return widoczne.min { a, b in
            let ya = a.value.minY.rounded(), yb = b.value.minY.rounded()
            return ya != yb ? ya < yb : kolejnosc[a.key]! < kolejnosc[b.key]!
        }?.key ?? e.first?.id
    }
}
