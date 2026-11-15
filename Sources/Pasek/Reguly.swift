import Foundation
import CoreGraphics

// MARK: - Reguły paska (czysta logika, bez AppKitu — dzięki temu testowalna)

/// Decyzje, na których stoi pasek, wyjęte z kodu rozmawiającego z systemem. Każda z nich
/// powstała po konkretnym błędzie, więc każda ma test w Tests/PasekTests.swift.
enum Reguly {
    /// Dock rezerwuje `tilesize + 20` punktów (zmierzone na macOS 26), a 16 to jego minimum.
    static func rozmiarDocka(dlaPaska wysokosc: Double) -> Int {
        max(16, Int(wysokosc.rounded()) - 20)
    }

    /// Każda aplikacja AppKit trzyma okna pomocnicze: bezimienną ramkę 500×500 w rogu
    /// ekranu i paski szerokości ekranu pod menu. Mają warstwę 0 i PID aplikacji, więc
    /// po samym CGWindowList nie sposób ich odróżnić od okien dokumentów. Prawdziwe okno
    /// zdradza to, że jest na ekranie, ma tytuł (wymaga Nagrywania ekranu) albo zna je
    /// Dostępność — ta ostatnia ratuje okna zminimalizowane bez tytułu.
    static func oknoPrawdziwe(naEkranie: Bool, tytul: String, znaneAX: Bool) -> Bool {
        naEkranie || !tytul.isEmpty || znaneAX
    }

    /// Niższe wpisy to paski i znaczniki, nie okna, z którymi użytkownik pracuje.
    static func dosycWysokie(_ ramka: CGRect) -> Bool { ramka.height > 60 }

    /// Tytuł z CGWindowList wygrywa, potem z Dostępności; numer to ostateczność.
    static func tytulOkna(cg: String, ax: String, numer: Int) -> String {
        !cg.isEmpty ? cg : (ax.isEmpty ? "Okno \(numer)" : ax)
    }

    /// Ramki z AX i z CGWindowList liczone są tak samo, ale potrafią się różnić
    /// o ułamek piksela przy skalowanym ekranie.
    static func taSamaRamka(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3
            && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    /// Kandydat na okno pełnoekranowe: pełna szerokość i sięga dolnej krawędzi ekranu.
    /// Okno zmaksymalizowane kończy się nad paskiem (miejsce rezerwuje Dock), więc
    /// kandydatem nie jest; ostatecznie i tak rozstrzyga `AXFullScreen`.
    static func kandydatNaPelnyEkran(okno: CGRect, ekran: CGRect) -> Bool {
        okno.width >= ekran.width - 1 && okno.maxY >= ekran.height - 1
    }

    /// Ile czekać z chowaniem paska w pełnym ekranie i kiedy go wysunąć.
    static func kursorPrzyKrawedzi(odDolu: CGFloat) -> Bool { odDolu <= 1 }
    static func kursorPozaPaskiem(odDolu: CGFloat, wysokoscPaska: CGFloat) -> Bool {
        odDolu > wysokoscPaska + 8
    }
}
