import CoreGraphics
import Foundation

/// Przykładowy kursor rysowany w kodzie — gotowy wzór bez szukania pliku na dysku.
struct BuiltInCursor: Identifiable {
    let id: String
    let name: String
    /// `SystemCursor.id`, do którego ten wzór jest dopasowany; nil dla wzorów pojedynczych.
    var role: String?
    /// Krótka etykieta roli na kafelek — pełna nazwa kursora systemowego bywa za długa.
    var label: String?
    /// Wzór, który ma zostać nieruchomy także w zestawie pulsującym.
    var steady = false
    /// Punkt aktywny 0…1 względem klatki.
    var hotspot = center
    var frameCount = 1
    /// Czas jednej klatki w sekundach; 0 dla kursorów nieruchomych.
    var frameDuration: Double = 0
    /// Rysuje klatkę w układzie 0…1 z początkiem w lewym górnym rogu.
    /// `phase` to postęp animacji 0…1 (zawsze 0 dla kursorów nieruchomych).
    let draw: (CGContext, Double) -> Void

    /// Bok rysowanej klatki w pikselach. Kursor i tak jest skalowany do wybranego rozmiaru,
    /// ale zapas pikseli przydaje się przy powiększeniu kursora w Dostępności.
    /// Animacja mnoży ten koszt przez liczbę klatek, więc dostaje mniejszy bok.
    var side: Int { frameCount > 1 ? 192 : 256 }

    func makeAsset() -> CursorAsset? {
        let side = self.side
        let frames = (0..<frameCount).compactMap { index in
            Self.render(side: side) { draw($0, Double(index) / Double(frameCount)) }
        }
        guard frames.count == frameCount else { return nil }
        return CursorAsset(frames: frames,
                           hotspot: CGPoint(x: hotspot.x * Double(side), y: hotspot.y * Double(side)),
                           frameDuration: frameDuration)
    }

