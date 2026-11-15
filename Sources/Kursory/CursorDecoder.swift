import AppKit
import ImageIO

/// Zdekodowany kursor: klatki, punkt aktywny (w pikselach, początek w lewym górnym rogu) i czas klatki.
struct CursorAsset {
    var frames: [CGImage]
    var hotspot: CGPoint
    var frameDuration: Double

    var pixelSize: CGSize { CGSize(width: frames[0].width, height: frames[0].height) }
    var isAnimated: Bool { frames.count > 1 }
}

enum CursorDecodeError: LocalizedError {
    case corrupt
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .corrupt: return "Plik jest uszkodzony albo to nie jest kursor ani obraz."
        case .unsupported(let what): return "Nieobsługiwany wariant pliku: \(what)."
        }
    }
}

enum CursorDecoder {
    static let supportedExtensions = ["cur", "ani", "ico", "png", "gif", "jpg", "jpeg", "tif", "tiff",
                                      "heic", "webp", "bmp", "svg", "pdf"]
    /// Tyle klatek trzyma systemowy kursor oczekiwania; dłuższe animacje są próbkowane.
    static let maxFrames = 30

    static func load(url: URL) throws -> CursorAsset {
        try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> CursorAsset {
        let bytes = Bytes(data)
        if bytes.count >= 12, (try? bytes.fourCC(0)) == "RIFF", (try? bytes.fourCC(8)) == "ACON" {
            return try decodeANI(bytes)
        }
        if bytes.count >= 6, (try? bytes.u16(0)) == 0, let type = try? bytes.u16(2), type == 1 || type == 2,
           let asset = try? decodeICO(bytes) {
            return asset
        }
        return try decodeImage(data)
    }

    // MARK: - .cur / .ico

    private static func decodeICO(_ bytes: Bytes) throws -> CursorAsset {
        let isCursor = try bytes.u16(2) == 2
        let count = try bytes.u16(4)
        guard count > 0 else { throw CursorDecodeError.corrupt }

        var best: (image: CGImage, bits: Int, hotspot: CGPoint)?
        for index in 0..<count {
            let entry = 6 + 16 * index
            let length = try bytes.u32(entry + 8)
            let offset = try bytes.u32(entry + 12)
            guard let (image, bits) = try? decodeEntry(bytes.slice(offset, length)) else { continue }

            let hotspot = isCursor
                ? CGPoint(x: try bytes.u16(entry + 4), y: try bytes.u16(entry + 6))
                : .zero
            if let current = best {
                let area = image.width * image.height
                let currentArea = current.image.width * current.image.height
                if area < currentArea || (area == currentArea && bits <= current.bits) { continue }
            }
            best = (image, bits, hotspot)
        }
        guard let best else { throw CursorDecodeError.corrupt }
        return CursorAsset(frames: [best.image], hotspot: best.hotspot, frameDuration: 0)
    }

    private static func decodeEntry(_ entry: Bytes) throws -> (CGImage, Int) {
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
        if entry.count > 8, Array(entry.b.prefix(4)) == pngSignature {
            guard let source = CGImageSourceCreateWithData(Data(entry.b) as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw CursorDecodeError.corrupt }
            return (image, 32)
        }
        return try decodeDIB(entry)
    }

    /// Bitmapa DIB z ikony/kursora: obraz XOR (1/4/8/16/24/32 bpp) + maska AND (1 bpp), wysokość podwojona.
    private static func decodeDIB(_ d: Bytes) throws -> (CGImage, Int) {
        let headerSize = try d.u32(0)
        let width = try d.i32(4)
        let rawHeight = try d.i32(8)
        let bpp = try d.u16(14)
        let compression = try d.u32(16)
        let colorsUsed = try d.u32(32)

        let height = abs(rawHeight) / 2
        let topDown = rawHeight < 0
        guard headerSize >= 40, width > 0, width <= 1024, height > 0, height <= 1024 else { throw CursorDecodeError.corrupt }
        guard compression == 0 || compression == 3 else { throw CursorDecodeError.unsupported("kompresja BMP \(compression)") }
        guard [1, 4, 8, 16, 24, 32].contains(bpp) else { throw CursorDecodeError.unsupported("\(bpp) bitów na piksel") }

        var offset = headerSize
        if compression == 3 && headerSize == 40 { offset += 12 } // maski kolorów po nagłówku

        var palette: [(UInt8, UInt8, UInt8)] = []
        if bpp <= 8 {
            let paletteSize = colorsUsed != 0 ? min(colorsUsed, 256) : 1 << bpp
            for i in 0..<paletteSize {
                let p = offset + 4 * i
                palette.append((try d.u8(p + 2), try d.u8(p + 1), try d.u8(p)))
            }
            offset += 4 * paletteSize
        }

        let xorStride = ((width * bpp + 31) / 32) * 4
        let andStride = ((width + 31) / 32) * 4
        let andOffset = offset + xorStride * height
        guard andOffset <= d.count else { throw CursorDecodeError.corrupt }
        let hasMask = andOffset + andStride * height <= d.count

        let b = d.b
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        var hasAlpha = false

        for y in 0..<height {
            let row = topDown ? y : height - 1 - y
            let rowStart = offset + row * xorStride
            for x in 0..<width {
                var r: UInt8 = 0, g: UInt8 = 0, bl: UInt8 = 0, a: UInt8 = 255
                switch bpp {
                case 32:
                    let p = rowStart + x * 4
                    (bl, g, r, a) = (b[p], b[p + 1], b[p + 2], b[p + 3])
                    if a != 0 { hasAlpha = true }
                case 24:
                    let p = rowStart + x * 3
                    (bl, g, r) = (b[p], b[p + 1], b[p + 2])
                case 16:
                    let p = rowStart + x * 2
                    let v = Int(b[p]) | Int(b[p + 1]) << 8
                    r = UInt8(((v >> 10) & 31) * 255 / 31)
                    g = UInt8(((v >> 5) & 31) * 255 / 31)
                    bl = UInt8((v & 31) * 255 / 31)
                default:
                    let bitIndex = x * bpp
                    let byte = b[rowStart + bitIndex / 8]
                    let shift = 8 - bpp - (bitIndex % 8)
                    let index = Int(byte >> shift) & ((1 << bpp) - 1)
                    if index < palette.count { (r, g, bl) = palette[index] }
                }
                let o = (y * width + x) * 4
                rgba[o] = r; rgba[o + 1] = g; rgba[o + 2] = bl; rgba[o + 3] = a
            }
        }

        // Bez kanału alfa przezroczystość wynika z maski AND.
        if !hasAlpha {
            for y in 0..<height {
                let row = topDown ? y : height - 1 - y
                for x in 0..<width {
                    let o = (y * width + x) * 4
                    guard hasMask else { rgba[o + 3] = 255; continue }
                    let maskBit = (b[andOffset + row * andStride + x / 8] >> (7 - UInt8(x % 8))) & 1
                    if maskBit == 0 {
                        rgba[o + 3] = 255
                    } else if rgba[o] | rgba[o + 1] | rgba[o + 2] != 0 {
                        // Piksel „odwracający” tło — nie da się go odtworzyć, pokazujemy jako czarny.
                        rgba[o] = 0; rgba[o + 1] = 0; rgba[o + 2] = 0; rgba[o + 3] = 255
                    } else {
                        rgba[o + 3] = 0
                    }
                }
            }
        }

        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else { throw CursorDecodeError.corrupt }
        return (image, bpp)
    }

    // MARK: - .ani

    private static func decodeANI(_ bytes: Bytes) throws -> CursorAsset {
        var icons: [Bytes] = []
        var defaultJiffies = 10
        var rates: [Int]?
        var sequence: [Int]?

        func walk(_ start: Int, _ end: Int) throws {
            var pos = start
            while pos + 8 <= end {
                let id = try bytes.fourCC(pos)
                let size = try bytes.u32(pos + 4)
                let body = pos + 8
                let bodyEnd = min(body + size, end)
                switch id {
                case "anih":
                    let flags = try bytes.u32(body + 32)
                    guard flags & 1 != 0 else { throw CursorDecodeError.unsupported("ANI z surowymi bitmapami") }
                    let jiffies = try bytes.u32(body + 28)
                    if jiffies > 0 { defaultJiffies = jiffies }
                case "rate":
                    rates = try stride(from: body, to: bodyEnd - 3, by: 4).map { try bytes.u32($0) }
                case "seq ":
                    sequence = try stride(from: body, to: bodyEnd - 3, by: 4).map { try bytes.u32($0) }
                case "LIST":
                    if try bytes.fourCC(body) == "fram" { try walk(body + 4, bodyEnd) }
                case "icon":
                    icons.append(try bytes.slice(body, bodyEnd - body))
                default:
                    break
                }
                pos = body + size + (size & 1)
            }
        }
        try walk(12, bytes.count)

        let decoded = try icons.map { try decodeICO($0) }
        guard let first = decoded.first else { throw CursorDecodeError.corrupt }

        let steps = sequence ?? Array(0..<decoded.count)
        var frames: [CGImage] = []
        var durations: [Double] = []
        for (step, index) in steps.enumerated() where index < decoded.count {
            frames.append(decoded[index].frames[0])
            let jiffies = rates.flatMap { step < $0.count ? $0[step] : nil } ?? defaultJiffies
            durations.append(Double(jiffies) / 60)
        }
        let (uniformFrames, duration) = uniform(frames, durations)
        return CursorAsset(frames: uniformFrames, hotspot: first.hotspot, frameDuration: duration)
    }

    // MARK: - Zwykłe obrazy (PNG, animowany GIF, SVG, PDF…)

    private static func decodeImage(_ data: Data) throws -> CursorAsset {
        if let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 {
            var frames: [CGImage] = []
            var durations: [Double] = []
            for i in 0..<CGImageSourceGetCount(source) {
                guard let image = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
                frames.append(image)
                durations.append(frameDelay(source, i) ?? 0)
            }
            // Wiele obrazów bez czasów klatek (ICNS, wielostronicowy TIFF) to rozdzielczości, nie animacja.
            if frames.count > 1 && durations.allSatisfy({ $0 == 0 }) {
                let largest = frames.max { $0.width * $0.height < $1.width * $1.height }!
                return CursorAsset(frames: [largest], hotspot: .zero, frameDuration: 0)
            }
            if !frames.isEmpty {
                let (uniformFrames, duration) = uniform(frames, durations)
                return CursorAsset(frames: uniformFrames, hotspot: .zero, frameDuration: duration)
            }
        }

        // Grafika wektorowa (SVG/PDF) — renderujemy do 256 px.
        guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else {
            throw CursorDecodeError.corrupt
        }
        let scale = 256 / max(image.size.width, image.size.height)
        var rect = CGRect(x: 0, y: 0, width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            throw CursorDecodeError.corrupt
        }
        return CursorAsset(frames: [cgImage], hotspot: .zero, frameDuration: 0)
    }

    private static func frameDelay(_ source: CGImageSource, _ index: Int) -> Double? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return nil }
        let candidates: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
        ]
        for (dictionaryKey, unclamped, clamped) in candidates {
            guard let dictionary = properties[dictionaryKey] as? [CFString: Any] else { continue }
            if let delay = (dictionary[unclamped] as? Double) ?? (dictionary[clamped] as? Double) { return max(delay, 0.01) }
        }
        return nil
    }

    /// WindowServer przyjmuje jeden czas dla wszystkich klatek, więc klatki o dłuższym czasie powtarzamy.
    private static func uniform(_ frames: [CGImage], _ durations: [Double]) -> ([CGImage], Double) {
        guard frames.count > 1 else { return (frames, 0) }
        let delays = durations.map { $0 > 0.01 ? $0 : 0.1 }
        let unit = delays.min()!

        var expanded: [CGImage] = []
        for (frame, delay) in zip(frames, delays) {
            expanded += Array(repeating: frame, count: max(1, Int((delay / unit).rounded())))
        }
        if expanded.count <= maxFrames { return (expanded, unit) }

        // Za dużo klatek: próbkujemy animację równomiernie w czasie.
        let total = delays.reduce(0, +)
        let step = total / Double(maxFrames)
        var sampled: [CGImage] = []
        var index = 0
        var frameEnd = delays[0]
        for k in 0..<maxFrames {
            let time = Double(k) * step
            while time >= frameEnd && index < frames.count - 1 {
                index += 1
                frameEnd += delays[index]
            }
            sampled.append(frames[index])
        }
        return (sampled, step)
    }
}

/// Odczyt little-endian z kontrolą zakresu.
struct Bytes {
    let b: [UInt8]

    init(_ data: Data) { b = [UInt8](data) }
    init(_ array: [UInt8]) { b = array }

    var count: Int { b.count }

    func u8(_ o: Int) throws -> UInt8 {
        guard o >= 0, o < b.count else { throw CursorDecodeError.corrupt }
        return b[o]
    }
    func u16(_ o: Int) throws -> Int { try Int(u8(o)) | Int(u8(o + 1)) << 8 }
    func u32(_ o: Int) throws -> Int { try u16(o) | u16(o + 2) << 16 }
    func i32(_ o: Int) throws -> Int { try Int(Int32(bitPattern: UInt32(u32(o)))) }

    func fourCC(_ o: Int) throws -> String {
        String(decoding: try slice(o, 4).b, as: UTF8.self)
    }

    func slice(_ o: Int, _ length: Int) throws -> Bytes {
        guard o >= 0, length >= 0, o + length <= b.count else { throw CursorDecodeError.corrupt }
        return Bytes(Array(b[o..<o + length]))
    }
}
