import Foundation
import CoreGraphics
import Carbon.HIToolbox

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
    ///
    /// Drugi wyjątek: okno poza ekranem, które nie leży na ŻADNYM biurku i nie jest
    /// zminimalizowane — aplikacja je schowała (Electron trzyma tak gotowe, niewidoczne
    /// okna: Claude miał dwa takie, z tytułem, więc liczyły się jako okna na innym
    /// biurku). Okno na innym biurku albo na pełnym ekranie ma swoje biurko, a okno
    /// zminimalizowane zachowuje biurko, z którego zjechało do Docka.
    /// `naBiurku == nil` — system nie powiedział, wtedy ta reguła nie działa.
    static func oknoPrawdziwe(naEkranie: Bool, tytul: String, znaneAX: Bool,
                              axOdpowiedzialo: Bool = false,
                              naBiurku: Bool? = nil, zminimalizowane: Bool = false) -> Bool {
        if !naEkranie && naBiurku == false && !zminimalizowane { return false }
        if znaneAX || !tytul.isEmpty { return true }
        return naEkranie && !axOdpowiedzialo
    }

    /// Czy okno jest zminimalizowane, gdy Dostępność o nim nic nie mówi (aplikacja nie
    /// pokazała go albo nie ma zgody). Poza ekranem to za mało: Chrome nie podaje przez
    /// Dostępność okna na pełnym ekranie, gdy patrzymy na inne biurko — uznane za
    /// zminimalizowane, nie dawało się przełączyć z podglądu. Okno wielkości pełnego
    /// ekranu albo leżące na innym biurku nie jest więc zminimalizowane.
    static func zminimalizowaneBezAX(naEkranie: Bool, pelnyEkran: Bool, naInnymBiurku: Bool?) -> Bool {
        !naEkranie && !pelnyEkran && naInnymBiurku != true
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

    /// Po jakim czasie odczyt „nie pełny ekran" na pełnoekranowym biurku uznajemy za prawdziwy.
    /// Przejście między dwiema aplikacjami na pełnym ekranie trwa krócej.
    static let zwlokaWyjscia: TimeInterval = 0.6
    static func wyjsciePotwierdzone(po czas: TimeInterval) -> Bool { czas >= zwlokaWyjscia - 0.05 }

    /// Czy powtórzyć przełączenie na okno, które chwilę po poleceniu dalej nie jest na ekranie.
    /// `naEkranie`: `nil` — okna już nie ma. `przedtem`/`teraz`: aplikacja na wierzchu w chwili
    /// kliknięcia i teraz; jeśli to teraz jakaś trzecia, użytkownik poszedł gdzie indziej
    /// i nie wolno go stamtąd zabierać.
    static func ponowicPrzelaczenie(naEkranie: Bool?, schowana: Bool,
                                    cel: pid_t, przedtem: pid_t?, teraz: pid_t?) -> Bool {
        naEkranie == false && !schowana && (teraz == nil || teraz == cel || teraz == przedtem)
    }

    enum NaprawaPaska: Equatable { case nic, dodajDoBiurka, wystawOdNowa, noweOkno }

    /// Co zrobić z paskiem, który jest wystawiony, a może nie być rysowany. Przypisany do
    /// innego biurka — dopisać do bieżącego; samo zdjęcie i wystawienie tego nie zmienia.
    /// Gdy pierwsza próba nie pomogła — nowe okno, które system przypisuje od zera. Tylko
    /// raz: jeśli i ono nie jest rysowane, to przyczyna leży gdzie indziej.
    static func naprawaPaska(rysowany: Bool, naBiezacymBiurku: Bool?, proba: Int) -> NaprawaPaska {
        if rysowany { return .nic }
        if proba == 1 { return .noweOkno }
        return naBiezacymBiurku == false ? .dodajDoBiurka : .wystawOdNowa
    }

    /// Ile odczekać przed kolejnym ponownym wystawieniem paska, który mimo wystawienia nie
    /// jest rysowany. Pierwsza próba od razu; gdy nie pomaga — 4, 8, 16, 32 s, najwyżej
    /// minuta. Nie pomaga na przykład na biurku z aplikacją na pełnym ekranie, którego
    /// Varta nie rozpoznała (brak zgody na Dostępność): tam paska i tak nie da się pokazać.
    static func przerwaPrzedProba(nieudane: Int) -> TimeInterval {
        guard nieudane > 0 else { return 0 }
        return min(60, 4 * pow(2, Double(min(nieudane, 8) - 1)))
    }

    // MARK: Skróty globalne

    static let klawiszeFunkcyjne: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7,
                                              kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13,
                                              kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]

    /// Czy skrót wolno zarejestrować w całym systemie: z ⌃, ⌥ albo ⌘ — albo klawisz
    /// funkcyjny. Sama litera (czy z samym ⇧) zabrałaby ją każdemu polu tekstowemu.
    /// Ta sama reguła przy nagrywaniu w edytorze i przy imporcie układów z pliku.
    static func skrotBezpieczny(kod: Int, modyfikatory: Int) -> Bool {
        modyfikatory & (controlKey | optionKey | cmdKey) != 0 || klawiszeFunkcyjne.contains(kod)
    }

    // MARK: Przemapowanie klawisza Spotlight

    static let zrodloMapowania = "HIDKeyboardModifierMappingSrc"
    static let celMapowania = "HIDKeyboardModifierMappingDst"

    /// Lista przemapowań jednej klawiatury z dołożonym wpisem Varty (`z` → `na`).
    /// `nil` — użytkownik ma już własne przemapowanie tego klawisza (np. na F19 dla innego
    /// programu): zostaje nietknięte, a klawisz na tej klawiaturze nie otwiera menu Start.
    static func zMapowaniem(_ m: [[String: UInt64]], z: UInt64, na: UInt64) -> [[String: UInt64]]? {
        let tegoKlawisza = m.filter { $0[zrodloMapowania] == z }
        if tegoKlawisza.contains(where: { $0[celMapowania] != na }) { return nil }
        return tegoKlawisza.isEmpty ? m + [[zrodloMapowania: z, celMapowania: na]] : m
    }

    /// Lista bez wpisu Varty — tylko dokładnie tego (`z` → `na`); cudze zostają.
    static func bezMapowania(_ m: [[String: UInt64]], z: UInt64, na: UInt64) -> [[String: UInt64]] {
        m.filter { !($0[zrodloMapowania] == z && $0[celMapowania] == na) }
    }
}

