import AppKit

@MainActor
func packTests() {
    Check.suite("Zestaw zapisany do pliku") {
        var pack = CursorPack(name: "Próbny")
        pack.entries["com.apple.coregraphics.Arrow"] = CursorPack.Entry(
            builtIn: "balls.arrow", originalName: "Kulki: strzałka", size: 28)
        pack.entries["com.apple.coregraphics.IBeam"] = CursorPack.Entry(
            fileName: "x.png", fileData: Data([1, 2, 3]), originalName: "x.png", size: 32,
            hotspot: CGPoint(x: 0.5, y: 0.5))

        guard let data = try? JSONEncoder().encode(pack),
              let back = try? JSONDecoder().decode(CursorPack.self, from: data) else {
            Check.that("zestaw daje się zapisać i wczytać", false)
            return
        }
        Check.equal("nazwa przetrwała", back.name, "Próbny")
        Check.equal("liczba kursorów", back.entries.count, 2)
        Check.equal("wzór wbudowany zapisany identyfikatorem",
                    back.entries["com.apple.coregraphics.Arrow"]?.builtIn, "balls.arrow")
        Check.equal("plik kursora podróżuje w środku zestawu",
                    back.entries["com.apple.coregraphics.IBeam"]?.fileData, Data([1, 2, 3]))
        Check.that("punkt aktywny przetrwał",
                   back.entries["com.apple.coregraphics.IBeam"]?.hotspot != nil)
    }

    Check.suite("Pliki .cape z Mousecape") {
        // Cape składamy w pamięci: dwie klatki jedna pod drugą, tak jak zapisuje je Mousecape.
        let side = 32
        let context = CGContext(data: nil, width: side, height: side * 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side * 2))
        let sheet = context.makeImage()!
        let png = NSMutableData()
        let destination = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, sheet, nil)
        CGImageDestinationFinalize(destination)

        let plist: [String: Any] = [
            "Name": "Testowy cape",
            "Cursors": [
                "com.apple.coregraphics.Arrow": [
                    "FrameCount": 2, "FrameDuration": 0.05,
                    "HotSpotX": 4.0, "HotSpotY": 6.0,
                    "PointsWide": 32.0, "PointsHigh": 32.0,
                    "Representations": [png as Data],
                ] as [String: Any],
                "com.apple.nieistniejacy": [
                    "FrameCount": 1, "Representations": [png as Data],
                ] as [String: Any],
            ] as [String: Any],
        ]
        let file = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("test-\(UUID().uuidString).cape")
        defer { try? FileManager.default.removeItem(at: file) }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0),
              (try? data.write(to: file)) != nil,
              let cape = try? CapeFile.read(url: file) else {
            Check.that("cape daje się złożyć i wczytać", false)
            return
        }

        Check.equal("nazwa zestawu", cape.name, "Testowy cape")
        Check.equal("liczba kursorów w pliku", cape.cursors.count, 2)
        guard let arrow = cape.cursors.first(where: { $0.identifier == "com.apple.coregraphics.Arrow" }) else {
            Check.that("jest kursor strzałki", false)
            return
        }
        Check.equal("klatki pocięte z arkusza", arrow.asset.frames.count, 2)
        Check.equal("wysokość jednej klatki", arrow.asset.frames[0].height, 32)
        Check.that("animacja ma czas klatki", arrow.asset.frameDuration > 0)
        Check.equal("punkt aktywny przeliczony na piksele", Int(arrow.asset.hotspot.x), 4)
        Check.that("plik nie będący cape'em odrzucony",
                   (try? CapeFile.read(url: URL(fileURLWithPath: "/etc/hosts"))) == nil)
    }
}