    private static func render(side: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Układ 0…1 z początkiem w lewym górnym rogu — tak samo jak punkt aktywny.
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: CGFloat(side), y: -CGFloat(side))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        body(context)
        return context.makeImage()
    }

    /// Wszystko, co aplikacja potrafi narysować — zestawy i wzory pojedyncze.
    static let all: [BuiltInCursor] = palette + CursorSet.all.flatMap(\.cursors)

    /// Kształty bez przypisanej roli — można je nałożyć na dowolny kursor systemowy.
    static let palette: [BuiltInCursor] = [
        BuiltInCursor(id: "circle", name: "Kółko") { c, _ in
            paint(c, circle(radius: 0.38), fill: Ink.light, stroke: Ink.dark, width: 0.055)
        },
        BuiltInCursor(id: "circle.dark", name: "Kółko ciemne") { c, _ in
            paint(c, circle(radius: 0.38), fill: Ink.dark, stroke: Ink.light, width: 0.055)
        },
        BuiltInCursor(id: "ring", name: "Pierścień") { c, _ in
            outlined(c, circle(radius: 0.33), width: 0.13)
        },
        BuiltInCursor(id: "dot", name: "Kropka") { c, _ in
            paint(c, circle(radius: 0.14), fill: Ink.light, stroke: Ink.dark, width: 0.05)
        },
        BuiltInCursor(id: "crosshair", name: "Celownik") { c, _ in
            let path = CGMutablePath()
            for (from, to) in [(0.05, 0.38), (0.62, 0.95)] {
                path.move(to: CGPoint(x: 0.5, y: from)); path.addLine(to: CGPoint(x: 0.5, y: to))
                path.move(to: CGPoint(x: from, y: 0.5)); path.addLine(to: CGPoint(x: to, y: 0.5))
            }
            outlined(c, path, width: 0.05)
        },
        BuiltInCursor(id: "arrow", name: "Strzałka", hotspot: CGPoint(x: 0.09, y: 0.04)) { c, _ in
            let path = CGMutablePath()
            path.addLines(between: [
                CGPoint(x: 0.09, y: 0.04), CGPoint(x: 0.09, y: 0.78), CGPoint(x: 0.28, y: 0.62),
                CGPoint(x: 0.41, y: 0.93), CGPoint(x: 0.55, y: 0.87), CGPoint(x: 0.42, y: 0.57),
                CGPoint(x: 0.64, y: 0.55),
            ])
            path.closeSubpath()
            paint(c, path, fill: Ink.light, stroke: Ink.dark, width: 0.05)
        },
        BuiltInCursor(id: "square", name: "Kwadrat") { c, _ in
            let path = CGPath(roundedRect: CGRect(x: 0.13, y: 0.13, width: 0.74, height: 0.74),
                              cornerWidth: 0.1, cornerHeight: 0.1, transform: nil)
            paint(c, path, fill: Ink.light, stroke: Ink.dark, width: 0.055)
        },
        BuiltInCursor(id: "heart", name: "Serce") { c, _ in
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0.5, y: 0.88))
            path.addCurve(to: CGPoint(x: 0.08, y: 0.37), control1: CGPoint(x: 0.19, y: 0.73), control2: CGPoint(x: 0.08, y: 0.57))
            path.addCurve(to: CGPoint(x: 0.5, y: 0.30), control1: CGPoint(x: 0.08, y: 0.16), control2: CGPoint(x: 0.36, y: 0.13))
            path.addCurve(to: CGPoint(x: 0.92, y: 0.37), control1: CGPoint(x: 0.64, y: 0.13), control2: CGPoint(x: 0.92, y: 0.16))
            path.addCurve(to: CGPoint(x: 0.5, y: 0.88), control1: CGPoint(x: 0.92, y: 0.57), control2: CGPoint(x: 0.81, y: 0.73))
            path.closeSubpath()
            paint(c, path, fill: Ink.red, stroke: Ink.light, width: 0.05)
        },
        BuiltInCursor(id: "spinner", name: "Kręciołek", frameCount: 12, frameDuration: 1.0 / 12) { c, phase in
            let ticks = 12
            let head = phase * Double(ticks)
            for tick in 0..<ticks {
                // Kreska pod głowicą świeci najmocniej, kolejne za nią gasną.
                let behind = (head - Double(tick) + Double(ticks)).truncatingRemainder(dividingBy: Double(ticks))
                let alpha = max(0.12, 1 - behind / 7)
                let angle = Double(tick) / Double(ticks) * 2 * .pi
                let path = CGMutablePath()
                path.addLines(between: [point(angle, radius: 0.20), point(angle, radius: 0.40)])
                outlined(c, path, width: 0.07, alpha: alpha)
            }
        },
        BuiltInCursor(id: "pulse", name: "Puls", frameCount: 12, frameDuration: 1.0 / 15) { c, phase in
            c.addPath(circle(radius: 0.17 + 0.27 * phase))
            c.setStrokeColor(fade(Ink.blue, 1 - phase))
            c.setLineWidth(0.06)
            c.strokePath()
            paint(c, circle(radius: 0.13), fill: Ink.light, stroke: Ink.dark, width: 0.05)
        },
    ]
}

// MARK: - Zestawy

/// Komplet wzorów zbudowany z jednego kształtu bazowego — po jednym na każdy kursor systemowy.
/// Kształt mówi, co kursor robi: pełny działa, obrys chwyta, groty pokazują kierunek,
/// a to, co w systemie trwa (czekanie, link, znikanie), rusza się.
struct CursorSet: Identifiable {
    let id: String
    let name: String
    let summary: String
    /// Kształt bazowy wokół punktu, o zadanej połowie szerokości i wysokości.
    fileprivate let shape: (CGPoint, CGFloat, CGFloat) -> CGPath
    /// Kolor wyróżnienia zestawu — link, alias i puls.
    fileprivate let accent: CGColor
    /// Wypełnienie i obrys. Zamiana ról daje zestaw o odwróconym kontraście.
    fileprivate var fill: CGColor = Ink.light
    fileprivate var stroke: CGColor = Ink.dark
    /// Grubość obrysu — grubszy znaczy czytelniejszy z daleka.
    fileprivate var line: CGFloat = 0.05
    /// Czy wszystkie nieruchome kursory zestawu mają pulsować.
    var pulsing = false

