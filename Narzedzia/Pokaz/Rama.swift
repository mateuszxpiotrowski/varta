import AppKit
import SwiftUI

// MARK: - Animacje do dokumentacji: rama (ekran, czas, kursor, klawisze, zapis klatek)
//
// Każda scena to wirtualny ekran 1440×900 z wymyśloną zawartością: własna tapeta
// z gradientu, systemowe aplikacje Apple, zmyślone okna, pliki i rozmowy. Nic nie
// pochodzi z komputera, na którym narzędzie działa — nie ma tu zrzutów ekranu.
// Klatki renderuje ImageRenderer (prawdziwe widoki Varty tam, gdzie nie zależą od
// stanu systemu), a ffmpeg składa je w GIF.

enum PokazEkran {
    static let szerokosc: CGFloat = 1440
    static let wysokosc: CGFloat = 900
    /// Domyślna wysokość paska Varty.
    static let pasek: CGFloat = 48
    static var rozmiar: CGSize { CGSize(width: szerokosc, height: wysokosc) }
    /// Górna krawędź paska (y w dół, jak w SwiftUI).
    static var gora: CGFloat { wysokosc - pasek }
    /// Obszar roboczy: cały ekran nad paskiem (pasek menu macOS Varta chowa).
    static var roboczy: CGRect { CGRect(x: 0, y: 0, width: szerokosc, height: gora) }
}

/// Jedna animacja: co widać na wirtualnym ekranie w chwili `t` i jaki jego wycinek trafia do GIF-a.
protocol PokazScena: AnyObject {
    var nazwa: String { get }
    /// Wycinek ekranu w punktach (y w dół).
    var kadr: CGRect { get }
    var czas: Double { get }
    /// Szerokość GIF-a w pikselach.
    var szerokoscGif: Int { get }
    /// Cały ekran w chwili `t`. Wołane po kolei, z rosnącym `t` — sceny z fizyką liczą krok po kroku.
    func klatka(_ t: Double) -> AnyView
}

// MARK: Czas

enum Czas {
    /// 0…1 w przedziale [od, od + trwanie].
    static func postep(_ t: Double, _ od: Double, _ trwanie: Double) -> Double {
        guard trwanie > 0 else { return t >= od ? 1 : 0 }
        return min(1, max(0, (t - od) / trwanie))
    }
    static func plynnie(_ x: Double) -> Double { x * x * (3 - 2 * x) }
    static func wyjscie(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func wejscie(_ x: Double) -> Double { x * x * x }
    static func miedzy(_ a: CGFloat, _ b: CGFloat, _ p: Double) -> CGFloat { a + (b - a) * CGFloat(p) }
    static func miedzy(_ a: CGPoint, _ b: CGPoint, _ p: Double) -> CGPoint {
        CGPoint(x: miedzy(a.x, b.x, p), y: miedzy(a.y, b.y, p))
    }
    static func miedzy(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        CGRect(x: miedzy(a.minX, b.minX, p), y: miedzy(a.minY, b.minY, p),
               width: miedzy(a.width, b.width, p), height: miedzy(a.height, b.height, p))
    }
}

/// Droga kursora: punkty w chwilach, między nimi płynny ruch (ze zwolnieniem na końcach).
struct Trasa {
    var punkty: [(t: Double, p: CGPoint)]

    init(_ punkty: [(Double, CGPoint)]) { self.punkty = punkty.map { (t: $0.0, p: $0.1) } }

    func w(_ t: Double) -> CGPoint {
        guard let pierwszy = punkty.first else { return .zero }
        if t <= pierwszy.t { return pierwszy.p }
        for (a, b) in zip(punkty, punkty.dropFirst()) where t <= b.t {
            let p = Czas.plynnie(Czas.postep(t, a.t, b.t - a.t))
            return Czas.miedzy(a.p, b.p, p)
        }
        return punkty.last!.p
    }
}

/// Trasa do celów, które same się ruszają (koła podglądu dryfują): punkty liczone w chwili klatki.
@MainActor
struct TrasaZywa {
    var punkty: [(t: Double, p: () -> CGPoint)]

    init(_ punkty: [(Double, () -> CGPoint)]) { self.punkty = punkty.map { (t: $0.0, p: $0.1) } }

