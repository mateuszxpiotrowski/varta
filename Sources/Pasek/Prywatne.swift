import AppKit
import ApplicationServices

// MARK: - Okna na innych biurkach (nieudokumentowane funkcje systemu)
//
// Publiczne API widzi okna tylko na bieżącym biurku: Dostępność (`kAXWindows`) zwraca
// wyłącznie je, a zrzut okna z innego biurka bywa pusty. Okno na pełnym ekranie ZAWSZE
// ma własne biurko, więc dla Varty było niewidzialne: podgląd nie umiał do niego
// przełączyć, miniatura była pusta albo żadna, a okno liczyło się tylko dzięki tytułowi.
//
// Te same funkcje od lat stosują przełączniki okien (AltTab, Contexts). Każdą szukamy
// w czasie działania (`dlsym`); gdy którejś zabraknie w przyszłym macOS, Varta wraca
// do zachowania publicznego API zamiast się wywrócić.

enum PrywatneAPI {
    private static func symbol<T>(_ nazwa: String, _: T.Type) -> T? {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), nazwa) else {   // RTLD_DEFAULT
            dziennikPaska.error("brak funkcji systemowej \(nazwa, privacy: .public)")
            return nil
        }
        return unsafeBitCast(p, to: T.self)
    }

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias RemoteTokenFn = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias FrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias PsnFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias ConnFn = @convention(c) () -> UInt32
    private typealias CaptureFn = @convention(c) (UInt32, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?
    private typealias DisplaySpacesFn = @convention(c) (UInt32) -> Unmanaged<CFArray>?
    private typealias AddToSpacesFn = @convention(c) (UInt32, CFArray, CFArray) -> Void
    private typealias SpacesFn = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let getWindow = symbol("_AXUIElementGetWindow", GetWindowFn.self)
    private static let remoteToken = symbol("_AXUIElementCreateWithRemoteToken", RemoteTokenFn.self)
    private static let setFront = symbol("_SLPSSetFrontProcessWithOptions", FrontFn.self)
    private static let postEvent = symbol("SLPSPostEventRecordTo", PostEventFn.self)
    private static let psnForPid = symbol("GetProcessForPID", PsnFn.self)
    private static let mainConnection = symbol("SLSMainConnectionID", ConnFn.self)
    private static let capture = symbol("SLSHWCaptureWindowList", CaptureFn.self)
    private static let biurkaOkien = symbol("SLSCopySpacesForWindows", SpacesFn.self)
    private static let biurkaEkranow = symbol("SLSCopyManagedDisplaySpaces", DisplaySpacesFn.self)
    private static let dodajDoBiurek = symbol("SLSAddWindowsToSpaces", AddToSpacesFn.self)

    // MARK: Okna schowane przez aplikację

    /// Czy okno leży na jakimkolwiek biurku. Okno schowane przez aplikację (Electron
    /// trzyma tak gotowe, niewidoczne okna) nie leży na żadnym — a w CGWindowList
    /// wygląda tak samo jak okno na innym biurku: jest „poza ekranem" i ma tytuł.
    /// `nil` — funkcji systemowej zabrakło.
    static func naBiurku(_ id: CGWindowID) -> Bool? {
        guard let mainConnection, let biurkaOkien else { return nil }
        let lista = biurkaOkien(mainConnection(), 7, [NSNumber(value: id)] as CFArray)?   // 7 = wszystkie biurka
            .takeRetainedValue() as? [NSNumber]
        return !(lista ?? []).isEmpty
    }

    /// Czy okno leży na biurku innym niż bieżące (maska 6: inne biurka użytkownika). Okno
    /// zminimalizowane leży dla systemu na biurku, z którego zjechało — na bieżącym nie
    /// trafia tu nigdy. `nil` — funkcji systemowej zabrakło.
    static func naInnymBiurku(_ id: CGWindowID) -> Bool? {
        guard let mainConnection, let biurkaOkien else { return nil }
        let lista = biurkaOkien(mainConnection(), 6, [NSNumber(value: id)] as CFArray)?
            .takeRetainedValue() as? [NSNumber]
        return !(lista ?? []).isEmpty
    }

    // MARK: Rodzaj bieżącego biurka

    /// Czy bieżące biurko tego ekranu (ramka AppKitu) jest pełnoekranowe — także dzielone
    /// (Split View). `nil` — nie wiadomo. Tylko z głównego wątku (`NSScreen`).
    static func biurkoPelnoekranowe(ekran: NSRect) -> Bool? {
        biezaceBiurko(ekran: ekran).map { $0.typ == 4 }      // 0 — zwykłe biurko, 4 — pełny ekran
    }

    private static func biezaceBiurko(ekran: NSRect) -> (numer: NSNumber, typ: Int)? {
        guard let mainConnection, let biurkaEkranow,
              let numer = NSScreen.screens.first(where: { $0.frame == ekran })?
                .deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(numer)?.takeRetainedValue(),
              let ekrany = biurkaEkranow(mainConnection())?.takeRetainedValue() as? [[String: Any]]
        else { return nil }
        // Bez „Osobnych biurek na wyświetlaczach" wszystkie ekrany są wpisane pod nazwą „Main".
        let nazwa = CFUUIDCreateString(nil, uuid) as String
        let wpis = ekrany.first { $0["Display Identifier"] as? String == nazwa }
            ?? ekrany.first { $0["Display Identifier"] as? String == "Main" }
        guard let biurko = wpis?["Current Space"] as? [String: Any], let typ = biurko["type"] as? Int,
              let numer = biurko["id64"] as? NSNumber else { return nil }
        return (numer, typ)
    }

    /// Czy okno Varty jest przypisane do bieżącego biurka tego ekranu. `nil` — nie wiadomo,
    /// także dla okna wystawionego przed chwilą, którego system jeszcze nigdzie nie przypisał.
    static func naBiezacymBiurku(_ id: CGWindowID, ekran: NSRect) -> Bool? {
        guard let mainConnection, let biurkaOkien, let biurko = biezaceBiurko(ekran: ekran) else { return nil }
        let lista = biurkaOkien(mainConnection(), 7, [NSNumber(value: id)] as CFArray)?
            .takeRetainedValue() as? [NSNumber]
        guard let lista, !lista.isEmpty else { return nil }
        return lista.contains(biurko.numer)
    }

    /// Dopisuje własne okno do bieżącego biurka. Okno z `.canJoinAllSpaces` powinno być na
    /// wszystkich, ale serwer okien potrafi zostawić je tylko na biurku aplikacji na pełnym
    /// ekranie — i wtedy ani `orderOut` + `orderFront`, ani ponowne ustawienie
    /// `collectionBehavior` nie przenoszą go z powrotem (sprawdzone na macOS 27).
    static func dodajDoBiezacegoBiurka(_ id: CGWindowID, ekran: NSRect) {
        guard let mainConnection, let dodajDoBiurek, let biurko = biezaceBiurko(ekran: ekran) else { return }
        dodajDoBiurek(mainConnection(), [NSNumber(value: id)] as CFArray, [biurko.numer] as CFArray)
    }

    // MARK: Numer okna z elementu Dostępności

    /// Numer okna (ten sam co w CGWindowList) dla okna z Dostępności. Pozwala łączyć
    /// oba źródła po numerze zamiast po ramce — ramki potrafią się rozjechać w trakcie
    /// przesuwania, a okno pełnoekranowe ma ramkę równą ekranowi, jak każde inne takie.
    static func numerOkna(_ el: AXUIElement) -> CGWindowID? {
        guard let getWindow else { return nil }
        var id: CGWindowID = 0
        return getWindow(el, &id) == .success && id != 0 ? id : nil
    }

    // MARK: Okna z innych biurek

    /// Elementy Dostępności dla podanych numerów okien, także z innych biurek.
    /// Aplikacja numeruje swoje elementy kolejno, więc da się je odtworzyć po numerze
    /// i sprawdzić, które są szukanymi oknami. Kończymy, gdy znajdą się wszystkie;
    /// górna granica to zabezpieczenie przed aplikacją, która nie odpowiada.
    /// Woła IPC do aplikacji — nigdy z głównego wątku.
    static func elementyOkien(pid: pid_t, szukane: Set<CGWindowID>) -> [CGWindowID: AXUIElement] {
        guard let remoteToken, getWindow != nil, !szukane.isEmpty else { return [:] }
        var token = Data(count: 20)
        withUnsafeBytes(of: pid) { token.replaceSubrange(0..<4, with: $0) }
        withUnsafeBytes(of: Int32(0)) { token.replaceSubrange(4..<8, with: $0) }
        withUnsafeBytes(of: Int32(0x636f636f)) { token.replaceSubrange(8..<12, with: $0) }   // „coco"
        var znalezione: [CGWindowID: AXUIElement] = [:]
        let start = Date()
        for numer: UInt64 in 0..<1500 {
            withUnsafeBytes(of: numer) { token.replaceSubrange(12..<20, with: $0) }
            guard let el = remoteToken(token as CFData)?.takeRetainedValue() else { continue }
            AXUIElementSetMessagingTimeout(el, 0.05)
            if let id = numerOkna(el), szukane.contains(id) {
                znalezione[id] = el
                if znalezione.count == szukane.count { break }
            }
            if Date().timeIntervalSince(start) > 0.6 { break }
        }
        return znalezione
    }

    // MARK: Przełączenie na konkretne okno

    /// Przenosi na wierzch dokładnie to okno — razem z przełączeniem na jego biurko,
    /// także pełnoekranowe. Sama aktywacja aplikacji przenosi na biurko jej ostatniego
    /// okna, a nie wybranego. Zwraca `false`, gdy funkcji systemowych zabrakło.
    @discardableResult
    static func przelaczNaOkno(pid: pid_t, id: CGWindowID) -> Bool {
        guard let psnForPid, let setFront, let postEvent else { return false }
        var psn = ProcessSerialNumber()
        guard psnForPid(pid, &psn) == noErr else { return false }
        guard setFront(&psn, id, 0x200) == .success else { return false }   // kCPSUserGenerated
        // Zdarzenie „to okno ma fokus", które Dock wysyła przy kliknięciu w okno.
        var bajty = [UInt8](repeating: 0, count: 0xf8)
        bajty[0x04] = 0xf8
        bajty[0x3a] = 0x10
        withUnsafeBytes(of: id) { for (i, b) in $0.enumerated() { bajty[0x3c + i] = b } }
        for i in 0x20..<0x30 { bajty[i] = 0xff }
        bajty[0x08] = 0x01
        _ = bajty.withUnsafeMutableBufferPointer { postEvent(&psn, $0.baseAddress!) }
        bajty[0x08] = 0x02
        _ = bajty.withUnsafeMutableBufferPointer { postEvent(&psn, $0.baseAddress!) }
        return true
    }

    // MARK: Miniatura okna z dowolnego biurka

    /// Zrzut okna prosto z serwera okien: działa także dla okien na innych biurkach
    /// i zminimalizowanych, gdzie ScreenCaptureKit oddaje pusty obraz albo nic.
    /// Wymaga tej samej zgody na Nagrywanie ekranu.
    static func zrzutOkna(_ id: CGWindowID) -> CGImage? {
        guard let mainConnection, let capture else { return nil }
        var numer = id
        // ignoreGlobalClipShape | nominalResolution — bez przycinania do ekranu, w 1×.
        let opcje: UInt32 = (1 << 11) | (1 << 9)
        guard let lista = capture(mainConnection(), &numer, 1, opcje)?.takeRetainedValue() as? [CGImage]
        else { return nil }
        return lista.first.flatMap { $0.width > 1 && $0.height > 1 ? $0 : nil }
    }
}
