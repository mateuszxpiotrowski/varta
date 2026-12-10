import AppKit
import ScreenCaptureKit

// MARK: - Miniatury okien (podgląd nad paskiem i przełącznik ⌘Tab / ⌥Tab)
//
// Zrzut okna wymaga zgody na Nagrywanie ekranu — bez niej oba widoki pokazują ikonę
// aplikacji zamiast obrazka. Wszystko tu jest wołane z głównego wątku, a zrzuty
// robią się w tle.
//
// Dwie drogi: ScreenCaptureKit i serwer okien (PrywatneAPI.zrzutOkna). Okna na ekranie
// najpierw przez ScreenCaptureKit, pozostałe (inne biurka, pełny ekran, zminimalizowane)
// najpierw przez serwer okien — a gdy pierwsza droga odda nic, przezroczysty albo czarny
// obraz, próbowana jest druga. Do tego zrzuty w tle okien aplikacji, z której się
// przełącza: okno zminimalizowane potem ma swój ostatni wygląd, nawet gdy serwer okien
// nie odda już jego obrazu.

enum Miniatury {
    /// Ostatnie miniatury wszystkich okien. Okno, które przeszło na inne biurko albo do
    /// Docka, od razu ma co pokazać, zanim przyjdzie świeży zrzut. Kilkadziesiąt małych
    /// obrazków (do 420 px wysokości) — pamięć bez znaczenia.
    private(set) static var pamiec: [CGWindowID: NSImage] = [:]
    /// Kiedy okno zrzucono ostatnio — zrzut w tle nie powtarza się częściej niż co 10 s.
    private static var kiedy: [CGWindowID: Date] = [:]
    /// Ile zrzutów naraz — przy kilkudziesięciu oknach wszystkie naraz to skok procesora.
    private static let naRaz = 4

    static var mozna: Bool { Settings.shared.windowThumbs && CGPreflightScreenCaptureAccess() }

    private struct Zadanie {
        let id: CGWindowID
        /// Na bieżącym biurku i nie w Docku — ScreenCaptureKit ma szansę.
        let naEkranie: Bool
    }

    /// Zrzuty podanych okien, w podanej kolejności (najważniejsze pierwsze); `gotowe`
    /// dostaje je na głównym wątku pojedynczo, w miarę jak przychodzą, a od razu — te
    /// z pamięci.
    static func zrob(_ okna: [WindowInfo], gotowe: @escaping ([CGWindowID: NSImage]) -> Void) {
        guard mozna else { return }
        let znane = okna.compactMap { o in pamiec[o.id].map { (o.id, $0) } }
        if !znane.isEmpty { gotowe(Dictionary(znane) { a, _ in a }) }
        let zadania = okna.map { Zadanie(id: $0.id, naEkranie: $0.naEkranie && !$0.minimized) }
        zrzuc(zadania) { id, obraz in
            zapamietaj([id: obraz])
            gotowe([id: obraz])
        }
    }

    /// Okna aplikacji, z której właśnie przełączono, póki są na ekranie. Tylko przez serwer
    /// okien: ScreenCaptureKit zapalałby przy każdym przełączeniu wskaźnik nagrywania.
    static func odswiezWTle(pid: pid_t) {
        guard mozna else { return }
        let teraz = Date()
        let ids = (AppModel.shared.okna[pid] ?? []).filter { o in
            guard o.naEkranie, !o.minimized else { return false }
            if let t = kiedy[o.id], teraz.timeIntervalSince(t) < 10 { return false }
            return true
        }.map(\.id)
        guard !ids.isEmpty else { return }
        for id in ids { kiedy[id] = teraz }
        DispatchQueue.global(qos: .utility).async {
            var out: [CGWindowID: NSImage] = [:]
            for id in ids {
                guard let cg = PrywatneAPI.zrzutOkna(id), OcenaZrzutu.ocen(cg) == .dobry else { continue }
                out[id] = obraz(cg)
            }
            DispatchQueue.main.async { zapamietaj(out) }
        }
    }

    private static func zapamietaj(_ swieze: [CGWindowID: NSImage]) {
        guard !swieze.isEmpty else { return }
        pamiec.merge(swieze) { _, nowy in nowy }
        let teraz = Date()
        for id in swieze.keys { kiedy[id] = teraz }
        if pamiec.count > 80 {
            // Zostają okna, które jeszcze istnieją.
            let zywe = Set(AppModel.shared.okna.values.flatMap { $0.map(\.id) })
            pamiec = pamiec.filter { zywe.contains($0.key) }
            kiedy = kiedy.filter { zywe.contains($0.key) }
        }
    }

