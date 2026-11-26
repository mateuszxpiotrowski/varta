import AppKit

MainActor.assumeIsolated {
    cursorTests()
    wheelTests()
    packTests()
    actionTests()
    pasekTests()
    rozmieszczanieTests()
    plikiTests()
    wyszukiwanieTests()
    Check.finish()
}
