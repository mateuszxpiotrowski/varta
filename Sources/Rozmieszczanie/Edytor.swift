import SwiftUI
import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

// MARK: - Rozmieszczanie okien: edytor w ustawieniach

struct RozmieszczanieForm: View {
    @ObservedObject private var model = Rozmieszczanie.shared
    @State private var edytowany: WlasnyUklad?
    @State private var nowy = false
    @State private var komunikat: String?
    @State private var potwierdzUsuniecie = false

    var body: some View {
        Form {
            Section {
                Toggle("Skróty do rozmieszczania okien", isOn: $model.wlaczone)
                if !AXIsProcessTrusted() {
                    HStack {
                        Label("Bez zgody na Dostępność Varta nie może przestawiać okien innych aplikacji.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Otwórz Ustawienia systemowe…") { openSettings(AXMenuMirror.accessibilityPane) }
                    }
                }
                HStack {
                    Text("Odstęp między oknami")
                    Slider(value: $model.odstep, in: 0...40, step: 2)
                    Text("\(Int(model.odstep)) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                Toggle("Kolejne naciśnięcie zmienia rozmiar połów i ćwiartek (½ → ⅔ → ⅓)", isOn: $model.cykl)
                Toggle("Polecenia rozmieszczania także w menu aplikacji na pasku", isOn: $model.wMenuPaska)
            } header: {
                Text("Rozmieszczanie okien")
            } footer: {
                Text("Skróty działają na aktywne okno aktywnej aplikacji. Okna na pełnym ekranie zostają bez zmian.")
            }

            Section("Zestaw skrótów") {
                HStack(spacing: 10) {
                    Button("Zestaw Varty") { model.uzyjZestawu(Rozmieszczanie.zestawVarta) }
                        .help("Główne ⌥⌘← i ⌥⌘→ przechodzą po podziałach strony ekranu, reszta na ⌃⌥")
                    Button("Jak w Spectacle (⌥⌘)") { model.uzyjZestawu(Rozmieszczanie.zestawSpectacle) }
                        .help("Domyślne skróty Spectacle")
                    Spacer()
                    Button("Usuń wszystkie skróty…", role: .destructive) { potwierdzUsuniecie = true }
                }
            }

            ForEach(Uklady.grupy, id: \.self) { grupa in
                Section(grupa) {
                    ForEach(Uklady.wbudowane.filter { $0.grupa == grupa }) { a in
                        WierszAkcji(id: a.id, nazwa: a.nazwa) {
                            if let p = a.kroki.first { MiniaturaUkladu(prostokat: p) } else {
                                Image(systemName: a.symbol).frame(width: 34, height: 22)
                            }
                        }
                    }
                }
            }

            Section {
                if model.wlasne.isEmpty {
                    Text("Brak własnych układów. Dodaj układ i narysuj go na siatce — dowolny prostokąt ekranu, z własnym skrótem.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.wlasne) { u in
                    WierszAkcji(id: u.id.uuidString, nazwa: u.nazwa,
                                opis: u.kroki.count > 1 ? "\(u.kroki.count) kroki cyklu" : nil) {
                        MiniaturaUkladu(prostokat: u.kroki.first ?? .init(0, 0, 1, 1))
                    } dodatki: {
                        Button { nowy = false; edytowany = u } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless).help("Edytuj układ")
                        Button { model.usunUklad(u.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help("Usuń układ")
                    }
                }
                HStack {
                    Button {
                        nowy = true
                        edytowany = WlasnyUklad(nazwa: "Mój układ \(model.wlasne.count + 1)",
                                                kroki: [.init(0.25, 0, 0.5, 1)])
                    } label: { Label("Dodaj układ…", systemImage: "plus") }
                    Spacer()
                    Button("Wczytaj z pliku…", action: importuj)
                    Button("Zapisz do pliku…", action: eksportuj).disabled(model.wlasne.isEmpty)
                }
            } header: {
                Text("Własne układy")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $edytowany) { u in
            EdytorUkladu(uklad: u, nowy: nowy) { zapisany in
                if let i = model.wlasne.firstIndex(where: { $0.id == zapisany.id }) {
                    model.wlasne[i] = zapisany
                } else {
                    model.dodajUklad(zapisany)
                }
            }
        }
        .confirmationDialog("Usunąć wszystkie skróty rozmieszczania?", isPresented: $potwierdzUsuniecie) {
            Button("Usuń wszystkie skróty", role: .destructive) { model.wyczyscWbudowane() }
            Button("Zostaw skróty", role: .cancel) {}
        } message: {
            Text("Przywrócisz je, wybierając zestaw Varty albo Spectacle. Własne układy zostają.")
        }
        .alert("Układy okien", isPresented: Binding(get: { komunikat != nil }, set: { if !$0 { komunikat = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(komunikat ?? "")
        }
        .onDisappear { Nagrywarka.shared.zatrzymaj() }
    }

    private func eksportuj() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "Układy okien.json"
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url, let d = model.eksport() else { return }
        do { try d.write(to: url) } catch { komunikat = "Nie udało się zapisać pliku: \(error.localizedDescription)" }
    }

    private func importuj() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url, let d = try? Data(contentsOf: url) else { return }
        let n = model.importuj(d)
        komunikat = n > 0 ? "Wczytano układy: \(n)." : "Ten plik nie zawiera układów okien Varty. Wybierz plik zapisany przyciskiem „Zapisz do pliku…”."
    }
}

/// Wiersz akcji: podgląd, nazwa, ostrzeżenia o konflikcie i pole skrótu.
struct WierszAkcji<Ikona: View, Dodatki: View>: View {
    let id: String
    let nazwa: String
    var opis: String? = nil
    @ViewBuilder var ikona: () -> Ikona
    @ViewBuilder var dodatki: () -> Dodatki
    @ObservedObject private var model = Rozmieszczanie.shared

    var body: some View {
        HStack(spacing: 10) {
            ikona().foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(nazwa)
                if let opis { Text(opis).font(.caption).foregroundStyle(.secondary) }
                if let k = model.konflikt(id) {
                    Text("Ten skrót ma już „\(k)”. Tutaj nie zadziała — wybierz inny.")
                        .font(.caption).foregroundStyle(.orange)
                } else if model.odrzucone.contains(id) {
                    Text("Skrót zajęty przez inną aplikację — wybierz inny.")
                        .font(.caption).foregroundStyle(.red)
                }
            }
            Spacer()
            dodatki()
            PoleSkrotu(id: id)
        }
    }
}

extension WierszAkcji where Dodatki == EmptyView {
    init(id: String, nazwa: String, opis: String? = nil, @ViewBuilder ikona: @escaping () -> Ikona) {
        self.init(id: id, nazwa: nazwa, opis: opis, ikona: ikona, dodatki: { EmptyView() })
    }
}

/// Mały ekran z zaznaczonym obszarem okna.
struct MiniaturaUkladu: View {
    let prostokat: Prostokat
    var szerokosc: CGFloat = 34
    var wysokosc: CGFloat = 22

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1)
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.accentColor.opacity(0.85))
                .frame(width: max(2, CGFloat(prostokat.w) * (szerokosc - 4)),
                       height: max(2, CGFloat(prostokat.h) * (wysokosc - 4)))
                .offset(x: 2 + CGFloat(prostokat.x) * (szerokosc - 4), y: 2 + CGFloat(prostokat.y) * (wysokosc - 4))
        }
        .frame(width: szerokosc, height: wysokosc)
    }
}

// MARK: Nagrywanie skrótu

/// Naraz nagrywa się jeden skrót. Na czas nagrywania globalne skróty Varty są
/// wstrzymane — inaczej naciśnięcie zajętej kombinacji wykonałoby jej akcję.
///
/// Nagrywanie kończy się też samo, gdy okno przestaje przyjmować klawisze: zamknięte
/// Ustawienia, przejście do innej aplikacji, inne okno na wierzchu. Klawisze widać tylko
/// w oknie Varty, więc nagrywanie nie miałoby jak się skończyć, a wstrzymane zostawały
/// skrót menu Start, ⌘Spacja i układy okien — aż do powrotu do tego pola.
final class Nagrywarka: ObservableObject {
    static let shared = Nagrywarka()
    @Published private(set) var aktywne: String?
    private var monitor: Any?
    private var obserwatory: [NSObjectProtocol] = []

