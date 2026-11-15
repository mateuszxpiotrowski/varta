// Rysuje ikonę Varty i składa z niej Resources/Varta.icns.
// Uruchamiane przez `make ikona`; wynik jest w repozytorium, więc zwykłe budowanie tego nie potrzebuje.
import AppKit

func rysuj(_ bok: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: bok, pixelsHigh: bok,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(bok)
    // Kształt zgodny z siatką ikon macOS: zaokrąglony kwadrat z marginesem.
    let tlo = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let ksztalt = NSBezierPath(roundedRect: tlo, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.20, blue: 0.32, alpha: 1),
                        NSColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 1)])!
        .draw(in: ksztalt, angle: -90)
    ksztalt.addClip()

    // Pasek zadań u dołu…
    let pasek = NSRect(x: tlo.minX, y: tlo.minY, width: tlo.width, height: tlo.height * 0.26)
    NSColor(white: 1, alpha: 0.14).setFill()
    pasek.fill()
    // …z trzema „aplikacjami", środkowa aktywna.
    let k = tlo.width * 0.13
    let kolory = [NSColor(red: 0.35, green: 0.78, blue: 0.98, alpha: 1),
                  NSColor(red: 1.00, green: 0.80, blue: 0.25, alpha: 1),
                  NSColor(red: 0.98, green: 0.42, blue: 0.45, alpha: 1)]
    for (i, kolor) in kolory.enumerated() {
        let x = tlo.midX + CGFloat(i - 1) * k * 1.7 - k / 2
        let r = NSRect(x: x, y: pasek.midY - k / 2 + k * 0.08, width: k, height: k)
        kolor.setFill()
        NSBezierPath(roundedRect: r, xRadius: k * 0.26, yRadius: k * 0.26).fill()
    }
    NSColor.white.setFill()
    let kreska = NSRect(x: tlo.midX - k * 0.35, y: pasek.minY + k * 0.22, width: k * 0.7, height: k * 0.13)
    NSBezierPath(roundedRect: kreska, xRadius: kreska.height / 2, yRadius: kreska.height / 2).fill()

    // Okno nad paskiem — to, czym pasek zarządza.
    let okno = NSRect(x: tlo.minX + tlo.width * 0.2, y: pasek.maxY + tlo.height * 0.12,
                      width: tlo.width * 0.6, height: tlo.height * 0.42)
    NSColor(white: 1, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: okno, xRadius: s * 0.035, yRadius: s * 0.035).fill()
    NSColor(red: 0.16, green: 0.20, blue: 0.32, alpha: 0.9).setFill()
    NSRect(x: okno.minX, y: okno.maxY - okno.height * 0.22, width: okno.width, height: okno.height * 0.22).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let zestaw = fm.temporaryDirectory.appendingPathComponent("Varta.iconset")
try? fm.removeItem(at: zestaw)
try fm.createDirectory(at: zestaw, withIntermediateDirectories: true)
for bok in [16, 32, 128, 256, 512] {
    try rysuj(bok).write(to: zestaw.appendingPathComponent("icon_\(bok)x\(bok).png"))
    try rysuj(bok * 2).write(to: zestaw.appendingPathComponent("icon_\(bok)x\(bok)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", zestaw.path, "-o", "Resources/Varta.icns"]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Resources/Varta.icns gotowe" : "iconutil zawiódł")
