import AppKit

@MainActor
func cursorTests() {
    Check.suite("Zestawy kursorów") {
        for set in CursorSet.all {
            let cursors = set.cursors
            let missing = SystemCursor.all.filter { role in !cursors.contains { $0.role == role.id } }
            Check.that("„\(set.name)” ma wzór na każdy kursor systemowy",
                       missing.isEmpty, "brakuje: \(missing.map(\.name).joined(separator: ", "))")
            Check.that("„\(set.name)” ma etykiety na kafelki", cursors.allSatisfy { $0.label != nil })
        }
        let ids = BuiltInCursor.all.map(\.id)
        Check.equal("identyfikatory wzorów są niepowtarzalne", Set(ids).count, ids.count)
    }

    Check.suite("Rysowanie wzorów") {
        // Po jednym wzorze z każdego zestawu plus cała paleta — rysowanie wszystkiego trwałoby zbyt długo.
        var probes = BuiltInCursor.palette
        probes += CursorSet.all.compactMap { $0.cursor(for: "com.apple.coregraphics.Arrow") }
        probes += CursorSet.all.compactMap { $0.cursor(for: "com.apple.coregraphics.IBeam") }
        for cursor in probes {
            guard let asset = cursor.makeAsset() else {
                Check.that("„\(cursor.name)” daje się narysować", false)
                continue
            }
            Check.that("„\(cursor.name)”: \(asset.frames.count) klatek, \(asset.frames[0].width) px",
                       asset.frames.count == cursor.frameCount && asset.frames[0].width == cursor.side)
        }
        let arrow = BuiltInCursor.palette.first { $0.id == "arrow" }!
        Check.that("punkt aktywny strzałki wypada w czubku",
                   arrow.hotspot.x < 0.2 && arrow.hotspot.y < 0.2)
    }

    Check.suite("Zapis ustawień") {
        // Stary plik ustawień — sprzed wprowadzenia wzorów wbudowanych — musi się nadal wczytać.
        let old = """
        {"fileName":"abc.png","originalName":"abc.png","size":32}
        """.data(using: .utf8)!
        if let assignment = try? JSONDecoder().decode(CursorAssignment.self, from: old) {
            Check.equal("stary wpis: plik", assignment.fileName, "abc.png")
            Check.that("stary wpis: brak wzoru wbudowanego", assignment.builtIn == nil)
        } else {
            Check.that("stary wpis daje się wczytać", false)
        }

        let fresh = CursorAssignment(builtIn: "balls.arrow", originalName: "Kulki: strzałka", size: 24)
        if let data = try? JSONEncoder().encode(fresh),
           let back = try? JSONDecoder().decode(CursorAssignment.self, from: data) {
            Check.equal("zapis i odczyt wzoru wbudowanego", back, fresh)
        } else {
            Check.that("wzór wbudowany daje się zapisać", false)
        }
    }

    Check.suite("Wczytywanie obrazów") {
        // Mały PNG zrobiony w locie — sprawdzamy całą drogę przez dekoder.
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fillEllipse(in: CGRect(x: 1, y: 1, width: 14, height: 14))
        let image = context.makeImage()!
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)

        if let asset = try? CursorDecoder.decode(data as Data) {
            Check.equal("PNG: rozmiar", Int(asset.pixelSize.width), 16)
            Check.equal("PNG: jedna klatka", asset.frames.count, 1)
            Check.that("PNG: nieruchomy", !asset.isAnimated)
        } else {
            Check.that("PNG daje się wczytać", false)
        }
        Check.that("śmieci odrzucone", (try? CursorDecoder.decode(Data([1, 2, 3, 4]))) == nil)
    }
}