    /// Podpis na liście.
    var subtitle: String {
        pulsing ? "\(cursors.count) kursorów · animacja" : "\(cursors.count) kursorów"
    }

    static let all: [CursorSet] = [
        CursorSet(id: "balls", name: "Kulki",
                  summary: "Miękki zestaw z koła. Pełna kulka zamiast strzałki, belka w tekście.",
                  shape: ellipse, accent: Ink.blue),
        CursorSet(id: "squares", name: "Kwadraty",
                  summary: "Kanciasty zestaw z zaokrąglonego kwadratu. Czytelny nawet w małym rozmiarze.",
                  shape: roundedSquare, accent: Ink.violet),
        CursorSet(id: "diamonds", name: "Romby",
                  summary: "Ostry zestaw z rombu. Wierzchołki same wskazują kierunek.",
                  shape: diamond, accent: Ink.orange),
        CursorSet(id: "contrast", name: "Kontrast",
                  summary: "Ciemne wypełnienie i gruby jasny obrys. Dla tych, którym zwykły kursor ucieka z oczu.",
                  shape: ellipse, accent: Ink.orange,
                  fill: Ink.dark, stroke: Ink.light, line: 0.1),
        CursorSet(id: "outline", name: "Obrysy",
                  summary: "Same kontury — kursor pokazuje, gdzie jest, i nie zasłania tego, na co patrzysz.",
                  shape: ellipse, accent: Ink.blue,
                  fill: Ink.clear, stroke: Ink.dark, line: 0.07),
        CursorSet(id: "pulses", name: "Pulsy",
                  summary: "Puls na każdym kursorze: koło z falą, która rozchodzi się w kółko. "
                         + "Kursory, które już się ruszają — czekanie, link, znikanie — zachowują swój ruch.",
                  shape: ellipse, accent: Ink.blue, pulsing: true),
    ]

    static func named(_ id: String) -> CursorSet? { all.first { $0.id == id } }

    /// Wzór z tego zestawu przeznaczony dla danego kursora systemowego.
    func cursor(for role: String) -> BuiltInCursor? { cursors.first { $0.role == role } }

    var cursors: [BuiltInCursor] { pulsing ? built.map(pulsed) : built }

    /// Dokłada falę rozchodzącą się wokół kształtu. Kursory, które już mają własną animację,
    /// zostawiamy w spokoju — dwa ruchy naraz tylko męczą oko.
    private func pulsed(_ cursor: BuiltInCursor) -> BuiltInCursor {
        guard cursor.frameCount == 1, !cursor.steady else { return cursor }
        let (shape, accent, draw, origin) = (self.shape, self.accent, cursor.draw, cursor.hotspot)
        return BuiltInCursor(id: cursor.id, name: cursor.name, role: cursor.role, label: cursor.label,
                             hotspot: cursor.hotspot, frameCount: 12, frameDuration: 1.0 / 15) { c, phase in
            let radius = 0.30 + 0.19 * phase
            c.addPath(shape(origin, radius, radius))
            c.setStrokeColor(fade(accent, 1 - phase))
            c.setLineWidth(0.055)
            c.strokePath()
            draw(c, 0)
        }
    }