    func w(_ t: Double) -> CGPoint {
        guard let pierwszy = punkty.first else { return .zero }
        if t <= pierwszy.t { return pierwszy.p() }
        for (a, b) in zip(punkty, punkty.dropFirst()) where t <= b.t {
            return Czas.miedzy(a.p(), b.p(), Czas.plynnie(Czas.postep(t, a.t, b.t - a.t)))
        }
        return punkty.last!.p()
    }
}

// MARK: Kursor i kliknięcia

/// Strzałka macOS narysowana od zera (bez obrazów kursora z systemu).
struct PokazKursor: View {
    var wcisniety = false

    var body: some View {
        StrzalkaKursora()
            .fill(Color.black)
            .overlay(StrzalkaKursora().stroke(Color.white, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round)))
            .frame(width: 14, height: 22)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .scaleEffect(wcisniety ? 0.9 : 1, anchor: .topLeading)
    }
}

struct StrzalkaKursora: Shape {
    func path(in r: CGRect) -> Path {
        let s = r.width / 14
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: 0, y: 19.5 * s))
        p.addLine(to: CGPoint(x: 4.6 * s, y: 15.3 * s))
        p.addLine(to: CGPoint(x: 7.6 * s, y: 21.6 * s))
        p.addLine(to: CGPoint(x: 10.6 * s, y: 20.3 * s))
        p.addLine(to: CGPoint(x: 7.7 * s, y: 14.1 * s))
        p.addLine(to: CGPoint(x: 13.6 * s, y: 14.1 * s))
        p.closeSubpath()
        return p
    }
}

/// Kursor w punkcie (czubek strzałki) i fale po kliknięciach — widać, gdzie i kiedy kliknięto.
struct WarstwaKursora: View {
    let punkt: CGPoint
    var klikniecia: [(t: Double, p: CGPoint)] = []
    var wcisniety = false
    var widoczny = true
    let t: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(klikniecia.enumerated()), id: \.offset) { _, k in
                let p = Czas.postep(t, k.t, 0.45)
                if p > 0 && p < 1 {
                    Circle()
                        .stroke(Color.white.opacity(0.85 * (1 - p)), lineWidth: 2.5)
                        .frame(width: 10 + 34 * p, height: 10 + 34 * p)
                        .position(k.p)
                }
            }
            if widoczny {
                PokazKursor(wcisniety: wcisniety)
                    .position(x: punkt.x + 7, y: punkt.y + 11)
            }
        }
    }
}

/// Czy w chwili `t` trwa któreś przytrzymanie przycisku myszy.
func wcisnietyMysz(_ t: Double, _ przytrzymania: [(od: Double, do: Double)]) -> Bool {
    przytrzymania.contains { t >= $0.od && t <= $0.do }
}

// MARK: Klawisze

/// Naciśnięty klawisz: widoczny od `od` do `do`, potem chwilę gaśnie.
struct PokazKlawisz {
    let znak: String
    let od: Double
    let doCzasu: Double
    init(_ znak: String, _ od: Double, _ doCzasu: Double) {
        self.znak = znak; self.od = od; self.doCzasu = doCzasu
    }
}

/// Klawisze w rogu kadru — widać skrót, który właśnie działa.
struct WarstwaKlawiszy: View {
    let klawisze: [PokazKlawisz]
    let t: Double

    var body: some View {
        let widoczne = klawisze.filter { t >= $0.od && t <= $0.doCzasu + 0.3 }
        HStack(spacing: 6) {
            ForEach(Array(widoczne.enumerated()), id: \.offset) { _, k in
                let wcisniety = t <= k.doCzasu
                let gasnie = wcisniety ? 1 : 1 - Czas.postep(t, k.doCzasu, 0.3)
                Text(k.znak)
                    .font(.system(size: k.znak.count > 2 ? 15 : 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(white: 0.12))
                    .padding(.horizontal, 10)
                    .frame(minWidth: 40, minHeight: 40)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color(white: wcisniety ? 0.80 : 0.95)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.15), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: wcisniety ? 2 : 5, y: wcisniety ? 1 : 3)
                    .offset(y: wcisniety ? 2 : 0)
                    .opacity(gasnie)
            }
        }
    }
}

// MARK: Zapis

@MainActor
enum Zapis {
    static let fps = 25.0

