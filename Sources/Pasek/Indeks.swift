import AppKit
import SwiftUI
import IOKit.ps
import Carbon.HIToolbox
import ServiceManagement
import ApplicationServices
import Network
import QuartzCore
import CoreAudio
import Combine
import UniformTypeIdentifiers
import ScreenCaptureKit

// MARK: - Indeks aplikacji (Spotlight + skan folderów, aktualizowany na żywo)

struct SpotInfo {
    let lastUsed: Date?
    let dateAdded: Date?
    let displayName: String?
}

final class AppIndexer: NSObject {
    var onUpdate: (([AppEntry]) -> Void)?

    private let query = NSMetadataQuery()
    /// Wyniki Spotlighta czytamy poza głównym wątkiem: każdy atrybut to pytanie do systemu,
    /// a data ostatniego użycia zmienia się przy każdym uruchomieniu i zamknięciu aplikacji.
    /// Na głównym wątku cały pasek stawał wtedy na około pół sekundy — także wtedy, gdy
    /// właśnie miał wrócić po zamknięciu aplikacji na pełnym ekranie.
    private let kolejkaZapytania: OperationQueue = {
        let k = OperationQueue()
        k.name = "pl.mateusz.varta.indeks"
        k.maxConcurrentOperationCount = 1
        k.qualityOfService = .utility
        return k
    }()
    private var spotlight: [String: SpotInfo] = [:]
    private var pending: DispatchWorkItem?
    private var delivered = false       // czy świeży indeks już wyprzedził cache
    /// Kodowanie i zapis nie mogą blokować rysowania, a `savedHash` ma jednego właściciela.
    private let cacheQueue = DispatchQueue(label: "pl.mateusz.varta.cache")
    private var savedHash: Int?

    static let roots: [String] = [
        "/Applications",
        "/System/Applications",
        "/System/Library/CoreServices/Applications",
        NSHomeDirectory() + "/Applications",
    ]
    static let extraPrefixes = ["/System/Volumes/Preboot/Cryptexes/App/System/Applications/",
                                "/System/Cryptexes/App/System/Applications/"]
    static let allowedPrefixes: [String] = roots.map { $0 + "/" } + extraPrefixes

