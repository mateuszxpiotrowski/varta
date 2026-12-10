import AppKit
import ServiceManagement

/// Kursor systemowy, który można podmienić. Numery `com.apple.cursor.N` odpowiadają `_coreCursorType` z NSCursor.
struct SystemCursor: Identifiable {
    let id: String
    let name: String
    let symbol: String
    /// Dodatkowe nazwy tego samego kursora. macOS 26 rysuje strzałkę i kursor tekstowy z wariantów „S”,
    /// a zapis pod starą nazwę przyjmuje bez błędu, ale widzi go tylko proces, który go zrobił.
    var aliases: [String] = []
    /// Odpowiednik w AppKit — używany, by zmusić system do zarejestrowania oryginału przed zrobieniem kopii.
    var appKit: (() -> NSCursor)?

    static let all: [SystemCursor] = [
        .init(id: "com.apple.coregraphics.Arrow", name: "Strzałka", symbol: "cursorarrow",
              aliases: ["com.apple.coregraphics.ArrowS"], appKit: { .arrow }),
        .init(id: "com.apple.coregraphics.IBeam", name: "Kursor tekstowy", symbol: "character.cursor.ibeam",
              aliases: ["com.apple.coregraphics.IBeamS"], appKit: { .iBeam }),
        .init(id: "com.apple.cursor.13", name: "Wskazująca dłoń (link)", symbol: "hand.point.up.left", appKit: { .pointingHand }),
        .init(id: "com.apple.coregraphics.Wait", name: "Oczekiwanie", symbol: "hourglass"),
        .init(id: "com.apple.cursor.12", name: "Otwarta dłoń", symbol: "hand.raised", appKit: { .openHand }),
        .init(id: "com.apple.cursor.11", name: "Zamknięta dłoń", symbol: "hand.raised.fill", appKit: { .closedHand }),
        .init(id: "com.apple.cursor.20", name: "Celownik", symbol: "plus", appKit: { .crosshair }),
        .init(id: "com.apple.cursor.3", name: "Niedozwolone", symbol: "nosign", appKit: { .operationNotAllowed }),
        .init(id: "com.apple.cursor.24", name: "Menu kontekstowe", symbol: "list.bullet.rectangle", appKit: { .contextualMenu }),
        .init(id: "com.apple.cursor.5", name: "Kopiowanie", symbol: "plus.square.on.square", appKit: { .dragCopy }),
        .init(id: "com.apple.cursor.2", name: "Tworzenie aliasu", symbol: "arrowshape.turn.up.right", appKit: { .dragLink }),
        .init(id: "com.apple.cursor.19", name: "Zmiana rozmiaru ↔", symbol: "arrow.left.and.right", appKit: { .resizeLeftRight }),
        .init(id: "com.apple.cursor.23", name: "Zmiana rozmiaru ↕", symbol: "arrow.up.and.down", appKit: { .resizeUpDown }),
        .init(id: "com.apple.cursor.17", name: "Zmiana rozmiaru ←", symbol: "arrow.left", appKit: { .resizeLeft }),
        .init(id: "com.apple.cursor.18", name: "Zmiana rozmiaru →", symbol: "arrow.right", appKit: { .resizeRight }),
        .init(id: "com.apple.cursor.21", name: "Zmiana rozmiaru ↑", symbol: "arrow.up", appKit: { .resizeUp }),
        .init(id: "com.apple.cursor.22", name: "Zmiana rozmiaru ↓", symbol: "arrow.down", appKit: { .resizeDown }),
        .init(id: "com.apple.cursor.26", name: "Tekst pionowy", symbol: "character.cursor.ibeam", appKit: { .iBeamCursorForVerticalLayout }),
        .init(id: "com.apple.cursor.25", name: "Usuwanie (obłoczek)", symbol: "smoke", appKit: { .disappearingItem }),
    ]
}