    @discardableResult
    static func renderuj(_ s: PokazScena, do katalog: URL, tylkoKlatka: Double? = nil) throws -> Int {
        try? FileManager.default.removeItem(at: katalog)
        try FileManager.default.createDirectory(at: katalog, withIntermediateDirectories: true)
        let n = tylkoKlatka == nil ? Int((s.czas * fps).rounded()) : 1
        for i in 0..<n {
            let t = tylkoKlatka ?? Double(i) / fps
            // Sceny z fizyką muszą przejść przez wszystkie wcześniejsze chwile.
            if let tk = tylkoKlatka {
                var u = 0.0
                while u < tk { _ = s.klatka(u); u += 1 / fps }
            }
            let widok = s.klatka(t)
                .frame(width: PokazEkran.szerokosc, height: PokazEkran.wysokosc)
                .offset(x: -s.kadr.minX, y: -s.kadr.minY)
                .frame(width: s.kadr.width, height: s.kadr.height, alignment: .topLeading)
                .clipped()
                .environment(\.colorScheme, .dark)
            let r = ImageRenderer(content: widok)
            r.scale = 2
            guard let cg = r.cgImage.flatMap(doSRGB) else { throw NSError(domain: "pokaz", code: 1) }
            let plik = katalog.appendingPathComponent(String(format: "k%04d.png", i))
            try NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: plik)
        }
        return n
    }

    /// Klatki → GIF: jedna paleta na całą animację i rozpraszanie uporządkowane (bayer),
    /// więc nieruchome tło nie migocze, a plik zostaje mały.
    static func gif(_ s: PokazScena, klatki: URL, do plik: URL) throws {
        // format=rgb24: bez kanału alfa. Przezroczyste piksele zajmują w GIF-ie kolor przezroczysty
        // i ffmpeg przestaje kodować same zmiany między klatkami — plik rośnie kilkadziesiąt razy.
        let filtr = "scale=\(s.szerokoscGif):-2:flags=lanczos,format=rgb24,split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];"
            + "[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle"
        let p = Process()
        let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first { FileManager.default.isExecutableFile(atPath: $0) }
        p.executableURL = URL(fileURLWithPath: ffmpeg ?? "/usr/bin/env")
        p.arguments = (ffmpeg == nil ? ["ffmpeg"] : []) + ["-y", "-loglevel", "error", "-framerate", String(Int(fps)),
                       "-i", klatki.appendingPathComponent("k%04d.png").path,
                       "-vf", filtr, "-loop", "0", plik.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw NSError(domain: "ffmpeg", code: Int(p.terminationStatus)) }
    }
}

// MARK: Drobne

/// ImageRenderer oddaje obraz w HDR (PQ, 16 bitów), gdy w widoku są ikony aplikacji — zapisany
/// wprost wygląda na wyblakły. Przerysowanie do 8-bitowego sRGB robi właściwą konwersję.
func doSRGB(_ cg: CGImage) -> CGImage? {
    if cg.colorSpace?.name == CGColorSpace.sRGB && cg.bitsPerComponent == 8 { return cg }
    guard let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    return ctx.makeImage()
}

extension View {
    func doAny() -> AnyView { AnyView(self) }
}

/// Obraz z widoku SwiftUI (miniatury okien, ikony do rozsypania).
@MainActor
func obraz<V: View>(_ v: V, _ rozmiar: CGSize, skala: CGFloat = 2) -> NSImage {
    let r = ImageRenderer(content: v.frame(width: rozmiar.width, height: rozmiar.height)
        .environment(\.colorScheme, .dark))
    r.scale = skala
    guard let cg = r.cgImage.flatMap(doSRGB) else { return NSImage(size: rozmiar) }
    return NSImage(cgImage: cg, size: rozmiar)
}

/// Obraz z widoku AppKit, który rysuje się w `draw(_:)` (kalendarz).
@MainActor
func obraz(widoku v: NSView, skala: CGFloat = 2) -> NSImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * skala),
                               pixelsHigh: Int(v.bounds.height * skala), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = v.bounds.size
    v.appearance = NSAppearance(named: .darkAqua)
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
        v.cacheDisplay(in: v.bounds, to: rep)
    }
    let img = NSImage(size: v.bounds.size)
    img.addRepresentation(rep)
    return img
}
