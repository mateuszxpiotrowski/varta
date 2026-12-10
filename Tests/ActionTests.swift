import AppKit

@MainActor
func actionTests() {
    let sandbox = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("kursory-akcje-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: sandbox) }
    let context = WheelContext(folder: sandbox, item: nil)

    Check.suite("Pozycje koła") {
        var layout = WheelLayout()
        Check.that("domyślnie są pozycje na puste miejsce",
                   !layout.visible(hasItem: false).isEmpty)
        Check.that("domyślnie są pozycje na plik",
                   !layout.visible(hasItem: true).isEmpty)
        Check.that("na pustym miejscu nie ma pozycji dla pliku",
                   layout.visible(hasItem: false).allSatisfy { $0.scope != .item })
        Check.that("na pliku nie ma pozycji dla pustego miejsca",
                   layout.visible(hasItem: true).allSatisfy { $0.scope != .emptySpace })

        layout.actions[0].enabled = false
        Check.that("wyłączona pozycja znika z koła",
                   !layout.visible(hasItem: false).contains { $0.id == WheelLayout().actions[0].id })

        let always = WheelAction(title: "x", symbol: "x", kind: .copyPath, scope: .anywhere)
        Check.that("pozycja „zawsze” pokazuje się na pliku", always.fits(hasItem: true))
        Check.that("pozycja „zawsze” pokazuje się na pustym miejscu", always.fits(hasItem: false))
    }

    Check.suite("Zapis układu koła") {
        var layout = WheelLayout()
        layout.holdDelay = 0.7
        layout.radius = 150
        layout.trigger = .middleClick
        layout.actions.append(WheelAction(title: "Moje", symbol: "star",
                                          kind: .shell("echo %f"), scope: .item))
        guard let data = try? JSONEncoder().encode(layout),
              let back = try? JSONDecoder().decode(WheelLayout.self, from: data) else {
            Check.that("układ daje się zapisać", false)
            return
        }
        Check.equal("czas przytrzymania", back.holdDelay, 0.7)
        Check.equal("rozmiar koła", back.radius, 150)
        Check.equal("sposób wywołania", back.trigger, .middleClick)
        Check.equal("liczba pozycji", back.actions.count, layout.actions.count)
        Check.equal("własne polecenie przetrwało", back.actions.last?.kind, .shell("echo %f"))
    }

    Check.suite("Wykonanie akcji") {
        let newFolder = WheelAction(title: "Nowy folder", symbol: "f", kind: .newFolder)
        try? newFolder.run(in: context)
        try? newFolder.run(in: context)
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: sandbox.path))?.sorted() ?? []
        Check.equal("dwa foldery o różnych nazwach", folders, ["Nowy folder", "Nowy folder 2"])

        let newFile = WheelAction(title: "Nowy plik", symbol: "d", kind: .newTextFile)
        try? newFile.run(in: context)
        Check.that("powstał plik tekstowy",
                   FileManager.default.fileExists(atPath: sandbox.appendingPathComponent("Nowy plik.txt").path))

        // Test pisze do prawdziwego schowka, więc zawartość użytkownika (np. zrzut ekranu)
        // odkładamy i przywracamy — inaczej po `make test` ⌘V wklejało ścieżkę z testu.
        let schowek = NSPasteboard.general
        let zapisane: [NSPasteboardItem] = (schowek.pasteboardItems ?? []).map { stary in
            let kopia = NSPasteboardItem()
            for typ in stary.types { if let d = stary.data(forType: typ) { kopia.setData(d, forType: typ) } }
            return kopia
        }
        let copy = WheelAction(title: "Kopiuj", symbol: "c", kind: .copyPath)
        try? copy.run(in: context)
        Check.equal("ścieżka trafiła do schowka",
                    schowek.string(forType: .string), sandbox.path)
        schowek.clearContents()
        if !zapisane.isEmpty { schowek.writeObjects(zapisane) }

        let target = sandbox.appendingPathComponent("do-kosza.txt")
        try? Data().write(to: target)
        let trash = WheelAction(title: "Kosz", symbol: "t", kind: .moveToTrash)
        try? trash.run(in: WheelContext(folder: sandbox, item: target))
        Check.that("plik zniknął z folderu", !FileManager.default.fileExists(atPath: target.path))
    }

    Check.suite("Podstawianie ścieżek w poleceniu") {
        let action = WheelAction(title: "x", symbol: "x", kind: .shell("x"))
        let tricky = WheelContext(folder: URL(fileURLWithPath: "/tmp/a b"),
                                  item: URL(fileURLWithPath: "/tmp/a b/plik'z apostrofem.txt"))
        let command = action.expand("cmd %f w %d", in: tricky)
        Check.that("spacje są osłonięte cudzysłowem", command.contains("'/tmp/a b'"))
        Check.that("apostrof w nazwie nie rozwala polecenia", !command.contains("plik'z"))
        Check.that("bez pliku %f wskazuje folder",
                   action.expand("%f", in: context).contains(sandbox.path))
    }
}
