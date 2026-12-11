import AppKit
import SwiftUI

// MARK: - Animacja rozsypania (okno nad paskiem i podglądem)
//
// Model ruchu jest w Pyl.swift. Tu: przezroczyste okno — większe od rozsypywanego obrazu,
// bo pył wylatuje daleko poza niego — i rysowanie klatek. Rozsypuje się ikona znikająca
// z paska i karta podglądu okna zamykanego krzyżykiem.

enum Rozsypanie {
    /// Okna trwających animacji — trzymane, dopóki pył nie zgaśnie.
    private static var trwajace: Set<NSPanel> = []

    /// Czy animować — rozstrzyga wyłącznie przełącznik w ustawieniach Varty. „Ogranicz ruch"
    /// decyduje tylko o jego wartości początkowej (`Settings.domyslnieAnimacjaZnikania`).
    /// Sprawdzane także tutaj wyłączało pył po cichu komuś, kto ma przełącznik włączony:
    /// w ustawieniach „tak", na ekranie nic.
    static var wlaczone: Bool { Settings.shared.animacjaZnikania }

    /// `ramka` — miejsce obrazu na ekranie (współrzędne ekranu AppKit, y w górę).
    static func pokaz(obraz: NSImage, ramka: NSRect) {
        guard wlaczone, ramka.width >= 4, ramka.height >= 4 else { return }
        let bok = Pyl.bok(dla: ramka.size)
        // Siatka zaokrąglona w górę: przykrywa cały obraz. Zaokrąglona do najbliższej
        // bywała węższa od karty podglądu (bok nie dzieli jej szerokości) i pasek przy
        // prawej albo górnej krawędzi znikał w pierwszej klatce — tamtędy nie szły ani
        // komórki z oryginałem, ani drobiny.
        let (szer, wys) = Pyl.siatka(dla: ramka.size, bok: bok)
        guard let rgba = piksele(obraz, szer, wys,
                                 rozmiar: CGSize(width: ramka.width / bok, height: ramka.height / bok))
        else { return }
        var los = SystemRandomNumberGenerator()
        let drobiny = Pyl.drobiny(rgba: rgba, szerokosc: szer, wysokosc: wys, bok: bok, los: &los)
        guard !drobiny.isEmpty else { return }

        let m = Pyl.zasiegLewoDol
        let obszar = NSRect(x: ramka.minX - m, y: ramka.minY - m,
                            width: ramka.width + m + Pyl.zasiegPrawo,
                            height: ramka.height + m + Pyl.zasiegGora)
        let okno = NSPanel(contentRect: obszar, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        // Nad paskiem (.statusBar) i podglądem okien (WindowPeek.poziom) — rozsypuje się
        // także karta podglądu — ale pod menu Start i menu podręcznymi.
        okno.level = NSWindow.Level(rawValue: WindowPeek.poziom.rawValue + 1)
        okno.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        okno.isOpaque = false
        okno.backgroundColor = .clear
        okno.hasShadow = false
        okno.ignoresMouseEvents = true
        okno.isReleasedWhenClosed = false
        okno.hidesOnDeactivate = false

        let widok = WidokPylu(frame: NSRect(origin: .zero, size: obszar.size),
                              obraz: obraz,
                              ramkaObrazu: NSRect(origin: NSPoint(x: m, y: m), size: ramka.size),
                              drobiny: drobiny, bok: bok)
        okno.contentView = widok
        okno.orderFrontRegardless()
        // `.notice`, nie `.info`: te drugie nie trafiają na dysk i w `log show` ich nie ma.
        dziennikPaska.notice("rozsypanie: \(drobiny.count) drobin w \(NSStringFromRect(ramka), privacy: .public)")
        trwajace.insert(okno)
        widok.start { [weak okno] in
            guard let okno else { return }
            okno.orderOut(nil)
            trwajace.remove(okno)
        }
    }

    /// Obraz przeskalowany do siatki drobin: piksele RGBA (alfa przemnożona), wiersz 0 = góra.
    /// `rozmiar` — obraz w komórkach, bez rozciągania: leży w lewym dolnym rogu, tak jak
    /// liczą się położenia drobin; ostatnia kolumna i rząd siatki mogą być nim pokryte
    /// tylko w części (drobina jest wtedy bledsza).
    static func piksele(_ obraz: NSImage, _ szer: Int, _ wys: Int, rozmiar: CGSize? = nil) -> [UInt8]? {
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
            let r = rozmiar ?? CGSize(width: szer, height: wys)
            obraz.draw(in: NSRect(x: 0, y: 0, width: r.width, height: r.height))
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        return ok ? dane : nil
    }
}

/// Rysuje jedną animację: nieoderwana część to prawdziwy obraz (ostry, dokładnie taki jak
/// na pasku czy w podglądzie), oderwane drobiny — kwadraty w kolorze swojej komórki.
final class WidokPylu: NSView {
    private let obraz: NSImage
    private let ramkaObrazu: NSRect
    private let drobiny: [Drobina]
    private let bok: CGFloat
    private let kolory: [CGColor]
    private let koniec: Double
    private var poczatek: CFTimeInterval = 0
    private var zegar: Timer?
    private var poKoncu: (() -> Void)?
    /// Do zrzutów klatek w próbach — pomija zegar.
    var czasRecznie: Double?

    init(frame: NSRect, obraz: NSImage, ramkaObrazu: NSRect, drobiny: [Drobina], bok: CGFloat = Pyl.bok) {
        self.obraz = obraz
        self.ramkaObrazu = ramkaObrazu
        self.drobiny = drobiny
        self.bok = bok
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
        let o = ramkaObrazu.origin

        // Ta część obrazu, która jeszcze się trzyma: oryginał przycięty do jej komórek.
        var cale: [CGRect] = []
        var lecace: [(Int, KlatkaDrobiny)] = []
        for (i, d) in drobiny.enumerated() {
            guard let k = Pyl.klatka(d, t: t, bok: bok) else { continue }
            if k.oderwana {
                lecace.append((i, k))
            } else {
                cale.append(CGRect(x: o.x + d.x - bok / 2, y: o.y + d.y - bok / 2, width: bok, height: bok))
            }
        }
        if !cale.isEmpty {
            ctx.saveGState()
            ctx.clip(to: cale)
            obraz.draw(in: ramkaObrazu)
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

/// Widok AppKit pod widokiem SwiftUI — przez niego wiadomo, gdzie ten jest na ekranie
/// i w którym oknie (menu wyrasta z przycisku, pył startuje z miejsca karty podglądu).
class Kotwica {
    weak var widok: NSView?

    /// Ramka widoku na ekranie (AppKit, y w górę); `nil`, gdy nie jest w oknie.
    var naEkranie: NSRect? {
        guard let v = widok, let okno = v.window else { return nil }
        return okno.convertToScreen(v.convert(v.bounds, to: nil))
    }
}

struct UchwytKotwicy: NSViewRepresentable {
    let kotwica: Kotwica
    func makeNSView(context: Context) -> NSView { let v = NSView(); kotwica.widok = v; return v }
    func updateNSView(_ v: NSView, context: Context) { kotwica.widok = v }
}
