import Foundation

// MARK: - Lista ostatnich dokumentów aplikacji (czysta logika — Tests/OstatnieTests.swift)
//
// macOS zapisuje ostatnie dokumenty każdej aplikacji w
// ~/Library/Application Support/com.apple.sharedfilelist/
//   com.apple.LSSharedFileList.ApplicationRecentDocuments/<identyfikator>.sfl3 (dawniej .sfl2)
// — to z nich Dock buduje „Ostatnie" w menu ikony. Plik to archiwum NSKeyedArchiver:
// słownik z tablicą `items`, a w każdej pozycji zakładka (`Bookmark`) do pliku.
//
// Archiwum czytamy jako zwykłą listę właściwości i sami idziemy po odnośnikach, zamiast
// odtwarzać obiekty przez NSKeyedUnarchiver: w środku mogą siedzieć prywatne klasy systemu,
// których nie da się odtworzyć, a potrzebne są tylko dane zakładek.

enum ListaOstatnich {
    /// Zakładki (dane do `URL(resolvingBookmarkData:)`) w kolejności z pliku — od najnowszej.
    static func zakladki(z dane: Data) -> [Data] {
        guard let plist = try? PropertyListSerialization.propertyList(from: dane, format: nil) as? [String: Any],
              let obiekty = plist["$objects"] as? [Any],
              let top = plist["$top"] as? [String: Any],
              let korzen = top["root"] else { return [] }

        func obiekt(_ x: Any) -> Any {
            if let n = numerOdnosnika(x), obiekty.indices.contains(n) { return obiekty[n] }
            return x
        }
        /// Wartość pod kluczem — w obiekcie własnej klasy klucze leżą wprost,
        /// w NSDictionary w parach `NS.keys` / `NS.objects`.
        func pole(_ o: Any, _ klucz: String) -> Any? {
            guard let d = obiekt(o) as? [String: Any] else { return nil }
            if let v = d[klucz] { return obiekt(v) }
            if let k = d["NS.keys"] as? [Any], let w = d["NS.objects"] as? [Any] {
                for (i, kk) in k.enumerated() where i < w.count && (obiekt(kk) as? String) == klucz {
                    return obiekt(w[i])
                }
            }
            return nil
        }
        func elementy(_ o: Any) -> [Any] {
            ((obiekt(o) as? [String: Any])?["NS.objects"] as? [Any])?.map(obiekt) ?? []
        }
        func bajty(_ o: Any) -> Data? {
            if let d = o as? Data { return d }
            return (o as? [String: Any])?["NS.data"] as? Data
        }

        let pozycje = pole(korzen, "items").map(elementy) ?? []
        return pozycje.compactMap { pole($0, "Bookmark").flatMap(bajty) }
    }

    /// Odnośnik w archiwum (CFKeyedArchiverUID) nie ma publicznego typu w Swifcie —
    /// jego numer jest tylko w opisie: „<CFKeyedArchiverUID 0x…>{value = 12}".
    /// Tylko sam odnośnik: opis słownika czy tablicy też zawiera opisy odnośników,
    /// które leżą w środku — stąd początek opisu, a nie „gdziekolwiek".
    static func numerOdnosnika(_ x: Any) -> Int? {
        guard !(x is String) else { return nil }
        let opis = String(describing: x)
        guard opis.hasPrefix("<CFKeyedArchiverUID"), let r = opis.range(of: "value = ") else { return nil }
        return Int(opis[r.upperBound...].prefix { $0.isNumber })
    }

    /// Nazwy pliku listy dla aplikacji: system używa identyfikatora małymi literami,
    /// starsze wersje — dokładnie takiego jak w pakiecie.
    static func nazwyPlikow(identyfikator: String) -> [String] {
        let warianty = [identyfikator.lowercased(), identyfikator]
        var wynik: [String] = []
        for w in warianty {
            for rozszerzenie in ["sfl3", "sfl2"] where !wynik.contains("\(w).\(rozszerzenie)") {
                wynik.append("\(w).\(rozszerzenie)")
            }
        }
        return wynik
    }
}