    func zacznij(_ id: String) {
        zatrzymaj()
        aktywne = id
        SkrotyGlobalne.shared.wstrzymaj()
        let nc = NotificationCenter.default
        let koniec: (Notification) -> Void = { [weak self] _ in self?.zatrzymaj() }
        obserwatory.append(nc.addObserver(forName: NSApplication.didResignActiveNotification,
                                          object: nil, queue: .main, using: koniec))
        if let okno = NSApp.keyWindow {
            // Utrata klawiatury obejmuje też zamknięcie okna.
            obserwatory.append(nc.addObserver(forName: NSWindow.didResignKeyNotification,
                                              object: okno, queue: .main, using: koniec))
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let id = self.aktywne else { return e }
            let bezModyfikatorow = e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            if e.keyCode == UInt16(kVK_Escape) && bezModyfikatorow {
                self.zatrzymaj()
            } else if (e.keyCode == UInt16(kVK_Delete) || e.keyCode == UInt16(kVK_ForwardDelete)) && bezModyfikatorow {
                Rozmieszczanie.shared.skroty[id] = nil
                self.zatrzymaj()
            } else if let s = Skrot(zdarzenie: e) {
                Rozmieszczanie.shared.skroty[id] = s
                self.zatrzymaj()
            } else {
                NSSound.beep()          // sama litera bez ⌃/⌥/⌘ — za łatwo nacisnąć ją przy pisaniu
            }
            return nil
        }
    }

