import Foundation

func nieUsypiajTests() {
    Check.suite("Nie usypiaj: reguła sudo") {
        for dobra in ["mateusz", "jan.kowalski", "ola_2", "a-b"] {
            Check.that("nazwa „\(dobra)” przechodzi", NieUsypiajReguly.poprawnyUzytkownik(dobra))
        }
        for zla in ["", "-n", ".ukryty", "jan kowalski", "o'neil", "łucja", "root;rm", "a\nb",
                    String(repeating: "a", count: 65)] {
            Check.that("nazwa „\(zla.prefix(12).replacingOccurrences(of: "\n", with: "⏎"))” odrzucona", !NieUsypiajReguly.poprawnyUzytkownik(zla))
        }
        Check.that("zła nazwa — bez reguły i bez skryptu",
                   NieUsypiajReguly.regula(uzytkownik: "a b") == nil
                       && NieUsypiajReguly.skryptInstalacji(uzytkownik: "a;b") == nil)

        let wiersze = NieUsypiajReguly.regula(uzytkownik: "jan") ?? []
        Check.equal("reguła pozwala tylko na dwa polecenia pmset", wiersze.last,
                    "jan ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0")
        Check.that("komentarze w ASCII", wiersze.dropLast().allSatisfy { $0.hasPrefix("# ") && $0.allSatisfy(\.isASCII) })
        Check.that("polecenia jak w regule", NieUsypiajReguly.wylaczUsypianie.joined(separator: " ") == "/usr/bin/pmset -a disablesleep 1"
                   && NieUsypiajReguly.przywrocUsypianie.joined(separator: " ") == "/usr/bin/pmset -a disablesleep 0")

        let katalog = FileManager.default.temporaryDirectory.appendingPathComponent("varta-sudoers-\(getpid())")
        try? FileManager.default.createDirectory(at: katalog, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: katalog) }

        let plik = katalog.appendingPathComponent("regula").path
        try? (wiersze.joined(separator: "\n") + "\n").write(toFile: plik, atomically: true, encoding: .utf8)
        Check.equal("visudo przyjmuje regułę", uruchom("/usr/sbin/visudo", ["-cf", plik]), 0)

        // Cały skrypt instalacji przez osascript, tylko bez roota: zamiast `install`
        // do sudoers.d — kopia do katalogu tymczasowego. Sprawdza cytowanie w powłoce
        // i w AppleScripcie naraz.
        let kopia = katalog.appendingPathComponent("zainstalowana").path
        let skrypt = (NieUsypiajReguly.skryptInstalacji(uzytkownik: "jan") ?? "")
            .replacingOccurrences(of: "/usr/bin/install -m 0440 -o root -g wheel \"$f\" \(NieUsypiajReguly.plikReguly)",
                                  with: "/bin/cp \"$f\" '\(kopia)'")
        Check.that("skrypt ma krok instalacji do podmiany", skrypt.contains(kopia))
        let apple = NieUsypiajReguly.appleScript(skrypt, pytanie: "Pytanie z \"cudzysłowem\"")
        Check.that("AppleScript prosi o uprawnienia administratora", apple.hasSuffix(" with administrator privileges"))
        let status = uruchom("/usr/bin/osascript",
                             ["-e", apple.replacingOccurrences(of: " with administrator privileges", with: "")])
        Check.equal("skrypt przez osascript kończy się dobrze", status, 0)
        Check.equal("skrypt zapisuje dokładnie regułę", try? String(contentsOfFile: kopia, encoding: .utf8),
                    wiersze.joined(separator: "\n") + "\n")

        // Zepsuta reguła nie może trafić na miejsce: visudo ją zatrzymuje i nic się nie kopiuje.
        let zepsuty = skrypt.replacingOccurrences(of: "NOPASSWD:", with: "NOPASSWD")
        try? FileManager.default.removeItem(atPath: kopia)
        Check.that("zepsuta reguła zatrzymana przed instalacją",
                   uruchom("/bin/sh", ["-c", zepsuty]) != 0 && !FileManager.default.fileExists(atPath: kopia))

        Check.equal("cytowanie w AppleScripcie",
                    NieUsypiajReguly.appleScript("a\"b\\c", pytanie: "p\""),
                    "do shell script \"a\\\"b\\\\c\" with prompt \"p\\\"\" with administrator privileges")
        Check.equal("cofnięcie zgody: usypianie wraca, reguła znika", NieUsypiajReguly.skryptUsuniecia,
                    "/usr/bin/pmset -a disablesleep 0; /bin/rm -f /etc/sudoers.d/varta-nie-usypiaj")
    }

    Check.suite("Nie usypiaj: stan") {
        let wyjscie = """
            System-wide power settings:
             SleepDisabled\t\t1
            Currently in use:
             standby              1
             sleep                1 (sleep prevented by coreaudiod)
            """
        Check.equal("SleepDisabled 1", NieUsypiajReguly.usypianieWylaczone(pmset: wyjscie), true)
        Check.equal("SleepDisabled 0", NieUsypiajReguly.usypianieWylaczone(
            pmset: wyjscie.replacingOccurrences(of: "\t\t1", with: "\t\t0")), false)
        Check.equal("bez SleepDisabled — nie wiadomo", NieUsypiajReguly.usypianieWylaczone(pmset: " sleep 1\n"), nil)

        Check.equal("wyłączone", NieUsypiajReguly.opis(wlaczony: false, klapa: true, ekranGasnie: true),
                    "Mac zasypia jak zwykle")
        Check.equal("z klapą, ekran świeci", NieUsypiajReguly.opis(wlaczony: true, klapa: true, ekranGasnie: false),
                    "Mac nie zaśnie, także po zamknięciu klapy — ekran nie gaśnie")
        Check.equal("bez klapy, ekran gaśnie", NieUsypiajReguly.opis(wlaczony: true, klapa: false, ekranGasnie: true),
                    "Mac nie zaśnie z bezczynności — ekran gaśnie")
    }
}

private func uruchom(_ program: String, _ argumenty: [String]) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: program)
    p.arguments = argumenty
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return -1 }
    p.waitUntilExit()
    return p.terminationStatus
}