    /// Obraz do pamięci: zmniejszony do wysokości miniatury. Serwer okien oddaje okno
    /// w pełnym rozmiarze — kilka MB na okno.
    private static func obraz(_ cg: CGImage) -> NSImage {
        let cel = OcenaZrzutu.rozmiar(okna: CGSize(width: cg.width, height: cg.height))
        var wynik = cg
        if CGFloat(cg.height) > cel.height * 1.2,
           let c = CGContext(data: nil, width: Int(cel.width), height: Int(cel.height), bitsPerComponent: 8,
                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            c.interpolationQuality = .high
            c.draw(cg, in: CGRect(origin: .zero, size: cel))
            wynik = c.makeImage() ?? cg
        }
        return NSImage(cgImage: wynik, size: NSSize(width: wynik.width, height: wynik.height))
    }

    // MARK: Zrzucanie

    private static func zrzuc(_ zadania: [Zadanie], _ jeden: @escaping (CGWindowID, NSImage) -> Void) {
        guard !zadania.isEmpty else { return }
        if #available(macOS 14.0, *) {
            Task {
                // Spis okien ScreenCaptureKit raz na całą porcję, nie raz na okno.
                let tresc = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                await withTaskGroup(of: (CGWindowID, CGImage?).self) { g in
                    var i = 0
                    while i < min(naRaz, zadania.count) {
                        let z = zadania[i]
                        g.addTask { (z.id, await zrzut(z, tresc)) }
                        i += 1
                    }
                    while let (id, cg) = await g.next() {
                        if let cg {
                            let o = obraz(cg)
                            await MainActor.run { jeden(id, o) }
                        }
                        if i < zadania.count {
                            let z = zadania[i]
                            g.addTask { (z.id, await zrzut(z, tresc)) }
                            i += 1
                        }
                    }
                }
            }
        } else {
            // Starsza droga: od macOS 14 wyparta przez ScreenCaptureKit, ale wciąż jedyna na 13.
            DispatchQueue.global(qos: .userInitiated).async {
                for z in zadania {
                    let drogi: [() -> CGImage?] = [
                        { CGWindowListCreateImage(.null, .optionIncludingWindow, z.id,
                                                  [.boundsIgnoreFraming, .nominalResolution]) },
                        { PrywatneAPI.zrzutOkna(z.id) },
                    ]
                    guard let cg = najlepszy(z.naEkranie ? drogi : drogi.reversed()) else { continue }
                    let o = obraz(cg)
                    DispatchQueue.main.async { jeden(z.id, o) }
                }
            }
        }
    }

    /// Pierwszy dobry obraz z kolejnych dróg; czarny tylko wtedy, gdy żadna nie dała lepszego.
    private static func najlepszy(_ drogi: [() -> CGImage?]) -> CGImage? {
        var zapas: CGImage?
        for droga in drogi {
            guard let cg = droga() else { continue }
            switch OcenaZrzutu.ocen(cg) {
            case .dobry: return cg
            case .czarny: if zapas == nil { zapas = cg }
            case .pusty: break
            }
        }
        return zapas
    }

    @available(macOS 14.0, *)
    private static func zrzut(_ z: Zadanie, _ tresc: SCShareableContent?) async -> CGImage? {
        var zapas: CGImage?
        for przezSCK in z.naEkranie ? [true, false] : [false, true] {
            let wynik: CGImage?
            if przezSCK { wynik = await zSCK(z.id, tresc) } else { wynik = PrywatneAPI.zrzutOkna(z.id) }
            guard let cg = wynik else { continue }
            switch OcenaZrzutu.ocen(cg) {
            case .dobry: return cg
            case .czarny: if zapas == nil { zapas = cg }
            case .pusty: break
            }
        }
        return zapas
    }

    @available(macOS 14.0, *)
    private static func zSCK(_ id: CGWindowID, _ tresc: SCShareableContent?) async -> CGImage? {
        guard let win = tresc?.windows.first(where: { $0.windowID == id }),
              win.frame.width > 1, win.frame.height > 1 else { return nil }
        let cfg = SCStreamConfiguration()
        // Od razu w rozmiarze miniatury (ramka jest w punktach, ekran Retina ma 2 px na punkt).
        let r = OcenaZrzutu.rozmiar(okna: CGSize(width: win.frame.width * 2, height: win.frame.height * 2))
        cfg.width = Int(r.width)
        cfg.height = Int(r.height)
        cfg.showsCursor = false
        return try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: win), configuration: cfg)
    }
}