    private var built: [BuiltInCursor] {
        let brush = Brush(shape: shape, accent: accent, fill: fill, stroke: stroke, line: line)

        func make(_ slug: String, _ label: String, role: String, hotspot: CGPoint = center,
                  frames: Int = 1, duration: Double = 0, steady: Bool = false,
                  _ draw: @escaping (Brush, CGContext, Double) -> Void) -> BuiltInCursor {
            BuiltInCursor(id: "\(id).\(slug)", name: "\(name): \(label.lowercased())", role: role, label: label,
                          steady: steady, hotspot: hotspot,
                          frameCount: frames, frameDuration: duration) { context, phase in
                draw(brush, context, phase)
            }
        }

        return [
            make("arrow", "Strzałka", role: "com.apple.coregraphics.Arrow") { b, c, _ in
                b.base(c, radius: 0.32)
            },
            make("ibeam", "Tekst", role: "com.apple.coregraphics.IBeam", steady: true) { b, c, _ in
                b.text(c, vertical: true)
            },
            make("ibeam.vertical", "Tekst pionowy", role: "com.apple.cursor.26", steady: true) { b, c, _ in
                b.text(c, vertical: false)
            },
            // Link ma zaczepiać uwagę, więc puls jest wyraźnie szybszy niż pozostałe animacje.
            make("link", "Link", role: "com.apple.cursor.13", frames: 10, duration: 1.0 / 30) { b, c, phase in
                c.addPath(b.path(radius: 0.22 + 0.22 * phase))
                c.setStrokeColor(fade(b.accent, 1 - phase))
                c.setLineWidth(0.05)
                c.strokePath()
                b.base(c, radius: 0.2, fill: b.accent, stroke: Ink.light, width: 0.045)
            },
            make("wait", "Czekanie", role: "com.apple.coregraphics.Wait", frames: 12, duration: 1.0 / 12) { b, c, phase in
                let count = 8
                let head = phase * Double(count)
                for index in 0..<count {
                    let behind = (head - Double(index) + Double(count)).truncatingRemainder(dividingBy: Double(count))
                    let alpha = max(0.18, 1 - behind / 5.5)
                    b.base(c, at: point(Double(index) / Double(count) * 2 * .pi, radius: 0.33), radius: 0.1,
                           fill: fade(Ink.light, alpha), stroke: fade(Ink.dark, alpha), width: 0.04)
                }
            },
            make("openHand", "Otwarta dłoń", role: "com.apple.cursor.12") { b, c, _ in
                outlined(c, b.path(radius: 0.3), width: 0.11, light: b.fill, dark: b.stroke)
            },
            make("closedHand", "Zamknięta dłoń", role: "com.apple.cursor.11") { b, c, _ in
                b.base(c, radius: 0.22, fill: b.stroke, stroke: b.fill)
            },
            make("crosshair", "Celownik", role: "com.apple.cursor.20") { b, c, _ in
                let ticks = CGMutablePath()
                for quarter in 0..<4 {
                    let angle = Double(quarter) * .pi / 2
                    ticks.addLines(between: [point(angle, radius: 0.30), point(angle, radius: 0.45)])
                }
                outlined(c, ticks, width: 0.05, light: b.fill, dark: b.stroke)
                outlined(c, b.path(radius: 0.2), width: 0.07, light: b.fill, dark: b.stroke)
            },
            make("denied", "Zakaz", role: "com.apple.cursor.3") { b, c, _ in
                b.base(c, radius: 0.33, fill: Ink.red, stroke: b.fill)
                let bar = CGMutablePath()
                bar.addLines(between: [point(-.pi / 4, radius: 0.24), point(3 * .pi / 4, radius: 0.24)])
                c.addPath(bar)
                c.setStrokeColor(Ink.light)
                c.setLineWidth(0.09)
                c.strokePath()
            },
            make("contextMenu", "Menu", role: "com.apple.cursor.24", hotspot: badgedCenter) { b, c, _ in
                b.base(c, at: badgedCenter, radius: 0.3)
                b.badge(c, fill: Ink.dark) { inner in
                    for offset in [-0.09, 0.0, 0.09] {
                        inner.addPath(circle(CGPoint(x: offset, y: 0), radius: 0.035))
                    }
                    inner.setFillColor(Ink.light)
                    inner.fillPath()
                }
            },
            make("copy", "Kopiowanie", role: "com.apple.cursor.5", hotspot: badgedCenter) { b, c, _ in
                b.base(c, at: badgedCenter, radius: 0.3)
                b.badge(c, fill: Ink.green) { inner in
                    let plus = CGMutablePath()
                    plus.addLines(between: [CGPoint(x: -0.1, y: 0), CGPoint(x: 0.1, y: 0)])
                    plus.addLines(between: [CGPoint(x: 0, y: -0.1), CGPoint(x: 0, y: 0.1)])
                    inner.addPath(plus)
                    inner.setStrokeColor(Ink.light)
                    inner.setLineWidth(0.055)
                    inner.strokePath()
                }
            },
            make("alias", "Alias", role: "com.apple.cursor.2", hotspot: badgedCenter) { b, c, _ in
                b.base(c, at: badgedCenter, radius: 0.3)
                b.badge(c, fill: b.accent) { inner in
                    let arrow = CGMutablePath()
                    arrow.addLines(between: [CGPoint(x: -0.09, y: 0.09), CGPoint(x: 0.08, y: -0.08)])
                    arrow.addLines(between: [CGPoint(x: -0.02, y: -0.08), CGPoint(x: 0.08, y: -0.08), CGPoint(x: 0.08, y: 0.02)])
                    inner.addPath(arrow)
                    inner.setStrokeColor(Ink.light)
                    inner.setLineWidth(0.05)
                    inner.strokePath()
                }
            },
            make("resizeLeftRight", "Rozmiar ↔", role: "com.apple.cursor.19") { b, c, _ in
                b.base(c, radius: 0.17)
                arrowhead(c, angle: 0, distance: 0.34)
                arrowhead(c, angle: .pi, distance: 0.34)
            },
            make("resizeUpDown", "Rozmiar ↕", role: "com.apple.cursor.23") { b, c, _ in
                b.base(c, radius: 0.17)
                arrowhead(c, angle: .pi / 2, distance: 0.34)
                arrowhead(c, angle: -.pi / 2, distance: 0.34)
            },
            make("resizeLeft", "Rozmiar ←", role: "com.apple.cursor.17") { b, c, _ in
                b.base(c, radius: 0.2)
                arrowhead(c, angle: .pi, distance: 0.36)
            },
            make("resizeRight", "Rozmiar →", role: "com.apple.cursor.18") { b, c, _ in
                b.base(c, radius: 0.2)
                arrowhead(c, angle: 0, distance: 0.36)
            },
            make("resizeUp", "Rozmiar ↑", role: "com.apple.cursor.21") { b, c, _ in
                b.base(c, radius: 0.2)
                arrowhead(c, angle: -.pi / 2, distance: 0.36)
            },
            make("resizeDown", "Rozmiar ↓", role: "com.apple.cursor.22") { b, c, _ in
                b.base(c, radius: 0.2)
                arrowhead(c, angle: .pi / 2, distance: 0.36)
            },
            make("disappear", "Znikanie", role: "com.apple.cursor.25", frames: 12, duration: 1.0 / 20) { b, c, phase in
                let left = 1 - phase
                for index in 0..<5 {
                    b.base(c, at: point(Double(index) / 5 * 2 * .pi, radius: 0.42 * phase), radius: 0.02 + 0.07 * left,
                           fill: fade(Ink.light, left), stroke: fade(Ink.dark, left), width: 0.035)
                }
                b.base(c, radius: 0.04 + 0.24 * left, fill: fade(Ink.light, left), stroke: fade(Ink.dark, left))
            },
        ]
    }
}