struct CursorAssignment: Codable, Equatable {
    /// Nazwa kopii pliku w katalogu aplikacji; nil, gdy wybrano wzór wbudowany.
    var fileName: String?
    /// Identyfikator kursora wewnątrz pliku `.cape`, gdy `fileName` wskazuje na cape.
    var cape: String?
    /// `BuiltInCursor.id` wbudowanego wzoru; nil, gdy wybrano plik.
    var builtIn: String?
    var originalName: String
    /// Dłuższy bok kursora w punktach.
    var size: Double
    /// Ręcznie ustawiony punkt aktywny (0…1 względem klatki); nil = z pliku.
    var hotspot: CGPoint?
}

struct CursorConfig: Codable {
    var assignments: [String: CursorAssignment] = [:]
}

@MainActor
final class CursorStore: ObservableObject {
    static let defaultSize = 32.0
    static let sizeRange = 12.0...128.0

    @Published private(set) var config = CursorConfig()
    @Published private(set) var assets: [String: CursorAsset] = [:]
    @Published var status = ""
    /// Błąd do pokazania w oknie: tytuł mówi, co się nie udało, treść — dlaczego i co zrobić.
    /// Osobno, nie w jednym napisie: nazwa pliku z Findera potrafi zawierać dwukropek
    /// („Zestaw/ 2.cape” to na dysku „Zestaw: 2.cape”), więc cięcie po „: ” trafiało w nią.
    struct Blad: Equatable {
        let tytul: String
        let tresc: String
        init(_ tytul: String, _ tresc: String = "") { self.tytul = tytul; self.tresc = tresc }
    }