    func zatrzymaj() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        obserwatory.forEach { NotificationCenter.default.removeObserver($0) }
        obserwatory = []
        if aktywne != nil { aktywne = nil }
        SkrotyGlobalne.shared.wznow()
    }
}

struct PoleSkrotu: View {
    let id: String
    @ObservedObject private var model = Rozmieszczanie.shared
    @ObservedObject private var nagrywarka = Nagrywarka.shared

    private var nagrywa: Bool { nagrywarka.aktywne == id }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                nagrywa ? nagrywarka.zatrzymaj() : nagrywarka.zacznij(id)
            } label: {
                Text(nagrywa ? "Naciśnij skrót…" : (model.skroty[id]?.etykieta ?? "Brak"))
                    .font(.system(size: 12, weight: model.skroty[id] == nil ? .regular : .semibold))
                    .foregroundStyle(nagrywa ? Color.accentColor : (model.skroty[id] == nil ? .secondary : .primary))
                    .frame(minWidth: 104)
            }
            .help(nagrywa ? "Esc — anuluj, ⌫ — usuń skrót" : "Kliknij i naciśnij nowy skrót")
            Button {
                model.skroty[id] = nil
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Usuń skrót")
            .opacity(model.skroty[id] == nil || nagrywa ? 0 : 1)
            .disabled(model.skroty[id] == nil || nagrywa)
        }
    }
}

// MARK: Edytor własnego układu

struct EdytorUkladu: View {
    @State var uklad: WlasnyUklad
    let nowy: Bool
    let zapisz: (WlasnyUklad) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model = Rozmieszczanie.shared
    @State private var krok = 0

    private var proporcje: CGFloat {
        let f = NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 16, height: 10)
        return f.width / max(1, f.height)
    }

    /// Układ ma zawsze co najmniej jeden krok — pilnują tego `importuj` i wczytanie
    /// ustawień (`Geometria.krokiZPliku`); pusty dawałby tu indeks -1.
    private var biezacy: Binding<Prostokat> {
        Binding(get: { uklad.kroki[min(krok, uklad.kroki.count - 1)] },
                set: { uklad.kroki[min(krok, uklad.kroki.count - 1)] = $0.poprawiony })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Nazwa układu", text: $uklad.nazwa)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                Menu("Zacznij od…") {
                    ForEach(Uklady.wbudowane.filter { !$0.kroki.isEmpty }) { a in
                        Button(a.nazwa) { uklad.kroki = a.kroki; krok = 0 }
                    }
                }
                .fixedSize()
            }

            HStack(spacing: 16) {
                Stepper("Kolumny: \(model.kolumny)", value: $model.kolumny, in: 1...24)
                Stepper("Wiersze: \(model.wiersze)", value: $model.wiersze, in: 1...24)
                Spacer()
                Text("Przeciągnij po siatce, żeby zaznaczyć miejsce okna")
                    .font(.caption).foregroundStyle(.secondary)
            }

            PlotnoUkladu(prostokat: biezacy, kolumny: model.kolumny, wiersze: model.wiersze,
                         inne: uklad.kroki.enumerated().filter { $0.offset != krok }.map(\.element),
                         odstep: model.odstep)
                .aspectRatio(proporcje, contentMode: .fit)
                .frame(maxWidth: .infinity)

            HStack(spacing: 12) {
                PoleProcentow(tytul: "Od lewej", wartosc: biezacy.x)
                PoleProcentow(tytul: "Od góry", wartosc: biezacy.y)
                PoleProcentow(tytul: "Szerokość", wartosc: biezacy.w)
                PoleProcentow(tytul: "Wysokość", wartosc: biezacy.h)
            }

            HStack(spacing: 8) {
                Text("Kroki cyklu")
                Picker("", selection: $krok) {
                    ForEach(uklad.kroki.indices, id: \.self) { Text("\($0 + 1)").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: CGFloat(uklad.kroki.count) * 44)
                Button {
                    uklad.kroki.insert(uklad.kroki[krok], at: krok + 1)
                    krok += 1
                } label: { Image(systemName: "plus") }
                .help("Dodaj krok — kolejne naciśnięcie skrótu przejdzie do niego")
                .disabled(uklad.kroki.count >= Geometria.maksKrokow)
                Button {
                    uklad.kroki.remove(at: krok)
                    krok = max(0, krok - 1)
                } label: { Image(systemName: "minus") }
                .help("Usuń ten krok")
                .disabled(uklad.kroki.count <= 1)
                Spacer()
            }
            Text("Jeden krok to zwykły układ. Przy kilku każde kolejne naciśnięcie skrótu przechodzi do następnego kroku, tak jak ½ → ⅔ → ⅓ w połowach ekranu.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            HStack {
                Text("Skrót")
                PoleSkrotu(id: uklad.id.uuidString)
                if let k = model.konflikt(uklad.id.uuidString) {
                    Text("Ten sam skrót co „\(k)”").font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                Button("Anuluj", role: .cancel) {
                    Nagrywarka.shared.zatrzymaj()
                    // Skrót nagrany dla układu, którego nie zapisano, nie może zostać.
                    if nowy { model.skroty[uklad.id.uuidString] = nil }
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Zapisz") {
                    Nagrywarka.shared.zatrzymaj()
                    var u = uklad
                    u.nazwa = u.nazwa.trimmingCharacters(in: .whitespaces)
                    u.kroki = u.kroki.map(\.poprawiony)
                    zapisz(u)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(uklad.nazwa.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 680)
    }
}

/// Pole liczbowe w procentach obszaru ekranu — do dokładnych wartości, których
/// siatka nie trafia (np. 37,5%).
struct PoleProcentow: View {
    let tytul: String
    @Binding var wartosc: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tytul).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                TextField("", value: Binding(get: { (wartosc * 1000).rounded() / 10 },
                                             set: { wartosc = $0 / 100 }),
                          format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                Text("%").foregroundStyle(.secondary)
            }
        }
    }
}

