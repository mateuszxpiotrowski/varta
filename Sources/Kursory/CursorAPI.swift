import Foundation
import CoreGraphics

/// Prywatne API WindowServera do podmiany kursorów systemowych (to samo, którego używa Mousecape).
/// Funkcje ładujemy przez dlsym, żeby brak symbolu w przyszłej wersji macOS dawał błąd zamiast crasha.
enum CursorAPI {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias RegisterFn = @convention(c) (
        Int32,                      // connection
        UnsafePointer<CChar>,       // nazwa kursora
        Bool,                       // setGlobally
        Bool,                       // instantly
        CGSize,                     // rozmiar jednej klatki w punktach
        CGPoint,                    // hotspot w punktach
        UInt,                       // liczba klatek
        CGFloat,                    // czas klatki w sekundach
        CFArray,                    // obrazy (1x, 2x, 5x, 10x), klatki ułożone pionowo
        UnsafeMutablePointer<Int32> // seed
    ) -> Int32
    private typealias CopyFn = @convention(c) (
        Int32, UnsafePointer<CChar>,
        UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>,
        UnsafeMutablePointer<UInt>, UnsafeMutablePointer<CGFloat>,
        UnsafeMutablePointer<Unmanaged<CFArray>?>
    ) -> Int32

    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    private static let mainConnection: MainConnectionFn? = symbol("CGSMainConnectionID")
    private static let registerFn: RegisterFn? = symbol("CGSRegisterCursorWithImages")
    private static let copyFn: CopyFn? = symbol("CGSCopyRegisteredCursorImages")

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle = dlopen(coreGraphics, RTLD_NOW), let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    enum Failure: LocalizedError {
        case unavailable(String)
        case error(String, Int32)

        var errorDescription: String? {
            switch self {
            case .unavailable(let name):
                return "Ta wersja macOS nie udostępnia funkcji \(name)."
            case .error(let name, let code):
                return "\(name) zwróciło błąd \(code)."
            }
        }
    }

    /// Kursor w postaci, w jakiej trzyma go WindowServer.
    struct Registered {
        var size: CGSize
        var hotspot: CGPoint
        var frameCount: Int
        var frameDuration: Double
        var images: [CGImage]
    }

    static func register(name: String, cursor: Registered) throws {
        guard let mainConnection else { throw Failure.unavailable("CGSMainConnectionID") }
        guard let registerFn else { throw Failure.unavailable("CGSRegisterCursorWithImages") }
        var seed: Int32 = 0
        let result = name.withCString { cName in
            registerFn(mainConnection(), cName, true, true, cursor.size, cursor.hotspot,
                       UInt(cursor.frameCount), CGFloat(cursor.frameDuration), cursor.images as CFArray, &seed)
        }
        guard result == 0 else { throw Failure.error("CGSRegisterCursorWithImages(\(name))", result) }
    }

    /// Aktualnie zarejestrowany kursor o tej nazwie albo nil, jeśli nie istnieje.
    static func copy(name: String) -> Registered? {
        guard let mainConnection, let copyFn else { return nil }
        var size = CGSize.zero, hotspot = CGPoint.zero
        var frameCount: UInt = 0, frameDuration: CGFloat = 0
        var images: Unmanaged<CFArray>?
        let result = name.withCString { cName in
            copyFn(mainConnection(), cName, &size, &hotspot, &frameCount, &frameDuration, &images)
        }
        guard result == 0, let array = images?.takeRetainedValue() as? [CGImage], !array.isEmpty else { return nil }
        return Registered(size: size, hotspot: hotspot, frameCount: Int(frameCount),
                          frameDuration: Double(frameDuration), images: array)
    }
}

enum CursorRenderer {
    /// Skale, w jakich macOS trzyma obrazy kursorów (5x i 10x są używane przy powiększeniu kursora w Dostępności).
    private static let scales = [1, 2, 5, 10]
    private static let maxPixels = 16_000_000

    /// Rysuje klatki jedna pod drugą (klatka 0 na górze) w każdej skali.
    static func representations(of asset: CursorAsset, pointSize: CGSize) -> [CGImage] {
        let frameCount = asset.frames.count
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var images: [CGImage] = []

        // Dłuższa animacja w skali 10x to kilka megabajtów na jeden kursor, a 10x działa tylko
        // przy maksymalnym powiększeniu kursora w Dostępności — przy animacji je pomijamy.
        for scale in frameCount > 4 ? scales.dropLast() : scales[...] {
            let frameWidth = Int(pointSize.width) * scale
            let frameHeight = Int(pointSize.height) * scale
            if scale > 1 && frameWidth * frameHeight * frameCount > maxPixels { break }

            guard let context = CGContext(data: nil, width: frameWidth, height: frameHeight * frameCount,
                                          bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }

            // Powiększanie małych kursorów pixel-art o całkowitą wielokrotność: bez rozmywania.
            let ratio = Double(frameWidth) / Double(asset.frames[0].width)
            context.interpolationQuality = (ratio >= 2 && abs(ratio - ratio.rounded()) < 0.01) ? .none : .high

            for (index, frame) in asset.frames.enumerated() {
                let y = (frameCount - 1 - index) * frameHeight
                context.draw(frame, in: CGRect(x: 0, y: y, width: frameWidth, height: frameHeight))
            }
            if let image = context.makeImage() { images.append(image) }
        }
        return images
    }
}
