import AppKit

/// Gdzie trafia akcja: folder, w którym otwarto koło, i plik pod wskaźnikiem (o ile był).
struct WheelContext {
    var folder: URL
    var item: URL?

    /// To, czego dotyczy akcja — plik, jeśli wskazano konkretny, w przeciwnym razie sam folder.
    var subject: URL { item ?? folder }
}

/// Pozycja koła: co pokazać i co zrobić.
struct WheelAction: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var symbol: String
    var kind: Kind
    var scope: Scope = .anywhere
    var enabled = true

    /// Czynność. Własne polecenie dostaje ścieżki przez `%f` (plik albo folder) i `%d` (folder).
    enum Kind: Codable, Equatable {
        case newFolder
        case newTextFile
        case openInTerminal
        case copyPath
        case showInfo
        case toggleHiddenFiles
        case moveToTrash
        case shell(String)
        case openWith(String)
    }

    /// Kiedy pozycja ma się pokazać.
    enum Scope: String, Codable, CaseIterable {
        case anywhere
        case emptySpace
        case item

        var label: String {
            switch self {
            case .anywhere: return "Zawsze"
            case .emptySpace: return "Na pustym miejscu"
            case .item: return "Na pliku lub folderze"
            }
        }
    }

    func fits(hasItem: Bool) -> Bool {
        switch scope {
        case .anywhere: return true
        case .emptySpace: return !hasItem
        case .item: return hasItem
        }
    }

    /// Zestaw, od którego zaczyna każdy — połowa pozycji dla pustego miejsca, połowa dla pliku.
    static let standard: [WheelAction] = [
        WheelAction(title: "Nowy folder", symbol: "folder.badge.plus",
                    kind: .newFolder, scope: .emptySpace),
        WheelAction(title: "Otwórz w Terminalu", symbol: "terminal",
                    kind: .openInTerminal, scope: .emptySpace),
        WheelAction(title: "Nowy plik tekstowy", symbol: "doc.badge.plus",
                    kind: .newTextFile, scope: .emptySpace),
        WheelAction(title: "Kopiuj ścieżkę", symbol: "doc.on.clipboard",
                    kind: .copyPath, scope: .item),
        WheelAction(title: "Pokaż informacje", symbol: "info.circle",
                    kind: .showInfo, scope: .item),
        WheelAction(title: "Przenieś do kosza", symbol: "trash",
                    kind: .moveToTrash, scope: .item),
    ]

    /// Gotowce do wyboru przy dodawaniu pozycji.
    static let catalogue: [WheelAction] = standard + [
        WheelAction(title: "Pokaż ukryte pliki", symbol: "eye",
                    kind: .toggleHiddenFiles, scope: .anywhere),
        WheelAction(title: "Własne polecenie", symbol: "chevron.left.forwardslash.chevron.right",
                    kind: .shell("open -a Terminal %d"), scope: .anywhere),
        WheelAction(title: "Otwórz w aplikacji", symbol: "app.badge",
                    kind: .openWith("/System/Applications/TextEdit.app"), scope: .anywhere),
    ]

    // MARK: - Wykonanie

    func run(in context: WheelContext) throws {
        switch kind {
        case .newFolder:
            let name = FinderWheel.freeName("Nowy folder", in: context.folder)
            try FileManager.default.createDirectory(at: context.folder.appendingPathComponent(name),
                                                    withIntermediateDirectories: false)
        case .newTextFile:
            let name = FinderWheel.freeName("Nowy plik.txt", in: context.folder)
            try Data().write(to: context.folder.appendingPathComponent(name), options: .withoutOverwriting)
        case .openInTerminal:
            open(context.folder, with: "/System/Applications/Utilities/Terminal.app")
        case .copyPath:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(context.subject.path, forType: .string)
        case .showInfo:
            // Okno informacji otwiera sam Finder — nie ma na to innego API.
            run(script: "tell application \"Finder\" to open information window of (POSIX file \"\(context.subject.path)\" as alias)")
        case .moveToTrash:
            try FileManager.default.trashItem(at: context.subject, resultingItemURL: nil)
        case .toggleHiddenFiles:
            toggleHiddenFiles()
        case .shell(let command):
            try shell(command, in: context)
        case .openWith(let application):
            open(context.subject, with: application)
        }
    }

    private func open(_ url: URL, with application: String) {
        NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: application),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    /// Podstawia ścieżki w poleceniu. Cudzysłowy dokładamy sami, żeby spacje w nazwach nie psuły wywołania.
    func expand(_ command: String, in context: WheelContext) -> String {
        command
            .replacingOccurrences(of: "%f", with: "'" + context.subject.path.replacingOccurrences(of: "'", with: "'\\''") + "'")
            .replacingOccurrences(of: "%d", with: "'" + context.folder.path.replacingOccurrences(of: "'", with: "'\\''") + "'")
    }

    private func shell(_ command: String, in context: WheelContext) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", expand(command, in: context)]
        process.currentDirectoryURL = context.folder
        try process.run()
    }

    private func toggleHiddenFiles() {
        let defaults = UserDefaults(suiteName: "com.apple.finder")
        let shown = defaults?.bool(forKey: "AppleShowAllFiles") ?? false
        defaults?.set(!shown, forKey: "AppleShowAllFiles")
        // Finder czyta to ustawienie tylko przy starcie, więc trzeba go przeładować.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Finder"]
        try? process.run()
    }

    private func run(script source: String) {
        guard let script = NSAppleScript(source: source) else { return }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
    }
}

/// Lista pozycji koła zapisana na dysku.
struct WheelLayout: Codable {
    var actions: [WheelAction] = WheelAction.standard
    /// Czas przytrzymania w sekundach.
    var holdDelay: Double = 0.4
    /// Promień koła w punktach.
    var radius: Double = 132
    var trigger: Trigger = .holdLeft

    enum Trigger: String, Codable, CaseIterable {
        case holdLeft
        case optionClick
        case middleClick

        var label: String {
            switch self {
            case .holdLeft: return "Przytrzymanie lewego przycisku"
            case .optionClick: return "⌥ i kliknięcie"
            case .middleClick: return "Środkowy przycisk"
            }
        }
    }

    func visible(hasItem: Bool) -> [WheelAction] {
        actions.filter { $0.enabled && $0.fits(hasItem: hasItem) }
    }
}