/// Rysuje kształtem bazowym zestawu — dzięki temu wszystkie zestawy mają ten sam kod, a inny charakter.
fileprivate struct Brush {
    let shape: (CGPoint, CGFloat, CGFloat) -> CGPath
    let accent: CGColor
    let fill: CGColor
    let stroke: CGColor
    let line: CGFloat

    func path(at origin: CGPoint = center, radius: CGFloat) -> CGPath { shape(origin, radius, radius) }

    /// Jasność obrysu zestawu — po niej dobieramy kolor znaków na odznakach i w belce tekstowej.
    var onStroke: CGColor { stroke === Ink.light ? Ink.dark : Ink.light }

    func base(_ c: CGContext, at origin: CGPoint = center, radius: CGFloat,
              fill: CGColor? = nil, stroke: CGColor? = nil, width: CGFloat? = nil) {
        paint(c, shape(origin, radius, radius),
              fill: fill ?? self.fill, stroke: stroke ?? self.stroke, width: width ?? line)
    }

    /// Kursor tekstowy: prawdziwa belka z płaskich linii, wspólna dla wszystkich zestawów —
    /// tak samo jak groty kierunkowe niesie znaczenie, a nie charakter zestawu.
    func text(_ c: CGContext, vertical: Bool) {
        paint(c, iBeam(vertical: vertical), fill: fill, stroke: stroke, width: min(line, 0.05))
    }

    /// Mała odznaka w prawym dolnym rogu; `glyph` rysuje w układzie wyśrodkowanym na odznace.
    func badge(_ c: CGContext, fill: CGColor, glyph: (CGContext) -> Void) {
        let origin = CGPoint(x: 0.74, y: 0.74)
        paint(c, shape(origin, 0.24, 0.24), fill: fill, stroke: stroke, width: line)
        c.saveGState()
        c.translateBy(x: origin.x, y: origin.y)
        glyph(c)
        c.restoreGState()
    }
}

