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
    ///
    /// Wyjątek: okno na ekranie BEZ tytułu, którego nie zna Dostępność, choć odpowiedziała.
    /// Tak wygląda dymek z podpowiedzią hasła w Safari (275×89, warstwa 0), który pojawiał
    /// się w podglądzie jako pusty „Okno 1". Okno z tytułem zostaje zawsze — Dostępność
    /// zna tylko zwykłe okna, a w trakcie przesuwania czy zmiany rozmiaru jej ramka
    /// potrafi nie pasować do ramki z CGWindowList, więc sam brak dopasowania to za mało.
    static func oknoPrawdziwe(naEkranie: Bool, tytul: String, znaneAX: Bool,
                              axOdpowiedzialo: Bool = false) -> Bool {
        if znaneAX || !tytul.isEmpty { return true }
        return naEkranie && !axOdpowiedzialo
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

    /// Kandydat na okno pełnoekranowe na danym ekranie: zaczyna się przy jego lewej
    /// krawędzi, ma jego szerokość i sięga jego dolnej krawędzi. Okno zmaksymalizowane
    /// kończy się nad paskiem (miejsce rezerwuje Dock), więc kandydatem nie jest;
    /// ostatecznie i tak rozstrzyga `AXFullScreen`. Górnej krawędzi nie sprawdzamy:
    /// przy stale widocznym pasku menu okno pełnoekranowe zaczyna się pod nim.
    ///
    /// Oba prostokąty we współrzędnych CGWindowList (początek w lewym górnym rogu
    /// ekranu głównego). Bez porównania początku okno pełnoekranowe na drugim
    /// monitorze tej samej wielkości chowało pasek na głównym.
    static func kandydatNaPelnyEkran(okno: CGRect, ekran: CGRect) -> Bool {
        abs(okno.minX - ekran.minX) <= 1 && okno.width >= ekran.width - 1
            && okno.maxY >= ekran.maxY - 1
    }

    /// Ramka ekranu z AppKitu (początek w lewym DOLNYM rogu ekranu głównego) przeliczona
    /// na współrzędne CGWindowList (lewy GÓRNY róg).
    static func ramkaCG(_ ekran: CGRect, wysokoscGlownego h: CGFloat) -> CGRect {
        CGRect(x: ekran.minX, y: h - ekran.maxY, width: ekran.width, height: ekran.height)
    }

    /// Ekran, na którym leży okno: ten ze środkiem okna, a gdy środek wypada między
    /// ekranami — ten, z którym okno ma największą część wspólną.
    static func ekranOkna(_ okno: CGRect, ekrany: [CGRect]) -> CGRect? {
        let srodek = CGPoint(x: okno.midX, y: okno.midY)
        if let e = ekrany.first(where: { $0.contains(srodek) }) { return e }
        func wspolne(_ e: CGRect) -> CGFloat {
            let c = e.intersection(okno)
            return c.isNull ? 0 : c.width * c.height
        }
        return ekrany.filter { wspolne($0) > 0 }.max { wspolne($0) < wspolne($1) }
    }

    /// Ile czekać z chowaniem paska w pełnym ekranie i kiedy go wysunąć.
    static func kursorPrzyKrawedzi(odDolu: CGFloat) -> Bool { odDolu <= 1 }
    static func kursorPozaPaskiem(odDolu: CGFloat, wysokoscPaska: CGFloat) -> Bool {
        odDolu > wysokoscPaska + 8
    }
}
