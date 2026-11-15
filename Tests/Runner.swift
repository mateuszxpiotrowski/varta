import Foundation

/// Najprostszy możliwy zestaw testów. XCTest wymaga Xcode, a projekt ma się budować
/// na samych Command Line Tools — więc sprawdzenia uruchamiamy własnym programem.
enum Check {
    nonisolated(unsafe) static var failures = 0
    nonisolated(unsafe) static var total = 0
    nonisolated(unsafe) static var currentSuite = ""

    static func suite(_ name: String, _ body: () -> Void) {
        currentSuite = name
        print("\n\(name)")
        body()
    }

    static func that(_ label: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
        total += 1
        if condition {
            print("  ✓ \(label)")
        } else {
            failures += 1
            let extra = detail()
            print("  ✗ \(label)\(extra.isEmpty ? "" : " — \(extra)")")
        }
    }

    static func equal<T: Equatable>(_ label: String, _ got: T, _ want: T) {
        that(label, got == want, "jest \(got), ma być \(want)")
    }

    static func finish() -> Never {
        print("\n" + String(repeating: "─", count: 48))
        if failures == 0 {
            print("wszystkie sprawdzenia przeszły (\(total))")
        } else {
            print("niezdanych: \(failures) z \(total)")
        }
        exit(failures == 0 ? 0 : 1)
    }
}
