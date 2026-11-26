import AppKit

// MARK: - Animacja rozsypania ikony (okno nad paskiem)
//
// Model ruchu jest w Pyl.swift. Tu: przezroczyste okno nad paskiem — większe od ikony,
// bo pył wylatuje daleko poza pasek — i rysowanie klatek.

enum Rozsypanie {
    /// Okna trwających animacji — trzymane, dopóki pył nie zgaśnie.
    private static var trwajace: Set<NSPanel> = []

    /// Czy animować — tylko przełącznik w ustawieniach Varty. Systemowego „Ogranicz ruch"
    /// celowo nie słuchamy: włączone u użytkownika, który wprost poprosił o tę animację,
    /// wyłączało ją po cichu.
    static var wlaczone: Bool { Settings.shared.animacjaZnikania }

    /// `ramka` — miejsce ikony na ekranie (współrzędne ekranu AppKit, y w górę).
    static func pokaz(ikona: NSImage, ramka: NSRect) {
        guard wlaczone, ramka.width >= 4, ramka.height >= 4 else { return }
        let szer = max(1, Int((ramka.width / Pyl.bok).rounded()))
        let wys = max(1, Int((ramka.height / Pyl.bok).rounded()))
        guard let rgba = piksele(ikona, szer, wys) else { return }
        var los = SystemRandomNumberGenerator()
        let drobiny = Pyl.drobiny(rgba: rgba, szerokosc: szer, wysokosc: wys, los: &los)
        guard !drobiny.isEmpty else { return }

        let m = Pyl.zasiegLewoDol
        let obszar = NSRect(x: ramka.minX - m, y: ramka.minY - m,
                            width: ramka.width + m + Pyl.zasiegPrawo,
                            height: ramka.height + m + Pyl.zasiegGora)
        let okno = NSPanel(contentRect: obszar, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        // Tuż nad paskiem (ten ma .statusBar), pod menu Start i menu podręcznymi.
        okno.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        okno.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        okno.isOpaque = false
        okno.backgroundColor = .clear
        okno.hasShadow = false
        okno.ignoresMouseEvents = true
        okno.isReleasedWhenClosed = false
        okno.hidesOnDeactivate = false

        let widok = WidokPylu(frame: NSRect(origin: .zero, size: obszar.size),
                              ikona: ikona,
                              ramkaIkony: NSRect(origin: NSPoint(x: m, y: m), size: ramka.size),
                              drobiny: drobiny)
        okno.contentView = widok
        okno.orderFrontRegardless()
        dziennikPaska.info("rozsypanie: \(drobiny.count) drobin w \(NSStringFromRect(ramka), privacy: .public)")
        trwajace.insert(okno)
        widok.start { [weak okno] in
            guard let okno else { return }
            okno.orderOut(nil)
            trwajace.remove(okno)
        }
    }

    /// Ikona przeskalowana do siatki drobin: piksele RGBA (alfa przemnożona), wiersz 0 = góra.
    static func piksele(_ ikona: NSImage, _ szer: Int, _ wys: Int) -> [UInt8]? {
        var dane = [UInt8](repeating: 0, count: szer * wys * 4)
        let ok = dane.withUnsafeMutableBytes { bufor -> Bool in
            guard let ctx = CGContext(data: bufor.baseAddress, width: szer, height: wys,
                                      bitsPerComponent: 8, bytesPerRow: szer * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .high
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ikona.draw(in: NSRect(x: 0, y: 0, width: szer, height: wys))
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return ok ? dane : nil
    }
}

/// Rysuje jedną animację: nieoderwana część to prawdziwa ikona (ostra, dokładnie taka jak
/// na pasku), oderwane drobiny — kwadraty w kolorze swojej komórki.
final class WidokPylu: NSView {
    private let ikona: NSImage
    private let ramkaIkony: NSRect
    private let drobiny: [Drobina]
    private let kolory: [CGColor]
    private let koniec: Double
    private var poczatek: CFTimeInterval = 0
    private var zegar: Timer?
    private var poKoncu: (() -> Void)?
    /// Do zrzutów klatek w próbach — pomija zegar.
    var czasRecznie: Double?

    init(frame: NSRect, ikona: NSImage, ramkaIkony: NSRect, drobiny: [Drobina]) {
        self.ikona = ikona
        self.ramkaIkony = ramkaIkony
        self.drobiny = drobiny
        self.kolory = drobiny.map { CGColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
        self.koniec = Pyl.czasTrwania(drobiny)
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    func start(_ gotowe: @escaping () -> Void) {
        poKoncu = gotowe
        poczatek = CACurrentMediaTime()
        let z = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.krok() }
        RunLoop.main.add(z, forMode: .common)
        zegar = z
    }

    private func krok() {
        if CACurrentMediaTime() - poczatek > koniec {
            zegar?.invalidate()
            zegar = nil
            poKoncu?()
            poKoncu = nil
            return
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let t = czasRecznie ?? (CACurrentMediaTime() - poczatek)
        let o = ramkaIkony.origin

        // Ta część ikony, która jeszcze się trzyma: oryginał przycięty do jej komórek.
        var cale: [CGRect] = []
        var lecace: [(Int, KlatkaDrobiny)] = []
        for (i, d) in drobiny.enumerated() {
            guard let k = Pyl.klatka(d, t: t) else { continue }
            if k.oderwana {
                lecace.append((i, k))
            } else {
                cale.append(CGRect(x: o.x + d.x - Pyl.bok / 2, y: o.y + d.y - Pyl.bok / 2,
                                   width: Pyl.bok, height: Pyl.bok))
            }
        }
        if !cale.isEmpty {
            ctx.saveGState()
            ctx.clip(to: cale)
            ikona.draw(in: ramkaIkony)
            ctx.restoreGState()
        }
        for (i, k) in lecace where k.alfa > 0.01 {
            ctx.setAlpha(k.alfa)
            ctx.setFillColor(kolory[i])
            ctx.fill(CGRect(x: o.x + k.x - k.bok / 2, y: o.y + k.y - k.bok / 2, width: k.bok, height: k.bok))
        }
        ctx.setAlpha(1)
    }
}