    @Published var errorMessage: Blad?
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let directory: URL
    private var configURL: URL { directory.appendingPathComponent("config.json") }
    private var observers: [NSObjectProtocol] = []

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent(Kursory.nazwaKatalogu, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
        applyAll()

        // Po wybudzeniu i zmianie monitorów WindowServer potrafi przywrócić domyślne kursory.
        let reapply: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.applyAll(quiet: true) }
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: reapply))
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main, using: reapply))
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: reapply))
    }

    // MARK: - Zmiany

    func assign(fileAt url: URL, to ids: [String]) {
        do {
            let asset = try CursorDecoder.load(url: url)
            let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension.lowercased()
            let fileName = UUID().uuidString + "." + ext
            try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent(fileName))

            for id in ids {
                let size = config.assignments[id]?.size ?? Self.defaultSize
                config.assignments[id] = CursorAssignment(fileName: fileName, originalName: url.lastPathComponent,
                                                          size: size)
                assets[id] = asset
            }
            save()
            apply(ids)
        } catch {
            errorMessage = Blad("Nie udało się wczytać „\(url.lastPathComponent)”", error.localizedDescription)
        }
    }

    /// Ustawia jeden z przykładowych kursorów rysowanych przez aplikację.
    func assign(builtIn builtInCursor: BuiltInCursor, to ids: [String]) {
        guard let asset = BuiltInLibrary.asset(builtInCursor.id) else {
            errorMessage = Blad("Nie udało się przygotować kursora „\(builtInCursor.name)”")
            return
        }
        for id in ids {
            let size = config.assignments[id]?.size ?? Self.defaultSize
            config.assignments[id] = CursorAssignment(builtIn: builtInCursor.id, originalName: builtInCursor.name,
                                                      size: size)
            assets[id] = asset
        }
        save()
        apply(ids)
    }

    /// Nakłada cały zestaw: każdy kursor systemowy dostaje swój odpowiednik z tego zestawu.
    func apply(set: CursorSet, size: Double? = nil) {
        var changed: [String] = []
        for builtIn in set.cursors {
            guard let role = builtIn.role, let asset = BuiltInLibrary.asset(builtIn.id) else { continue }
            config.assignments[role] = CursorAssignment(
                builtIn: builtIn.id, originalName: builtIn.name,
                size: size ?? config.assignments[role]?.size ?? Self.defaultSize)
            assets[role] = asset
            changed.append(role)
        }
        save()
        apply(changed)
        if !changed.isEmpty { status = "Nałożono zestaw „\(set.name)”: \(changed.count) kursorów." }
    }

    /// Czy wszystkie kursory z zestawu są teraz ustawione na jego wzory.
    func isApplied(_ set: CursorSet) -> Bool {
        let cursors = set.cursors
        guard !cursors.isEmpty else { return false }
        return cursors.allSatisfy { builtIn in
            guard let role = builtIn.role else { return true }
            return config.assignments[role]?.builtIn == builtIn.id
        }
    }

    /// Wspólny rozmiar wszystkich kursorów zestawu.
    func size(of set: CursorSet) -> Double {
        let sizes = set.cursors.compactMap { $0.role.flatMap { config.assignments[$0]?.size } }
        return sizes.first ?? Self.defaultSize
    }

    /// Wspólny rozmiar wszystkich nałożonych kursorów.
    var commonSize: Double {
        config.assignments.values.first?.size ?? Self.defaultSize
    }

    func setSizeEverywhere(_ size: Double) {
        var changed: [String] = []
        for id in config.assignments.keys {
            config.assignments[id]?.size = size
            changed.append(id)
        }
        guard !changed.isEmpty else { return }
        save()
        apply(changed, quiet: true)
        status = "Rozmiar wszystkich kursorów: \(Int(size)) pt."
    }

    func setSize(_ size: Double, for set: CursorSet) {
        var changed: [String] = []
        for role in set.cursors.compactMap(\.role) where config.assignments[role] != nil {
            config.assignments[role]?.size = size
            changed.append(role)
        }
        save()
        apply(changed, quiet: true)
    }

    /// Kopiuje ustawienie jednego kursora na wszystkie pozostałe.
    func useEverywhere(from id: String) {
        guard let assignment = config.assignments[id], let asset = assets[id] else { return }
        for cursor in SystemCursor.all {
            config.assignments[cursor.id] = assignment
            assets[cursor.id] = asset
        }
        save()
        applyAll()
    }

    func setSize(_ size: Double, for id: String) {
        guard config.assignments[id] != nil else { return }
        config.assignments[id]?.size = size
        save()
        apply([id])
    }

    func setHotspot(_ hotspot: CGPoint?, for id: String) {
        guard config.assignments[id] != nil else { return }
        config.assignments[id]?.hotspot = hotspot.map {
            CGPoint(x: min(max($0.x, 0), 1), y: min(max($0.y, 0), 1))
        }
        save()
        apply([id])
    }

    func remove(_ id: String) {
        config.assignments[id] = nil
        assets[id] = nil
        save()
        restoreOriginals([id])
    }

    func resetAll() {
        let ids = SystemCursor.all.map(\.id)
        config = CursorConfig()
        assets = [:]
        save()
        restoreOriginals(ids)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = Blad("Nie udało się zmienić uruchamiania przy logowaniu", error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Wymiana z plikami

    /// Wczytuje zestaw z pliku `.cape` (Mousecape) i nakłada te kursory, które umiemy dopasować.
    func importCape(url: URL) {
        do {
            let cape = try CapeFile.read(url: url)
            let known = Set(SystemCursor.all.map(\.id))
            let fileName = UUID().uuidString + ".cape"
            try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent(fileName))

            var changed: [String] = []
            for cursor in cape.cursors where known.contains(cursor.identifier) {
                let size = config.assignments[cursor.identifier]?.size ?? Self.defaultSize
                config.assignments[cursor.identifier] = CursorAssignment(
                    fileName: fileName, cape: cursor.identifier,
                    originalName: "\(cape.name) (cape)", size: size)
                assets[cursor.identifier] = cursor.asset
                changed.append(cursor.identifier)
            }
            guard !changed.isEmpty else {
                errorMessage = Blad("Nie udało się wczytać „\(url.lastPathComponent)”",
                                    "W tym pliku nie ma kursorów, które macOS pozwala podmienić.")
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
                return
            }
            save()
            apply(changed)
            status = "Wczytano zestaw „\(cape.name)”: \(changed.count) kursorów."
        } catch {
            errorMessage = Blad("Nie udało się wczytać „\(url.lastPathComponent)”", error.localizedDescription)
        }
    }

    /// Zapisuje bieżące ustawienie do jednego pliku — razem z plikami kursorów, więc działa u kogoś innego.
    func exportPack(to url: URL, name: String) {
        var pack = CursorPack(name: name)
        for (id, assignment) in config.assignments {
            var entry = CursorPack.Entry(builtIn: assignment.builtIn, fileName: assignment.fileName,
                                         originalName: assignment.originalName, size: assignment.size,
                                         hotspot: assignment.hotspot)
            if let fileName = assignment.fileName {
                entry.fileData = try? Data(contentsOf: directory.appendingPathComponent(fileName))
            }
            pack.entries[id] = entry
        }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(pack).write(to: url, options: .atomic)
            status = "Zapisano zestaw do „\(url.lastPathComponent)”."
        } catch {
            errorMessage = Blad("Nie udało się zapisać zestawu",
                                "\(error.localizedDescription) Wybierz inny folder i spróbuj ponownie.")
        }
    }

    func importPack(from url: URL) {
        do {
            let pack = try JSONDecoder().decode(CursorPack.self, from: Data(contentsOf: url))
            var changed: [String] = []
            for (id, entry) in pack.entries {
                var assignment = CursorAssignment(builtIn: entry.builtIn, originalName: entry.originalName,
                                                  size: entry.size, hotspot: entry.hotspot)
                if let data = entry.fileData {
                    // Plik kursora podróżuje w środku zestawu — odkładamy go na dysk pod nową nazwą.
                    let suffix = (entry.fileName as NSString?)?.pathExtension ?? "bin"
                    let fileName = UUID().uuidString + "." + (suffix.isEmpty ? "bin" : suffix)
                    try data.write(to: directory.appendingPathComponent(fileName))
                    assignment.fileName = fileName
                    assignment.builtIn = nil
                }
                guard let asset = asset(for: assignment) else { continue }
                config.assignments[id] = assignment
                assets[id] = asset
                changed.append(id)
            }
            guard !changed.isEmpty else {
                errorMessage = Blad("Varta nie rozpoznaje kursorów w pliku „\(url.lastPathComponent)”",
                                    "Obsługuje zestawy Varty, pliki .cape oraz pojedyncze .cur, .ani i obrazy.")
                return
            }
            save()
            apply(changed)
            status = "Wczytano zestaw „\(pack.name)”: \(changed.count) kursorów."
        } catch {
            errorMessage = Blad("Nie udało się wczytać „\(url.lastPathComponent)”", error.localizedDescription)
        }
    }

    /// Obraz dla zapisanego przypisania — wzór wbudowany, kursor z cape'a albo zwykły plik.
    private func asset(for assignment: CursorAssignment) -> CursorAsset? {
        if let builtIn = assignment.builtIn { return BuiltInLibrary.asset(builtIn) }
        guard let fileName = assignment.fileName else { return nil }
        let url = directory.appendingPathComponent(fileName)
        if let identifier = assignment.cape {
            return (try? CapeFile.read(url: url))?.cursors.first { $0.identifier == identifier }?.asset
        }
        return try? CursorDecoder.load(url: url)
    }

    // MARK: - Oryginały

    // Kursorów wbudowanych w WindowServer nie da się wyrejestrować (CoreCursorUnregisterAll nic nie robi,
    // CGSRemoveRegisteredCursor zwraca błąd), więc przed pierwszą zmianą kopiujemy oryginał pod własną nazwą.
    // Kopia żyje w WindowServerze do wylogowania, czyli dokładnie tak długo jak podmieniony kursor.
    private static let backupPrefix = "pl.local.Kursory.original."

    /// Nazwy, pod którymi trzeba zarejestrować ten kursor — własna i te warianty „S”, które system zna.
    private func registrationNames(for id: String) -> [String] {
        let cursor = SystemCursor.all.first { $0.id == id }
        return [id] + (cursor?.aliases.filter { CursorAPI.copy(name: $0) != nil } ?? [])
    }

    private func backUpOriginal(_ id: String) {
        let appKit = SystemCursor.all.first { $0.id == id }?.appKit
        for name in registrationNames(for: id) {
            let backupName = Self.backupPrefix + name
            guard CursorAPI.copy(name: backupName) == nil else { continue }

            var original = CursorAPI.copy(name: name)
            if original == nil, let cursor = appKit?() {
                // Kursory AppKit rejestrują się dopiero przy pierwszym użyciu.
                cursor.push()
                cursor.pop()
                original = CursorAPI.copy(name: name)
            }
            if let original { try? CursorAPI.register(name: backupName, cursor: original) }
        }
    }

    private func restoreOriginals(_ ids: [String]) {
        var restored = 0
        for id in ids {
            var restoredAny = false
            for name in registrationNames(for: id) {
                guard let original = CursorAPI.copy(name: Self.backupPrefix + name) else { continue }
                do {
                    try CursorAPI.register(name: name, cursor: original)
                    restoredAny = true
                } catch {
                    errorMessage = Blad("Nie udało się przywrócić kursorów macOS", error.localizedDescription)
                    return
                }
            }
            if restoredAny { restored += 1 }
        }
        if ids.count == 1 {
            status = restored == 1
                ? "Przywrócono systemowy kursor."
                : "Brak kopii oryginału — wyloguj się, aby przywrócić ten kursor."
        } else {
            status = "Przywrócono kursory systemowe: \(restored)."
        }
    }

    // MARK: - Nakładanie kursorów

    /// Punkt aktywny 0…1 względem klatki.
    func hotspot(for id: String) -> CGPoint? {
        guard let asset = assets[id] else { return nil }
        if let custom = config.assignments[id]?.hotspot { return custom }
        let size = asset.pixelSize
        return CGPoint(x: asset.hotspot.x / size.width, y: asset.hotspot.y / size.height)
    }

    func applyAll(quiet: Bool = false) {
        apply(Array(config.assignments.keys), quiet: quiet)
    }

    private func apply(_ ids: [String], quiet: Bool = false) {
        var applied = 0
        for id in ids {
            guard let assignment = config.assignments[id], let asset = assets[id], let hotspot = hotspot(for: id) else { continue }
            let pixels = asset.pixelSize
            let scale = assignment.size / max(pixels.width, pixels.height)
            let pointSize = CGSize(width: max(1, (pixels.width * scale).rounded()),
                                   height: max(1, (pixels.height * scale).rounded()))
            let hotspotPoints = CGPoint(x: min(hotspot.x * pointSize.width, pointSize.width - 1),
                                        y: min(hotspot.y * pointSize.height, pointSize.height - 1))
            backUpOriginal(id)
            do {
                let cursor = CursorAPI.Registered(size: pointSize, hotspot: hotspotPoints,
                                                  frameCount: asset.frames.count, frameDuration: asset.frameDuration,
                                                  images: CursorRenderer.representations(of: asset, pointSize: pointSize))
                for name in registrationNames(for: id) {
                    try CursorAPI.register(name: name, cursor: cursor)
                }
                applied += 1
            } catch {
                errorMessage = Blad("Nie udało się ustawić kursora", error.localizedDescription)
                return
            }
        }
        if !quiet && applied > 0 {
            status = applied == 1 ? "Kursor zmieniony." : "Zmieniono kursory: \(applied)."
        }
    }

    // MARK: - Zapis

    private func load() {
        guard let data = try? Data(contentsOf: configURL),
              let saved = try? JSONDecoder().decode(CursorConfig.self, from: data) else { return }
        config = saved
        for (id, assignment) in saved.assignments {
            assets[id] = asset(for: assignment)
            if assets[id] == nil { config.assignments[id] = nil }
        }
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(config).write(to: configURL, options: .atomic)
        } catch {
            errorMessage = Blad("Nie udało się zapisać ustawień", error.localizedDescription)
        }
        removeUnusedFiles()
    }

    private func removeUnusedFiles() {
        let used = Set(config.assignments.values.compactMap(\.fileName))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file != configURL.lastPathComponent && !used.contains(file) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
        }
    }
}
