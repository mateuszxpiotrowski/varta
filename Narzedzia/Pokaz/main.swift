import AppKit
import SwiftUI

// Renderuje animacje do dokumentacji poza ekranem: każda scena to makieta z danymi
// zmyślonymi na potrzeby pokazu (bez tapety, plików i danych z tego komputera).
//
//   render [nazwa…] [--klatka sekundy] [--bez-gif] [--tylko-gif]
//
// Klatki trafiają do build/pokaz/<nazwa>/, GIF-y do docs/<nazwa>.gif.

@MainActor
func wszystkieSceny() -> [PokazScena] {
    [ScenaPasek(), ScenaPodglad(), ScenaPyl(), ScenaWiadomosci(), ScenaPrzelacznik(), ScenaPelnyEkran(),
     ScenaStart(), ScenaWyszukiwanie(), ScenaWyszukiwanieZaawansowane(), ScenaPrzeciaganie(),
     ScenaKalendarz(), ScenaZasobnik(), ScenaMenuAplikacji(), ScenaNadPaskiem(), ScenaRozmieszczanie(),
     ScenaKoloMenu(), ScenaKursory()]
}

Task { @MainActor in
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    NSApp.appearance = NSAppearance(named: .darkAqua)

    var nazwy: [String] = []
    var klatka: Double?
    var gif = true
    var tylkoGif = false
    var args = CommandLine.arguments.dropFirst().makeIterator()
    while let a = args.next() {
        switch a {
        case "--klatka": klatka = args.next().flatMap(Double.init)
        case "--bez-gif": gif = false
        case "--tylko-gif": tylkoGif = true
        default: nazwy.append(a)
        }
    }
    let katalog = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    for scena in wszystkieSceny() where nazwy.isEmpty || nazwy.contains(scena.nazwa) {
        let start = Date()
        let folder = katalog.appendingPathComponent("build/pokaz/\(scena.nazwa)")
        let n: Int
        do {
            n = tylkoGif ? (try FileManager.default.contentsOfDirectory(atPath: folder.path).count)
                : try Zapis.renderuj(scena, do: folder, tylkoKlatka: klatka)
        } catch {
            print("\(scena.nazwa): błąd renderowania \(error)")
            continue
        }
        if klatka == nil && gif {
            let cel = katalog.appendingPathComponent("docs/\(scena.nazwa).gif")
            do { try Zapis.gif(scena, klatki: folder, do: cel) } catch {
                print("\(scena.nazwa): błąd ffmpeg \(error)")
                continue
            }
            let rozmiar = (try? FileManager.default.attributesOfItem(atPath: cel.path)[.size] as? Int) ?? 0
            print(String(format: "%@: %d klatek, %.1f s, GIF %.1f MB", scena.nazwa, n, Date().timeIntervalSince(start),
                         Double(rozmiar) / 1_048_576))
        } else {
            print(String(format: "%@: %d klatek, %.1f s", scena.nazwa, n, Date().timeIntervalSince(start)))
        }
    }
    exit(0)
}
dispatchMain()