/// Ekran z siatką: przeciągnięcie zaznacza komórki, które zajmie okno. Poprzednie
/// i następne kroki cyklu widać blado w tle.
struct PlotnoUkladu: View {
    @Binding var prostokat: Prostokat
    let kolumny: Int
    let wiersze: Int
    let inne: [Prostokat]
    let odstep: Double

    var body: some View {
        GeometryReader { g in
            let s = g.size
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
                Path { p in
                    for c in 1..<max(1, kolumny) {
                        let x = s.width * CGFloat(c) / CGFloat(kolumny)
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: s.height))
                    }
                    for w in 1..<max(1, wiersze) {
                        let y = s.height * CGFloat(w) / CGFloat(wiersze)
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: s.width, y: y))
                    }
                }
                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)

                ForEach(Array(inne.enumerated()), id: \.offset) { _, r in
                    okno(r, s).fill(Color.primary.opacity(0.08))
                }
                okno(prostokat, s).fill(Color.accentColor.opacity(0.35))
                okno(prostokat, s).stroke(Color.accentColor, lineWidth: 2)
                Text("\(Int((prostokat.w * 100).rounded()))% × \(Int((prostokat.h * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
                    .position(x: CGFloat(prostokat.x + prostokat.w / 2) * s.width,
                              y: CGFloat(prostokat.y + prostokat.h / 2) * s.height)
            }
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                prostokat = zaznaczenie(od: v.startLocation, do: v.location, s)
            })
        }
    }

    /// Prostokąt okna na płótnie — z odstępem przeskalowanym tak jak na ekranie.
    private func okno(_ r: Prostokat, _ s: CGSize) -> Path {
        let ekran = NSScreen.screens.first?.visibleFrame.size ?? s
        let skala = s.width / max(1, ekran.width)
        let ramka = Geometria.ramka(r, w: CGRect(origin: .zero, size: s), odstep: CGFloat(odstep) * skala)
        return Path(roundedRect: ramka.insetBy(dx: 1, dy: 1), cornerRadius: 5)
    }

    private func zaznaczenie(od a: CGPoint, do b: CGPoint, _ s: CGSize) -> Prostokat {
        func komorka(_ p: CGPoint) -> (Int, Int) {
            let c = min(kolumny - 1, max(0, Int(p.x / s.width * CGFloat(kolumny))))
            let w = min(wiersze - 1, max(0, Int(p.y / s.height * CGFloat(wiersze))))
            return (c, w)
        }
        let (c1, w1) = komorka(a), (c2, w2) = komorka(b)
        let k = Double(kolumny), r = Double(wiersze)
        return Prostokat(Double(min(c1, c2)) / k, Double(min(w1, w2)) / r,
                         Double(abs(c2 - c1) + 1) / k, Double(abs(w2 - w1) + 1) / r)
    }
}
