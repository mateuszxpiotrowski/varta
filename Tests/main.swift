import AppKit

MainActor.assumeIsolated {
    cursorTests()
    wheelTests()
    packTests()
    actionTests()
    pasekTests()
    Check.finish()
}
