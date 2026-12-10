import AppKit
import SwiftUI

// MARK: - Wymyślone dane: aplikacje systemowe Apple, okna z treścią-atrapą, tapeta
//
// Tylko aplikacje dostarczane z macOS (te same u każdego) i zmyślone treści — żadnych
// plików, nazw, kontaktów ani zdjęć z komputera, na którym powstają animacje.

struct Apka: Identifiable, Hashable {
    let nazwa: String
    /// Nazwa pliku — w menu Start pod polską nazwą widać angielską.
    let plik: String
    let sciezka: String
    /// Udawany identyfikator procesu — klucz pamięci barw cieczy.
    let pid: pid_t
    var id: String { sciezka }

    var ikona: NSImage { Apki.ikona(self) }
    /// Barwa cieczy w podglądzie i ⌘Tab — liczona z ikony tak samo jak w Varcie.
    var barwa: Color { BarwyCieczy.dla(pid: pid, ikona: ikona) }

    static func == (a: Apka, b: Apka) -> Bool { a.sciezka == b.sciezka }
    func hash(into h: inout Hasher) { h.combine(sciezka) }
}

enum Apki {
    private static var licznik: pid_t = 9000
    private static func a(_ nazwa: String, _ plik: String, _ sciezka: String) -> Apka {
        licznik += 1
        return Apka(nazwa: nazwa, plik: plik, sciezka: sciezka, pid: licznik)
    }
    private static let s = "/System/Applications/"

    static let finder = a("Finder", "Finder", "/System/Library/CoreServices/Finder.app")
    static let safari = a("Safari", "Safari", "/Applications/Safari.app")
    static let poczta = a("Mail", "Mail", s + "Mail.app")
    static let wiadomosci = a("Messages", "Messages", s + "Messages.app")
    static let kalendarz = a("Calendar", "Calendar", s + "Calendar.app")
    static let notatki = a("Notes", "Notes", s + "Notes.app")
    static let muzyka = a("Music", "Music", s + "Music.app")
    static let zdjecia = a("Photos", "Photos", s + "Photos.app")
    static let terminal = a("Terminal", "Terminal", s + "Utilities/Terminal.app")
    static let ustawienia = a("System Settings", "System Settings", s + "System Settings.app")
    static let kalkulator = a("Calculator", "Calculator", s + "Calculator.app")
    static let mapy = a("Maps", "Maps", s + "Maps.app")
    static let przypomnienia = a("Reminders", "Reminders", s + "Reminders.app")
    static let textedit = a("TextEdit", "TextEdit", s + "TextEdit.app")
    static let appStore = a("App Store", "App Store", s + "App Store.app")
    static let podglad = a("Preview", "Preview", s + "Preview.app")
    static let pogoda = a("Weather", "Weather", s + "Weather.app")
    static let kontakty = a("Contacts", "Contacts", s + "Contacts.app")
    static let facetime = a("FaceTime", "FaceTime", s + "FaceTime.app")
    static let ksiazki = a("Books", "Books", s + "Books.app")
    static let podcasty = a("Podcasts", "Podcasts", s + "Podcasts.app")
    static let freeform = a("Freeform", "Freeform", s + "Freeform.app")
    static let dyktafon = a("Voice Memos", "Voice Memos", s + "VoiceMemos.app")
    static let zegar = a("Clock", "Clock", s + "Clock.app")
    static let dom = a("Home", "Home", s + "Home.app")
    static let gielda = a("Stocks", "Stocks", s + "Stocks.app")
    static let hasla = a("Passwords", "Passwords", s + "Passwords.app")
    static let skroty = a("Shortcuts", "Shortcuts", s + "Shortcuts.app")
    static let monitor = a("Activity Monitor", "Activity Monitor", s + "Utilities/Activity Monitor.app")
    static let narzedziaDyskowe = a("Disk Utility", "Disk Utility", s + "Utilities/Disk Utility.app")
    static let varta = a("Varta", "Varta", "Varta")

