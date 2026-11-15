import AppKit
import ApplicationServices

// MARK: - Plakietki na ikonach (liczba nieprzeczytanych itp.)

/// macOS nie udostępnia cudzych plakietek żadnym publicznym API — zna je tylko Dock.
/// Ponieważ Dock i tak żyje schowany pod paskiem, czytamy je z jego drzewa Dostępności:
/// każda pozycja Docka ma adres aplikacji (`AXURL`) i tekst plakietki (`AXStatusLabel`).
/// Wymaga zgody na Dostępność; bez niej plakietek po prostu nie ma.
enum Plakietki {
    /// Klucz: znormalizowana ścieżka pakietu aplikacji. Woła AX, więc nigdy z głównego wątku.
    static func odczytaj() -> [String: String] {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [:] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.4)
        var out: [String: String] = [:]
        for lista in axChildren(app) {
            for pozycja in axChildren(lista) {
                guard let tekst = axString(pozycja, "AXStatusLabel"), !tekst.isEmpty,
                      let url = axValue(pozycja, "AXURL") as? URL else { continue }
                out[klucz(url)] = tekst
            }
        }
        return out
    }

    static func klucz(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
