import Foundation

/// Właściciel stanu kursorów i koła menu. W Kursorach trzymał go `@main struct …: App`
/// przez `@StateObject`; po scaleniu z paskiem punkt wejścia jest jeden i należy do
/// AppKitu (`VartaMain`), więc te dwa obiekty muszą mieć właściciela żyjącego tak długo
/// jak aplikacja. Okno ustawień wstrzykuje je przez `.environmentObject`, dokładnie tak
/// jak robiła to scena SwiftUI — reszta widoków nie wie o zmianie.
///
/// Nie ma tu `MenuBarExtra`: Varta chowa pasek menu macOS, więc ikona w nim byłaby
/// niewidoczna. Do tych samych czynności prowadzi menu Start i okno ustawień.
enum Kursory {
    /// Jedna nazwa katalogu danych dla `CursorStore` i dla migracji ze starych Kursorów.
    /// Poza izolacją, bo czyta ją też `Migracja`, zanim cokolwiek powstanie.
    nonisolated static let nazwaKatalogu = "Varta"

    /// Oba typy są izolowane do głównego aktora, więc i te właściwości muszą być —
    /// wcześniej tworzył je `@StateObject`, który sam siedzi na głównym aktorze.
    @MainActor static let store = CursorStore()
    @MainActor static let wheel = FinderWheel()
}