// MARK: - Narzędzia rysowania

/// Kolory dobrane tak, by kursor był widoczny i na jasnym, i na ciemnym tle.
private enum Ink {
    static let dark = CGColor(srgbRed: 0.09, green: 0.09, blue: 0.11, alpha: 1)
    static let light = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let blue = CGColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
    static let red = CGColor(srgbRed: 0.93, green: 0.22, blue: 0.3, alpha: 1)
    static let green = CGColor(srgbRed: 0.18, green: 0.74, blue: 0.35, alpha: 1)
    static let violet = CGColor(srgbRed: 0.55, green: 0.35, blue: 0.95, alpha: 1)
    static let orange = CGColor(srgbRed: 1, green: 0.55, blue: 0.1, alpha: 1)
    /// Puste wypełnienie — zestaw „Obrysy” pokazuje sam kontur.
    static let clear = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)
}

private let center = CGPoint(x: 0.5, y: 0.5)
/// Środek kształtu w kursorach z odznaką — przesunięty, żeby odznaka zmieściła się w klatce.
private let badgedCenter = CGPoint(x: 0.42, y: 0.42)

private func fade(_ color: CGColor, _ alpha: Double) -> CGColor {
    color.copy(alpha: alpha) ?? color
}

/// Kształty bazowe zestawów.
private func ellipse(_ origin: CGPoint, _ halfWidth: CGFloat, _ halfHeight: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: origin.x - halfWidth, y: origin.y - halfHeight,
                             width: halfWidth * 2, height: halfHeight * 2), transform: nil)
}

private func roundedSquare(_ origin: CGPoint, _ halfWidth: CGFloat, _ halfHeight: CGFloat) -> CGPath {
    let corner = min(halfWidth, halfHeight) * 0.42
    return CGPath(roundedRect: CGRect(x: origin.x - halfWidth, y: origin.y - halfHeight,
                                      width: halfWidth * 2, height: halfHeight * 2),
                  cornerWidth: corner, cornerHeight: corner, transform: nil)
}

private func diamond(_ origin: CGPoint, _ halfWidth: CGFloat, _ halfHeight: CGFloat) -> CGPath {
    // Romb ma mniejsze pole niż koło o tym samym promieniu, więc lekko go powiększamy.
    let (w, h) = (halfWidth * 1.14, halfHeight * 1.14)
    let path = CGMutablePath()
    path.addLines(between: [CGPoint(x: origin.x, y: origin.y - h), CGPoint(x: origin.x + w, y: origin.y),
                            CGPoint(x: origin.x, y: origin.y + h), CGPoint(x: origin.x - w, y: origin.y)])
    path.closeSubpath()
    return path
}