// MARK: - Zrzuty okien do miniatur

/// Co serwer okien albo ScreenCaptureKit oddały zamiast obrazu okna. Okno z innego biurka
/// albo zminimalizowane potrafi wrócić jako obraz przezroczysty (nic nie ma) albo czarny
/// (sam podkład bez treści) — wtedy warto spróbować drugiej drogi.
enum OcenaZrzutu: Equatable {
    case dobry, czarny, pusty

    /// Ocena po obrazku 8×8: przezroczysty — pusty, bez śladu jasności — czarny.
    /// Ciemne okno z choćby odrobiną treści (Terminal) przechodzi jako dobre.
    static func ocen(_ cg: CGImage) -> OcenaZrzutu {
        guard cg.width > 1, cg.height > 1 else { return .pusty }
        var px = [UInt8](repeating: 0, count: 8 * 8 * 4)
        let narysowany = px.withUnsafeMutableBytes { bufor -> Bool in
            guard let c = CGContext(data: bufor.baseAddress, width: 8, height: 8, bitsPerComponent: 8,
                                    bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return true
        }
        guard narysowany else { return .dobry }
        var alfa: UInt8 = 0, jasnosc: UInt8 = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            alfa = max(alfa, px[i + 3])
            jasnosc = max(jasnosc, px[i], px[i + 1], px[i + 2])
        }
        if alfa < 8 { return .pusty }
        return jasnosc < 6 ? .czarny : .dobry
    }