    /// Lista A–Z menu Start.
    static let wszystkie: [Apka] = [
        appStore, dom, dyktafon, facetime, finder, freeform, gielda, hasla, kalendarz, kalkulator,
        kontakty, ksiazki, mapy, monitor, muzyka, narzedziaDyskowe, notatki, podcasty, podglad, pogoda,
        poczta, przypomnienia, safari, skroty, terminal, textedit, ustawienia, varta, wiadomosci, zdjecia, zegar,
    ].sorted { $0.nazwa.localizedStandardCompare($1.nazwa) == .orderedAscending }

    private static var pamiec: [String: NSImage] = [:]
    static func ikona(_ a: Apka) -> NSImage {
        if let i = pamiec[a.sciezka] { return i }
        let i: NSImage
        if a.sciezka == "Varta" {
            i = NSImage(contentsOfFile: "Resources/Varta.icns") ?? NSImage(size: NSSize(width: 64, height: 64))
        } else {
            // Safari w macOS 26 to dowiązanie do kryptoksu — bez rozwinięcia ikona ma strzałkę aliasu.
            i = NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: a.sciezka).resolvingSymlinksInPath().path)
        }
        pamiec[a.sciezka] = i
        return i
    }
}

// MARK: Tapeta

/// Własna, abstrakcyjna tapeta — zamiast tapety z komputera.
struct Tapeta: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.13, blue: 0.27), Color(red: 0.20, green: 0.09, blue: 0.30)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 0.10, green: 0.55, blue: 0.70).opacity(0.55))
                .frame(width: 900, height: 900).blur(radius: 160).offset(x: -420, y: -260)
            Circle().fill(Color(red: 0.75, green: 0.25, blue: 0.55).opacity(0.45))
                .frame(width: 800, height: 800).blur(radius: 170).offset(x: 480, y: 260)
            Circle().fill(Color(red: 0.95, green: 0.55, blue: 0.25).opacity(0.22))
                .frame(width: 600, height: 600).blur(radius: 150).offset(x: 260, y: -300)
        }
        .frame(width: PokazEkran.szerokosc, height: PokazEkran.wysokosc)
        .clipped()
    }
}

// MARK: Okna-atrapy

enum RodzajOkna: Hashable {
    case pogoda, przepis, dokumentacja, notatki, terminal, poczta, finder, kalendarz, wiadomosci, zdjecia, muzyka
}

/// Okno aplikacji z treścią-atrapą: pasek tytułu z przyciskami, a w środku bloki i kreski
/// udające tekst. Te same okna leżą na biurku i trafiają do miniatur.
struct MakietaOkna: View {
    let tytul: String
    let rodzaj: RodzajOkna
    var aktywne = true

    private static let promien: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            pasekTytulu
            tresc.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
        }
        .background(Color(white: rodzaj == .terminal ? 0.08 : 0.15))
        .clipShape(RoundedRectangle(cornerRadius: Self.promien, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Self.promien, style: .continuous)
            .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.5))
    }

    private var swiatla: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(aktywne ? [Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18),
                                     Color(red: 0.16, green: 0.78, blue: 0.25)][i] : Color(white: 0.35))
                    .frame(width: 12, height: 12)
            }
        }
    }

    private var adres: String? {
        switch rodzaj {
        case .pogoda: return "pogoda.example"
        case .przepis: return "kuchnia.example/pierogi"
        case .dokumentacja: return "docs.example/swiftui"
        default: return nil
        }
    }

    private var pasekTytulu: some View {
        ZStack {
            if let adres {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 9))
                    Text(adres)
                }
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 300, height: 26)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            } else {
                Text(tytul).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(aktywne ? 0.85 : 0.45))
            }
            HStack { swiatla; Spacer() }.padding(.leading, 14)
        }
        .frame(height: 44)
        .background(Color(white: rodzaj == .terminal ? 0.13 : 0.19))
    }

    @ViewBuilder private var tresc: some View {
        switch rodzaj {
        case .pogoda: Atrapy.pogoda
        case .przepis: Atrapy.przepis
        case .dokumentacja: Atrapy.dokumentacja
        case .notatki: Atrapy.notatki
        case .terminal: Atrapy.terminal
        case .poczta: Atrapy.poczta
        case .finder: Atrapy.finder
        case .kalendarz: Atrapy.kalendarz
        case .wiadomosci: Atrapy.wiadomosci
        case .zdjecia: Atrapy.zdjecia
        case .muzyka: Atrapy.muzyka
        }
    }
}