/// Belka kursora tekstowego z samych płaskich linii: pionowa kreska i poprzeczki u góry i u dołu.
private func iBeam(vertical: Bool) -> CGPath {
    let stem: CGFloat = 0.05      // połowa grubości kreski
    let cap: CGFloat = 0.17       // połowa szerokości poprzeczki
    let thickness: CGFloat = 0.06 // grubość poprzeczki
    let (near, far): (CGFloat, CGFloat) = (0.13, 0.87)

    let outline: [(CGFloat, CGFloat)] = [
        (0.5 - cap, near), (0.5 + cap, near), (0.5 + cap, near + thickness),
        (0.5 + stem, near + thickness), (0.5 + stem, far - thickness), (0.5 + cap, far - thickness),
        (0.5 + cap, far), (0.5 - cap, far), (0.5 - cap, far - thickness),
        (0.5 - stem, far - thickness), (0.5 - stem, near + thickness), (0.5 - cap, near + thickness),
    ]
    let path = CGMutablePath()
    path.addLines(between: outline.map { vertical ? CGPoint(x: $0.0, y: $0.1) : CGPoint(x: $0.1, y: $0.0) })
    path.closeSubpath()
    return path
}

private func circle(_ origin: CGPoint = center, radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2),
           transform: nil)
}

/// Punkt na okręgu wokół środka; kąt 0 jest na górze i rośnie zgodnie z ruchem wskazówek zegara.
private func point(_ angle: Double, radius: Double) -> CGPoint {
    CGPoint(x: 0.5 + radius * sin(angle), y: 0.5 - radius * cos(angle))
}

private func paint(_ c: CGContext, _ path: CGPath, fill: CGColor, stroke: CGColor, width: CGFloat) {
    c.addPath(path)
    c.setFillColor(fill)
    c.fillPath()
    c.addPath(path)
    c.setStrokeColor(stroke)
    c.setLineWidth(width)
    c.strokePath()
}

/// Jasna linia w ciemnej obwódce — czytelna na każdym tle.
private func outlined(_ c: CGContext, _ path: CGPath, width: CGFloat, alpha: Double = 1,
                      light: CGColor = Ink.light, dark: CGColor = Ink.dark) {
    c.addPath(path)
    c.setStrokeColor(fade(dark, alpha))
    c.setLineWidth(width + 0.045)
    c.strokePath()
    c.addPath(path)
    c.setStrokeColor(fade(light, alpha))
    c.setLineWidth(width)
    c.strokePath()
}

/// Grot kierunkowy obok kształtu; kąt 0 wskazuje w prawo i rośnie zgodnie z ruchem wskazówek zegara.
/// Jest wspólny dla wszystkich zestawów, bo niesie znaczenie, a nie charakter.
private func arrowhead(_ c: CGContext, angle: Double, distance: CGFloat) {
    let size: CGFloat = 0.13
    c.saveGState()
    c.translateBy(x: 0.5, y: 0.5)
    c.rotate(by: angle)
    c.translateBy(x: distance, y: 0)
    let path = CGMutablePath()
    path.addLines(between: [CGPoint(x: -size * 0.75, y: -size), CGPoint(x: size * 0.75, y: 0),
                            CGPoint(x: -size * 0.75, y: size)])
    path.closeSubpath()
    paint(c, path, fill: Ink.light, stroke: Ink.dark, width: 0.05)
    c.restoreGState()
}

/// Obrazy wzorów — rysowane raz, przy pierwszym użyciu.
@MainActor
enum BuiltInLibrary {
    private static var cache: [String: CursorAsset] = [:]

    static func asset(_ id: String) -> CursorAsset? {
        if let cached = cache[id] { return cached }
        guard let cursor = BuiltInCursor.all.first(where: { $0.id == id }), let asset = cursor.makeAsset() else { return nil }
        cache[id] = asset
        return asset
    }
}