    /// Wymiary miniatury w pikselach: wysokość koła przełącznika na ekranie Retina (2 × 192)
    /// z zapasem. Mniejszych okien nie powiększa.
    static func rozmiar(okna: CGSize, wysokosc: CGFloat = 420) -> CGSize {
        guard okna.width > 0, okna.height > 0 else { return .zero }
        let s = min(1, wysokosc / okna.height)
        return CGSize(width: max(2, (okna.width * s).rounded()), height: max(2, (okna.height * s).rounded()))
    }
}

// MARK: - Barwa cieczy przełącznika okien

/// Ciecz pod kołem przełącznika ma barwę aplikacji — tę, która przeważa w jej ikonie;
/// w mostkach między kołami barwy sąsiadów przechodzą jedna w drugą.
enum BarwaCieczy {
    /// Barwa w HSB, każda składowa 0…1.
    struct HSB: Equatable {
        let h: Double, s: Double, b: Double
    }

    /// Dla ikon bez wyraźnej barwy (Terminal, Ustawienia): chłodny grafit.
    static let neutralna = HSB(h: 0.6, s: 0.1, b: 0.62)

    /// Barwa przeważająca w obrazku: odcień, który ma najwięcej nasyconych, jasnych pikseli.
    /// `nil`, gdy takich pikseli prawie nie ma — ikona szara albo czarno-biała.
    static func przewazajaca(_ cg: CGImage) -> HSB? {
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let narysowany = px.withUnsafeMutableBytes { bufor -> Bool in
            guard let c = CGContext(data: bufor.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                    bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard narysowany else { return nil }
        let przedzialy = 12
        var waga = [Double](repeating: 0, count: przedzialy)
        var suma = [(r: Double, g: Double, b: Double)](repeating: (0, 0, 0), count: przedzialy)
        var kryjacych = 0
        for i in stride(from: 0, to: px.count, by: 4) {
            let a = Double(px[i + 3]) / 255
            guard a > 0.5 else { continue }
            kryjacych += 1
            let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
            let c = hsb(r, g, b)
            guard c.s > 0.3, c.b > 0.25 else { continue }
            let k = Int(c.h * Double(przedzialy)) % przedzialy
            let w = c.s * c.b
            waga[k] += w
            suma[k].r += r * w; suma[k].g += g * w; suma[k].b += b * w
        }
        guard kryjacych > 0, let k = waga.indices.max(by: { waga[$0] < waga[$1] }),
              // Ten odcień musi zajmować choć kilka procent ikony.
              waga[k] > 0.06 * Double(kryjacych) else { return nil }
        return hsb(suma[k].r / waga[k], suma[k].g / waga[k], suma[k].b / waga[k])
    }

    /// Barwa cieczy z barwy ikony: dość nasycona i jasna, żeby ciecz była widać na każdym
    /// tle, ale bez jaskrawości.
    static func cieczy(_ ikona: HSB?) -> HSB {
        guard let c = ikona else { return neutralna }
        return HSB(h: c.h, s: min(0.82, max(0.45, c.s)), b: min(0.92, max(0.7, c.b)))
    }

    static func hsb(_ r: Double, _ g: Double, _ b: Double) -> HSB {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 1e-9 {
            if mx == r { h = (g - b) / d } else if mx == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
            h /= 6
            if h < 0 { h += 1 }
        }
        return HSB(h: h, s: mx > 0 ? d / mx : 0, b: mx)
    }
}

// MARK: - Nie usypiaj (jak Amphetamine)

/// Mac nie zasypia także po zamknięciu klapy tylko przy systemowym `SleepDisabled`
/// (`pmset disablesleep 1`) — blokady uśpienia (IOPMAssertion) zamkniętej klapy nie
/// powstrzymają. Zmiana `SleepDisabled` wymaga roota, więc Varta raz, za hasłem
/// administratora, dopisuje regułę sudo pozwalającą jej uruchamiać bez hasła wyłącznie
/// dwa polecenia: włączenie i wyłączenie usypiania.
enum NieUsypiajReguly {
    static let plikReguly = "/etc/sudoers.d/varta-nie-usypiaj"
    static let wylaczUsypianie = ["/usr/bin/pmset", "-a", "disablesleep", "1"]
    static let przywrocUsypianie = ["/usr/bin/pmset", "-a", "disablesleep", "0"]

    /// Krótka nazwa użytkownika macOS nadaje się do reguły (litery, cyfry, `_ . -`).
    static func poprawnyUzytkownik(_ u: String) -> Bool {
        guard let pierwszy = u.unicodeScalars.first, u.count <= 64 else { return false }
        let dozwolone = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")
        return u.unicodeScalars.allSatisfy(dozwolone.contains) && pierwszy != "-" && pierwszy != "."
    }

    /// Wiersze pliku reguły (komentarz po angielsku i bez polskich znaków — sudoers
    /// czyta go jako zwykły tekst, a plik ma być czytelny w każdej konsoli).
    static func regula(uzytkownik u: String) -> [String]? {
        guard poprawnyUzytkownik(u) else { return nil }
        return [
            "# Varta (Nie usypiaj): lets \(u) turn Mac sleep off and back on, nothing else.",
            "# Delete this file to revoke.",
            "\(u) ALL=(root) NOPASSWD: \(wylaczUsypianie.joined(separator: " ")), \(przywrocUsypianie.joined(separator: " "))",
        ]
    }

    /// Skrypt powłoki uruchamiany jako root: zapisuje regułę do pliku tymczasowego,
    /// sprawdza ją `visudo` i dopiero poprawną instaluje — zepsuty plik w sudoers.d
    /// wyłączyłby całe sudo.
    static func skryptInstalacji(uzytkownik u: String) -> String? {
        guard let wiersze = regula(uzytkownik: u) else { return nil }
        let doPliku = wiersze.map { "'\($0)'" }.joined(separator: " ")
        return [
            "set -e",
            "f=$(/usr/bin/mktemp /tmp/varta-sudoers.XXXXXX)",
            "trap '/bin/rm -f \"$f\"' EXIT",
            "/usr/bin/printf '%s\\n' \(doPliku) > \"$f\"",
            "/usr/sbin/visudo -cf \"$f\" >/dev/null",
            "/usr/bin/install -m 0440 -o root -g wheel \"$f\" \(plikReguly)",
        ].joined(separator: "\n")
    }

    /// Cofnięcie zgody: usypianie wraca i reguła znika.
    static var skryptUsuniecia: String {
        "\(przywrocUsypianie.joined(separator: " ")); /bin/rm -f \(plikReguly)"
    }

    /// AppleScript dla `osascript`: skrypt jako root, za hasłem w systemowym oknie.
    static func appleScript(_ skrypt: String, pytanie: String) -> String {
        func napis(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        return "do shell script \(napis(skrypt)) with prompt \(napis(pytanie)) with administrator privileges"
    }

    /// Stan słownie — pierwszy wiersz menu i podpowiedź przycisku.
    static func opis(wlaczony: Bool, klapa: Bool, ekranGasnie: Bool) -> String {
        guard wlaczony else { return "Mac zasypia jak zwykle" }
        return (klapa ? "Mac nie zaśnie, także po zamknięciu klapy" : "Mac nie zaśnie z bezczynności")
            + (ekranGasnie ? " — ekran gaśnie" : " — ekran nie gaśnie")
    }

    /// `SleepDisabled` z wyjścia `pmset -g`; `nil`, gdy go tam nie ma.
    static func usypianieWylaczone(pmset: String) -> Bool? {
        for wiersz in pmset.split(separator: "\n") {
            let pola = wiersz.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if pola.count >= 2, pola[0] == "SleepDisabled" { return pola[1] == "1" }
        }
        return nil
    }
}

// MARK: - Kolejność przypiętych (przeciąganie na pasek i w menu Start)

enum KolejnoscPrzypietych {
    /// Lista po upuszczeniu `element` przed `cel` (`nil` — na końcu). Element już obecny
    /// przenosi się (zostaje w swojej zapisanej postaci), nowy dochodzi. Upuszczony na
    /// samego siebie albo na nieznany cel — odpowiednio bez zmian i na końcu.
    static func wstaw<T>(_ lista: [T], _ element: T, przed cel: T?, rowne: (T, T) -> Bool) -> [T] {
        if let cel, rowne(element, cel) { return lista }
        let zapisany = lista.first { rowne($0, element) } ?? element
        var wynik = lista.filter { !rowne($0, element) }
        let gdzie = cel.flatMap { c in wynik.firstIndex { rowne($0, c) } } ?? wynik.count
        wynik.insert(zapisany, at: gdzie)
        return wynik
    }

    /// Na pasek przypina się aplikacje (pakiety .app); inne pliki upuszczone na ikonę
    /// otwiera ta aplikacja.
    static func czyAplikacja(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "app"
    }
}

// MARK: - Zasobnik: widoczne i schowane pod strzałką ˄

enum IkonaZasobnika: String, CaseIterable, Identifiable {
    case nieUsypiaj, siec, glosnosc, bateria

    var id: String { rawValue }

    var etykieta: String {
        switch self {
        case .nieUsypiaj: return "„Nie usypiaj” (tabletka)"
        case .siec: return "Sieć"
        case .glosnosc: return "Głośność"
        case .bateria: return "Bateria"
        }
    }

    /// Ikony, które są (`dostepne` — np. bez baterii w Macu stacjonarnym jej nie ma),
    /// w stałej kolejności, rozdzielone na te na pasku i te pod strzałką. Strzałka jest
    /// tylko wtedy, gdy coś jest pod nią.
    static func podzial(dostepne: Set<IkonaZasobnika>, schowane: [String])
        -> (naPasku: [IkonaZasobnika], podStrzalka: [IkonaZasobnika]) {
        let jest = allCases.filter(dostepne.contains)
        let pod = Set(schowane)
        return (jest.filter { !pod.contains($0.rawValue) }, jest.filter { pod.contains($0.rawValue) })
    }
}

// MARK: - Dół ekranu: okna nie wchodzą pod pasek (gdy Dock jest schowany)

/// Przy schowanym Docku system nie rezerwuje dołu ekranu i okno rozciągnięte do jego
/// krawędzi (maksymalizacja, kafelkowanie, „Wypełnij") wchodzi pod pasek. Poprawiamy tylko
/// takie: dolna krawędź na dole ekranu (macOS przy schowanym Docku zostawia kilka punktów).
/// Okna położone ręcznie niżej albo wyżej zostają, jak je użytkownik zostawił.
enum DolEkranu {
    /// Tolerancja: tyle punktów nad dolną krawędzią ekranu kończy się okno „do samego dołu".
    static let tolerancja: CGFloat = 6

    /// Nowa ramka okna (współrzędne CG, y w dół) albo `nil`, gdy nic nie trzeba zmieniać.
    /// `mozeZmienicRozmiar == false` — okno tylko się podnosi, o ile się zmieści.
    static func poprawka(okno: CGRect, ekran: CGRect, wysokoscPaska: CGFloat,
                         mozeZmienicRozmiar: Bool) -> CGRect? {
        let granica = ekran.maxY - wysokoscPaska
        guard okno.maxY > granica + 0.5,
              okno.maxY >= ekran.maxY - tolerancja, okno.maxY <= ekran.maxY + 2,
              okno.maxX > ekran.minX, okno.minX < ekran.maxX else { return nil }
        let wysokosc = granica - okno.minY
        if mozeZmienicRozmiar && okno.minY < granica && wysokosc >= 120 {
            return CGRect(x: okno.minX, y: okno.minY, width: okno.width, height: wysokosc)
        }
        let y = granica - okno.height
        guard y >= ekran.minY else { return nil }
        return CGRect(x: okno.minX, y: y, width: okno.width, height: okno.height)
    }
}