    func start() {
        query.predicate = NSPredicate(format: "kMDItemContentType == 'com.apple.application-bundle'")
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        query.operationQueue = kolejkaZapytania
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(queryChanged),
                       name: .NSMetadataQueryDidFinishGathering, object: query)
        nc.addObserver(self, selector: #selector(queryChanged),
                       name: .NSMetadataQueryDidUpdate, object: query)
        kolejkaZapytania.addOperation { [query] in query.start() }
        loadCache()                        // lista z poprzedniego uruchomienia, natychmiast
        scheduleRebuild(delay: 0)          // od razu: sam skan folderów
    }

    // MARK: Cache na dysku

    private static var cacheURL: URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = dir.appendingPathComponent("pl.mateusz.winbar", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("apps.json")
    }

    /// Indeks z poprzedniego uruchomienia. Bez niego menu Start otwarte zaraz po starcie
    /// jest puste przez sekundę-dwie — tyle zajmuje Spotlight i skan czterech katalogów.
    private func loadCache() {
        guard let url = Self.cacheURL else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let data = try? Data(contentsOf: url),
                  let apps = try? JSONDecoder().decode([AppEntry].self, from: data)
            else { return }
            let fm = FileManager.default
            let zywe = apps.filter { fm.fileExists(atPath: $0.url.path) }
            guard !zywe.isEmpty else { return }
            DispatchQueue.main.async {
                // Świeży indeks mógł już dojść — wtedy cache jest tylko starszą wersją.
                guard let self, !self.delivered else { return }
                self.onUpdate?(zywe)
            }
        }
    }

    /// Zapis tylko przy realnej zmianie: Spotlight zgłasza aktualizacje dość często,
    /// a każdy zapis to kilkaset kilobajtów JSON-a.
    private func saveCache(_ apps: [AppEntry]) {
        cacheQueue.async { [weak self] in
            var hasher = Hasher()
            for a in apps { hasher.combine(a) }
            let h = hasher.finalize()
            guard let self, h != self.savedHash, let url = Self.cacheURL,
                  let data = try? JSONEncoder().encode(apps) else { return }
            self.savedHash = h
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Wołane w `kolejkaZapytania`; stan indeksu zmienia dopiero główny wątek.
    @objc private func queryChanged() {
        query.disableUpdates()
        var map: [String: SpotInfo] = [:]
        for i in 0..<query.resultCount {
            guard let item = query.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: kMDItemPath as String) as? String else { continue }
            map[path] = SpotInfo(
                lastUsed: item.value(forAttribute: kMDItemLastUsedDate as String) as? Date,
                dateAdded: item.value(forAttribute: kMDItemDateAdded as String) as? Date,
                displayName: item.value(forAttribute: kMDItemDisplayName as String) as? String)
        }
        query.enableUpdates()
        DispatchQueue.main.async { [weak self] in
            self?.spotlight = map
            self?.scheduleRebuild(delay: 0.4)
        }
    }

    private func scheduleRebuild(delay: Double) {
        pending?.cancel()
        let snapshot = spotlight
        let work = DispatchWorkItem { [weak self] in
            let entries = AppIndexer.build(spotlight: snapshot)
            DispatchQueue.main.async {
                guard let self else { return }
                self.delivered = true
                self.onUpdate?(entries)
                self.pending = nil      // nie trzymaj kopii snapshotu po przebudowie
                self.saveCache(entries)
            }
        }
        pending = work
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: work)
    }

    static func allowed(_ path: String) -> Bool {
        guard path.hasSuffix(".app") else { return false }
        if path == Config.finderPath { return true }
        // pomiń aplikacje pomocnicze schowane w innych aplikacjach
        if (path as NSString).deletingLastPathComponent.contains(".app") { return false }
        return allowedPrefixes.contains { path.hasPrefix($0) }
    }

    static func scanDirectories() -> [String] {
        var out: [String] = []
        let fm = FileManager.default
        for root in roots {
            guard let en = fm.enumerator(at: URL(fileURLWithPath: root),
                                         includingPropertiesForKeys: nil,
                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let u as URL in en {
                if u.pathExtension == "app" {
                    out.append(u.path)
                    en.skipDescendants()
                } else if en.level >= 4 {
                    en.skipDescendants()
                }
            }
        }
        out.append(Config.finderPath)
        return out
    }

    /// Im mniej, tym lepsza ścieżka do pokazania/uruchomienia
    static func rank(_ p: String) -> Int {
        if p.hasPrefix("/Applications/") { return 0 }
        if p.hasPrefix("/System/Applications/") { return 1 }
        if p.hasPrefix("/System/Volumes/") || p.hasPrefix("/System/Cryptexes/") { return 3 }
        return 2
    }

    static func build(spotlight: [String: SpotInfo]) -> [AppEntry] {
        var paths = Set(scanDirectories())
        for p in spotlight.keys where allowed(p) { paths.insert(p) }

        // 1) duplikaty przez aliasy (np. /Applications/Safari.app -> Cryptex)
        var byResolved: [String: AppEntry] = [:]
        for p in paths {
            let url = URL(fileURLWithPath: p)
            let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
            guard let e = makeEntry(url: url, resolved: resolved,
                                    spot: spotlight[p] ?? spotlight[resolved.path]) else { continue }
            if let old = byResolved[e.iconPath], rank(old.url.path) <= rank(p) { continue }
            byResolved[e.iconPath] = e
        }
        // 2) ta sama aplikacja widoczna pod dwiema ścieżkami systemowymi
        var byIdentity: [String: AppEntry] = [:]
        for e in byResolved.values {
            let key = (e.bundleID ?? e.iconPath) + "|" + e.fileName
            if let old = byIdentity[key], rank(old.url.path) <= rank(e.url.path) { continue }
            byIdentity[key] = e
        }
        return byIdentity.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func makeEntry(url: URL, resolved: URL, spot: SpotInfo?) -> AppEntry? {
        guard let bundle = Bundle(url: resolved) else { return nil }
        let info = bundle.infoDictionary ?? [:]
        if (info["LSBackgroundOnly"] as? Bool) == true { return nil }

        let loc = bundle.localizedInfoDictionary ?? [:]
        let fileName = url.deletingPathExtension().lastPathComponent
        let finderName = stripAppSuffix(FileManager.default.displayName(atPath: url.path))
        let spotName = spot?.displayName.map(stripAppSuffix)
        let locName = (loc["CFBundleDisplayName"] as? String) ?? (loc["CFBundleName"] as? String)
        let isPolish = bundle.preferredLocalizations.first?.hasPrefix("pl") == true

        let name: String
        if finderName != fileName {
            name = finderName
        } else if let s = spotName, !s.isEmpty, s != fileName {
            name = s
        } else if isPolish, let l = locName, !l.isEmpty {
            name = l
        } else {
            name = fileName
        }

        var raw: [String] = [name, fileName, finderName]
        if let s = spotName { raw.append(s) }
        if let l = locName { raw.append(l) }
        if let n = info["CFBundleName"] as? String { raw.append(n) }
        if let n = info["CFBundleDisplayName"] as? String { raw.append(n) }
        if let id = bundle.bundleIdentifier, let last = id.split(separator: ".").last { raw.append(String(last)) }

        var seen = Set<String>()
        var keys: [SearchKey] = []
        for r in raw where !r.isEmpty {
            let k = SearchKey(r)
            if seen.insert(k.full).inserted { keys.append(k) }
        }

        return AppEntry(url: url, iconPath: resolved.path, name: name, fileName: fileName,
                        bundleID: bundle.bundleIdentifier, keys: keys,
                        lastUsed: spot?.lastUsed, dateAdded: spot?.dateAdded)
    }
}

struct LetterGroup: Identifiable {
    let id: String
    let apps: [AppEntry]
}

struct TaskItem: Identifiable {
    let id: String
    let url: URL?
    let app: NSRunningApplication?
}

/// Puste miejsce po ikonie, która zniknęła z paska — patrz `AppModel.duchy`.
struct DuchIkony: Identifiable {
    let id: String
    /// Pozycja, która zniknęła: z niej ikona i położenie do animacji.
    let item: TaskItem
    /// Jej miejsce na pasku przed zniknięciem.
    let indeks: Int
}

struct BatteryInfo: Equatable {
    let percent: Int
    /// Bateria faktycznie się ładuje.
    let charging: Bool
    /// Zasilacz podłączony (także przy pełnej baterii, która się już nie ładuje).
    let podlaczona: Bool
    var symbol: String {
        if charging || (podlaczona && percent >= 100) { return "battery.100.bolt" }
        switch percent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
}
