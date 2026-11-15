import AppKit

/// Odczyt plików `.cape` z Mousecape — gotowych zestawów kursorów krążących po sieci.
/// Cape to property list: każdy kursor ma klatki ułożone pionowo w jednym obrazie na skalę.
enum CapeFile {
    struct Cursor {
        let identifier: String
        let asset: CursorAsset
    }

    static func read(url: URL) throws -> (name: String, cursors: [Cursor]) {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let raw = plist["Cursors"] as? [String: Any] else {
            throw CursorDecodeError.unsupported("plik .cape bez sekcji Cursors")
        }
        let name = (plist["Name"] as? String) ?? url.deletingPathExtension().lastPathComponent

        var cursors: [Cursor] = []
        for (identifier, value) in raw {
            guard let entry = value as? [String: Any], let asset = asset(from: entry) else { continue }
            cursors.append(Cursor(identifier: identifier, asset: asset))
        }
        guard !cursors.isEmpty else { throw CursorDecodeError.corrupt }
        return (name, cursors.sorted { $0.identifier < $1.identifier })
    }

    /// Jeden kursor z cape'a. Bierzemy najbogatszą reprezentację i tniemy ją na klatki.
    private static func asset(from entry: [String: Any]) -> CursorAsset? {
        let frameCount = max(1, (entry["FrameCount"] as? Int) ?? 1)
        let duration = (entry["FrameDuration"] as? Double) ?? 0
        guard let representations = entry["Representations"] as? [Data] else { return nil }

        let images = representations.compactMap { data -> CGImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        guard let sheet = images.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }

        let frameHeight = sheet.height / frameCount
        guard frameHeight > 0 else { return nil }
        var frames: [CGImage] = []
        for index in 0..<frameCount {
            let slice = CGRect(x: 0, y: index * frameHeight, width: sheet.width, height: frameHeight)
            if let frame = sheet.cropping(to: slice) { frames.append(frame) }
        }
        guard !frames.isEmpty else { return nil }

        // Punkt aktywny podany jest w punktach, a klatki mamy w pikselach.
        let scale = Double(sheet.width) / max(1, (entry["PointsWide"] as? Double) ?? Double(sheet.width))
        let hotspot = CGPoint(x: ((entry["HotSpotX"] as? Double) ?? 0) * scale,
                              y: ((entry["HotSpotY"] as? Double) ?? 0) * scale)
        return CursorAsset(frames: frames, hotspot: hotspot,
                           frameDuration: frames.count > 1 ? max(duration, 0.01) : 0)
    }
}

/// Zestaw zapisany do pliku, żeby dało się go komuś wysłać.
/// Wzory wbudowane zapisujemy identyfikatorem, własne pliki wkładamy do środka.
struct CursorPack: Codable {
    struct Entry: Codable {
        var builtIn: String?
        var fileName: String?
        /// Zawartość pliku kursora, gdy nie jest to wzór wbudowany.
        var fileData: Data?
        var originalName: String
        var size: Double
        var hotspot: CGPoint?
    }

    var version = 1
    var name: String
    var entries: [String: Entry] = [:]
}
