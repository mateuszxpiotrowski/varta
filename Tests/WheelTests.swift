import AppKit

/// Układ okien podawany wprost — bez tego nie da się sprawdzić pulpitu na zastawionym ekranie.
private func window(_ owner: String, layer: Int, _ rect: CGRect) -> [String: Any] {
    [kCGWindowOwnerName as String: owner,
     kCGWindowLayer as String: layer,
     kCGWindowBounds as String: ["X": Double(rect.minX), "Y": Double(rect.minY),
                                 "Width": Double(rect.width), "Height": Double(rect.height)] as [String: Any]]
}

@MainActor
func wheelTests() {
    let wheel = FinderWheel()
    let desktop = window("Finder", layer: -2147483603, CGRect(x: 0, y: 0, width: 1680, height: 1050))
    let dock = window("Dock", layer: 20, CGRect(x: 0, y: 980, width: 1680, height: 70))
    let safari = window("Safari", layer: 0, CGRect(x: 100, y: 100, width: 800, height: 600))
    let finder = window("Finder", layer: 0, CGRect(x: 900, y: 200, width: 500, height: 400))
    // Proces zrzutów ekranu trzyma niewidoczne okno na cały ekran — kiedyś blokowało koło wszędzie.
    let overlay = window("Zrzut ekranu", layer: 24, CGRect(x: 0, y: 0, width: 1680, height: 1050))

    Check.suite("Gdzie koło ma się otwierać") {
        Check.equal("goły pulpit", wheel.target(at: CGPoint(x: 1500, y: 800), in: [desktop, dock]), .desktop)
        Check.equal("pulpit pod niewidoczną nakładką",
                    wheel.target(at: CGPoint(x: 1500, y: 800), in: [overlay, desktop, dock]), .desktop)
        Check.equal("okno Findera",
                    wheel.target(at: CGPoint(x: 1000, y: 300), in: [finder, safari, desktop]), .finderWindow)
        Check.equal("okno Findera pod nakładką",
                    wheel.target(at: CGPoint(x: 1000, y: 300), in: [overlay, finder, desktop]), .finderWindow)
        Check.that("pulpit zasłonięty cudzym oknem",
                   wheel.target(at: CGPoint(x: 400, y: 300), in: [safari, desktop, dock]) == nil)
        Check.that("okno Findera pod cudzym oknem",
                   wheel.target(at: CGPoint(x: 850, y: 400), in: [safari, finder, desktop]) == nil)
        Check.that("gdy pulpitu w ogóle nie ma",
                   wheel.target(at: CGPoint(x: 1500, y: 800), in: [safari]) == nil)
    }

    Check.suite("Wybór sektora") {
        let origin = CGPoint(x: 500, y: 500)
        func sector(_ x: Double, _ y: Double, count: Int = 2, current: Int? = nil) -> Int? {
            RadialMenuController.sector(pointer: CGPoint(x: x, y: y), origin: origin,
                                        count: count, current: current)
        }
        Check.equal("dwie pozycje: góra", sector(500, 600), 0)
        Check.equal("dwie pozycje: dół", sector(500, 400), 1)
        Check.equal("dwie pozycje: ukos w prawo-górę", sector(560, 580), 0)
        Check.that("martwy środek nie wybiera", sector(505, 505) == nil)
        Check.equal("cztery pozycje: góra", sector(500, 600, count: 4), 0)
        Check.equal("cztery pozycje: prawo", sector(600, 500, count: 4), 1)
        Check.equal("cztery pozycje: dół", sector(500, 400, count: 4), 2)
        Check.equal("cztery pozycje: lewo", sector(400, 500, count: 4), 3)
        // Histereza: drgnięcie w stronę środka nie kasuje wyboru, dopiero powrót do samego środka.
        Check.equal("drgnięcie przy puszczaniu zachowuje wybór", sector(500, 530, current: 0), 0)
        Check.that("powrót do środka anuluje", sector(500, 512, current: 0) == nil)
    }

    Check.suite("Nazwy nowych folderów") {
        let sandbox = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("kursory-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        var names: [String] = []
        for _ in 0..<3 {
            let name = FinderWheel.freeName("Nowy folder", in: sandbox)
            names.append(name)
            try? FileManager.default.createDirectory(at: sandbox.appendingPathComponent(name),
                                                     withIntermediateDirectories: false)
        }
        Check.equal("kolejne nazwy nie powtarzają się", names, ["Nowy folder", "Nowy folder 2", "Nowy folder 3"])
    }
}