/// Kreska udająca wiersz tekstu.
struct Kreska: View {
    var szer: CGFloat
    var wys: CGFloat = 8
    var jasnosc = 0.22
    var body: some View {
        RoundedRectangle(cornerRadius: wys / 2).fill(Color.white.opacity(jasnosc)).frame(width: szer, height: wys)
    }
}

enum Atrapy {
    static func akapit(_ szerokosci: [CGFloat], odstep: CGFloat = 9) -> some View {
        VStack(alignment: .leading, spacing: odstep) {
            ForEach(Array(szerokosci.enumerated()), id: \.offset) { _, s in Kreska(szer: s) }
        }
    }

    static var pogoda: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 26) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 64))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Warsaw").font(.system(size: 22, weight: .semibold))
                    Text("3°").font(.system(size: 54, weight: .thin))
                    Text("Partly Cloudy").font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 8) {
                        Text("\(12 + i):00").font(.system(size: 11)).foregroundStyle(.secondary)
                        Image(systemName: ["sun.max.fill", "cloud.sun.fill", "cloud.fill", "cloud.drizzle.fill",
                                           "cloud.fill", "cloud.sun.fill", "moon.stars.fill"][i])
                            .symbolRenderingMode(.multicolor).font(.system(size: 20))
                        Text("\([3, 4, 4, 2, 2, 1, 0][i])°").font(.system(size: 13, weight: .medium))
                    }
                    .frame(width: 62, height: 92)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
                }
            }
            akapit([520, 470, 500, 300])
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.33, blue: 0.58), Color(red: 0.10, green: 0.17, blue: 0.33)],
                                   startPoint: .top, endPoint: .bottom))
    }

    static var przepis: some View {
        VStack(alignment: .leading, spacing: 16) {
            RoundedRectangle(cornerRadius: 10)
                .fill(LinearGradient(colors: [Color(red: 0.95, green: 0.78, blue: 0.45), Color(red: 0.78, green: 0.45, blue: 0.22)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Image(systemName: "fork.knife").font(.system(size: 46)).foregroundStyle(.white.opacity(0.8)))
                .frame(height: 170)
            Text("Potato & Cheese Pierogi").font(.system(size: 26, weight: .bold))
            Text("Ingredients · 4 servings · 90 min").font(.system(size: 13)).foregroundStyle(.secondary)
            akapit([560, 540, 590, 420, 560, 380])
        }
        .padding(28)
    }

    static var dokumentacja: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<9, id: \.self) { i in Kreska(szer: [120, 90, 140, 100, 80, 130, 110, 95, 125][i], jasnosc: i == 2 ? 0.5 : 0.2) }
            }
            .padding(20)
            .frame(width: 200, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.white.opacity(0.04))
            VStack(alignment: .leading, spacing: 14) {
                Text("Views and Modifiers").font(.system(size: 24, weight: .bold))
                akapit([480, 520, 440])
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(0..<6, id: \.self) { i in
                        HStack(spacing: 8) {
                            Kreska(szer: [60, 90, 40, 120, 70, 50][i], wys: 7, jasnosc: 0.45)
                            Kreska(szer: [140, 80, 200, 60, 150, 90][i], wys: 7, jasnosc: 0.25)
                        }
                        .padding(.leading, CGFloat([0, 16, 16, 32, 16, 0][i]))
                    }
                }
                .padding(16)
                .frame(width: 520, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.3)))
                akapit([500, 460])
            }
            .padding(26)
        }
    }

    static var notatki: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(["Shopping List", "Weekend Ideas", "Meeting Notes", "Books to Read",
                               "Recipes"].enumerated()), id: \.offset) { i, t in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t).font(.system(size: 13, weight: .semibold))
                        Kreska(szer: 130, wys: 6, jasnosc: 0.2)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(i == 0 ? Color(red: 0.85, green: 0.65, blue: 0.1).opacity(0.55) : .clear))
                }
            }
            .padding(10)
            .frame(width: 230)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.white.opacity(0.04))
            VStack(alignment: .leading, spacing: 14) {
                Text("Shopping List").font(.system(size: 24, weight: .bold))
                ForEach(Array(["Milk", "Rye Bread", "Apples", "Coffee", "Cheese", "Tomatoes"].enumerated()), id: \.offset) { i, t in
                    HStack(spacing: 10) {
                        Image(systemName: i < 2 ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(i < 2 ? Color.orange : Color.secondary)
                        Text(t).font(.system(size: 15)).strikethrough(i < 2).foregroundStyle(i < 2 ? .secondary : .primary)
                    }
                }
            }
            .padding(26)
        }
    }

    static var terminal: some View {
        VStack(alignment: .leading, spacing: 5) {
            Group {
                Text("~ % ").foregroundColor(.green) + Text("cd Projects/website")
                Text("~/Projects/website % ").foregroundColor(.green) + Text("git status")
                Text("On branch main")
                Text("Changes to be committed:")
                Text("    modified:   index.html").foregroundStyle(.red)
                Text("    modified:   style.css").foregroundStyle(.red)
                Text("~/Projects/website % ").foregroundColor(.green) + Text("npm run build")
                Text("✓ built in 1.8s").foregroundStyle(.cyan)
                Text("~/Projects/website % ").foregroundColor(.green) + Text("▌")
            }
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Color(white: 0.88))
        }
        .padding(18)
    }

    static var poczta: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array([("City Library", "Book return reminder"), ("Project Team", "Plan for next week"),
                               ("Emma Clark", "Trip photos"), ("Photo Weekly", "Winter light"),
                               ("Bike Shop", "Your order has shipped")].enumerated()), id: \.offset) { i, m in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(m.0).font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Text(["10:24", "9:02", "Yesterday", "Tue", "Mon"][i]).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Text(m.1).font(.system(size: 12))
                        Kreska(szer: 220, wys: 6, jasnosc: 0.18)
                    }
                    .padding(12)
                    .background(i == 0 ? Color.blue.opacity(0.55) : .clear)
                    Divider().opacity(0.4)
                }
            }
            .frame(width: 330)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.white.opacity(0.03))
            VStack(alignment: .leading, spacing: 14) {
                Text("Book return reminder").font(.system(size: 20, weight: .bold))
                Text("City Library").font(.system(size: 13)).foregroundStyle(.secondary)
                akapit([420, 460, 380, 440, 250])
            }
            .padding(24)
        }
    }

    static var finder: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Favorites").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(Array([("app.dashed", "Applications"), ("menubar.dock.rectangle", "Desktop"), ("doc", "Documents"),
                               ("arrow.down.circle", "Downloads")].enumerated()), id: \.offset) { i, s in
                    Label(s.1, systemImage: s.0).font(.system(size: 13))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(i == 2 ? Color.white.opacity(0.12) : .clear))
                }
            }
            .padding(14)
            .frame(width: 180)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.white.opacity(0.04))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(110), spacing: 14), count: 4), spacing: 18) {
                ForEach(["Invoices", "Projects", "Contracts", "Mountain Photos", "Sketches", "Recipes", "Travel", "Archive"], id: \.self) { n in
                    VStack(spacing: 6) {
                        Image(systemName: "folder.fill").font(.system(size: 52)).foregroundStyle(Color(red: 0.35, green: 0.68, blue: 0.95))
                        Text(n).font(.system(size: 12))
                    }
                }
            }
            .padding(22)
        }
    }

    static var kalendarz: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("December 2026").font(.system(size: 24, weight: .bold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<28, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(i + 1)").font(.system(size: 11)).foregroundStyle(.secondary)
                        if [2, 8, 9, 15, 17, 23].contains(i) {
                            RoundedRectangle(cornerRadius: 3).fill([Color.blue, .orange, .purple][i % 3].opacity(0.7)).frame(height: 12)
                        }
                    }
                    .padding(5)
                    .frame(height: 66, alignment: .topLeading)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.04))
                }
            }
        }
        .padding(20)
    }

    static var wiadomosci: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array([("EC", "Emma Clark"), ("T", "Tom"), ("F", "Family"), ("B", "Book Club")].enumerated()), id: \.offset) { i, r in
                    HStack(spacing: 10) {
                        Circle().fill(LinearGradient(colors: [Color(white: 0.66), Color(white: 0.48)], startPoint: .top, endPoint: .bottom))
                            .overlay(Text(r.0).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white))
                            .frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.1).font(.system(size: 13, weight: .semibold))
                            Kreska(szer: 120, wys: 6, jasnosc: 0.2)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(i == 0 ? Color.blue.opacity(0.6) : .clear))
                }
            }
            .padding(8)
            .frame(width: 250)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.white.opacity(0.04))
            VStack(spacing: 10) {
                dymek("Hey! How was your day?", moj: false)
                dymek("Good, just heading home from work 🙂", moj: true)
                dymek("See you at 6?", moj: false)
            }
            .padding(20)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    static func dymek(_ t: String, moj: Bool) -> some View {
        HStack {
            if moj { Spacer() }
            Text(t).font(.system(size: 14))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 16).fill(moj ? Color.blue : Color.white.opacity(0.16)))
                .foregroundStyle(.white)
            if !moj { Spacer() }
        }
    }

    static func fotka(_ i: Int) -> some View {
        let palety: [[Color]] = [
            [Color(red: 0.98, green: 0.62, blue: 0.30), Color(red: 0.55, green: 0.20, blue: 0.45)],
            [Color(red: 0.35, green: 0.70, blue: 0.95), Color(red: 0.10, green: 0.30, blue: 0.55)],
            [Color(red: 0.50, green: 0.80, blue: 0.45), Color(red: 0.15, green: 0.40, blue: 0.25)],
            [Color(red: 0.95, green: 0.80, blue: 0.50), Color(red: 0.75, green: 0.40, blue: 0.20)],
            [Color(red: 0.70, green: 0.60, blue: 0.95), Color(red: 0.30, green: 0.20, blue: 0.55)],
        ]
        let p = palety[i % palety.count]
        return ZStack(alignment: .bottom) {
            LinearGradient(colors: p, startPoint: .top, endPoint: .bottom)
            Gory().fill(Color.black.opacity(0.28)).frame(height: 40)
        }
    }

    static var zdjecia: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 5), spacing: 3) {
            ForEach(0..<20, id: \.self) { i in fotka(i * 3 + i / 5).frame(height: 110).clipped() }
        }
        .padding(3)
    }

    static var muzyka: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recently Added").font(.system(size: 22, weight: .bold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
                ForEach(0..<8, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        fotka(i + 2).frame(height: 130).clipShape(RoundedRectangle(cornerRadius: 8))
                        Kreska(szer: 100, wys: 7, jasnosc: 0.4)
                        Kreska(szer: 70, wys: 6, jasnosc: 0.2)
                    }
                }
            }
        }
        .padding(24)
    }
}

struct Gory: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.25, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.45, y: r.minY + r.height * 0.6))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.65, y: r.minY + r.height * 0.15))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Okno na biurku: atrapa plus cień, w ramce ekranu.
struct OknoNaBiurku: View {
    let okno: MakietaOkna
    let ramka: CGRect

    var body: some View {
        okno
            .frame(width: ramka.width, height: ramka.height)
            .shadow(color: .black.opacity(okno.aktywne ? 0.5 : 0.35), radius: okno.aktywne ? 30 : 18, y: okno.aktywne ? 14 : 8)
            .position(x: ramka.midX, y: ramka.midY)
    }
}

/// Miniatura okna — taka, jaką Varta zrzuca do kół podglądu i ⌘Tab.
@MainActor
enum Miniaturki {
    private static var pamiec: [String: NSImage] = [:]
    static func dla(_ o: MakietaOkna, rozmiar: CGSize = CGSize(width: 900, height: 600)) -> NSImage {
        let klucz = "\(o.tytul)|\(o.rodzaj)"
        if let i = pamiec[klucz] { return i }
        let i = obraz(o, rozmiar, skala: 1)
        pamiec[klucz] = i
        return i
    }
}
