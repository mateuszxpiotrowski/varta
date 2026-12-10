import SwiftUI
import UniformTypeIdentifiers

/// Ustawienia koła: włączenie, sposób wywołania, rozmiary i lista pozycji.
struct WheelDetail: View {
    @EnvironmentObject private var wheel: FinderWheel
    @State private var editing: WheelAction?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                Toggle("Włącz koło menu", isOn: Binding(
                    get: { wheel.isEnabled },
                    set: { wheel.setEnabled($0) }
                ))
                .toggleStyle(.switch)

                if wheel.isEnabled && !wheel.isTrusted {
                    PermissionNotice(openSettings: wheel.openAccessibilitySettings)
                }

                WheelGestureSettings(layout: wheel.layout) { wheel.update(layout: $0) }
                WheelActionList(layout: wheel.layout, edit: { editing = $0 }) { wheel.update(layout: $0) }

                if wheel.isEnabled {
                    diagnostics
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $editing) { action in
            WheelActionEditor(action: action) { changed in
                var layout = wheel.layout
                if let index = layout.actions.firstIndex(where: { $0.id == changed.id }) {
                    layout.actions[index] = changed
                    wheel.update(layout: layout)
                }
                editing = nil
            } cancel: {
                editing = nil
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Koło menu w Finderze").font(.title2.weight(.semibold))
            Text(Self.intro)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Dane do szukania usterek — schowane, bo na co dzień nic nie mówią.
    private var diagnostics: some View {
        DisclosureGroup("Szczegóły techniczne") {
            VStack(alignment: .leading, spacing: 2) {
                Text("Zauważone przytrzymania: \(wheel.seenPresses)")
                Text("Ostatnio: \(wheel.lastNote)")
                Text("Pełny zapis: ~/Library/Application Support/\(Kursory.nazwaKatalogu)/wheel.log")
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private static let intro = """
        Wywołaj koło nad pulpitem albo w oknie folderu, przesuń wskaźnik na pozycję i puść przycisk. \
        Puszczenie w środku anuluje. Pozycje mogą zależeć od tego, czy wskazujesz plik, czy puste miejsce.
        """
}

/// Komunikat o brakującej zgodzie — teksty trzymamy osobno, żeby widok został prosty.
private struct PermissionNotice: View {
    let openSettings: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label("Brakuje zgody na Dostępność", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(Self.why)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.stale)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Otwórz Ustawienia systemowe…", action: openSettings)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
        .frame(maxWidth: 480)
    }

    private static let why = """
        Bez niej aplikacja nie widzi przycisku poza własnym oknem. Dodaj Kursory do listy \
        i zostaw aplikację uruchomioną — złapie zgodę sama, bez restartu.
        """
    private static let stale = """
        Jeśli Kursory są już zaznaczone, a ostrzeżenie nie znika, zgodę dostała poprzednia wersja: \
        system wiąże ją z podpisem aplikacji. Usuń wpis przyciskiem „−” i dodaj ponownie.
        """
}

/// Sposób wywołania i czasy.
private struct WheelGestureSettings: View {
    let layout: WheelLayout
    let save: (WheelLayout) -> Void

    @State private var hold: Double = 0.4
    @State private var radius: Double = 132

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wywołanie").font(.headline)

            Picker("Otwieraj koło", selection: Binding(
                get: { layout.trigger },
                set: { var copy = layout; copy.trigger = $0; save(copy) }
            )) {
                ForEach(WheelLayout.Trigger.allCases, id: \.self) { trigger in
                    Text(trigger.label).tag(trigger)
                }
            }
            .pickerStyle(.radioGroup)

            if layout.trigger == .holdLeft {
                slider(title: "Czas przytrzymania: \(String(format: "%.1f", hold)) s",
                       value: $hold, range: 0.2...1.2, step: 0.1) {
                    var copy = layout; copy.holdDelay = hold; save(copy)
                }
            }
            slider(title: "Rozmiar koła: \(Int(radius)) pt",
                   value: $radius, range: 90...180, step: 2) {
                var copy = layout; copy.radius = radius; save(copy)
            }
        }
        .task(id: layout.holdDelay) { hold = layout.holdDelay }
        .task(id: layout.radius) { radius = layout.radius }
    }

    private func slider(title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, done: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout).monospacedDigit()
            Slider(value: value, in: range, step: step) { editing in
                if !editing { done() }
            }
            .frame(maxWidth: 300)
        }
    }
}

/// Lista pozycji koła z kolejnością, zakresem i usuwaniem.
private struct WheelActionList: View {
    let layout: WheelLayout
    let edit: (WheelAction) -> Void
    let save: (WheelLayout) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Pozycje koła").font(.headline)
                Spacer()
                Menu("Dodaj pozycję") {
                    ForEach(WheelAction.catalogue) { action in
                        Button(action.title) { add(action) }
                    }
                }
                .frame(width: 150)
                Button("Przywróć domyślne") {
                    var copy = layout
                    copy.actions = WheelAction.standard
                    save(copy)
                }
            }

            ForEach(Array(layout.actions.enumerated()), id: \.element.id) { index, action in
                row(action, at: index)
                Divider()
            }
            Text("Koło pokazuje tylko pozycje pasujące do miejsca, nad którym je otworzysz.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func row(_ action: WheelAction, at index: Int) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { action.enabled },
                set: { change(index) { $0.enabled = $1 } ($0) }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)

            Image(systemName: action.symbol).frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(action.title)
                if case .shell(let command) = action.kind {
                    Text(command).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                }
            }

            Spacer()

            Picker("", selection: Binding(
                get: { action.scope },
                set: { scope in
                    var copy = layout
                    copy.actions[index].scope = scope
                    save(copy)
                }
            )) {
                ForEach(WheelAction.Scope.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .frame(width: 170)

            Button { edit(action) } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless)
                .help("Zmień nazwę, ikonę albo polecenie")
            Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless).disabled(index == 0)
            Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.borderless).disabled(index == layout.actions.count - 1)
            Button { remove(index) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
        }
    }

    private func change(_ index: Int, _ apply: @escaping (inout WheelAction, Bool) -> Void) -> (Bool) -> Void {
        { value in
            var copy = layout
            apply(&copy.actions[index], value)
            save(copy)
        }
    }

    private func add(_ action: WheelAction) {
        var copy = layout
        var fresh = action
        fresh.id = UUID()
        copy.actions.append(fresh)
        save(copy)
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard layout.actions.indices.contains(target) else { return }
        var copy = layout
        copy.actions.swapAt(index, target)
        save(copy)
    }

    private func remove(_ index: Int) {
        var copy = layout
        copy.actions.remove(at: index)
        save(copy)
    }
}

/// Okienko zmiany pojedynczej pozycji.
private struct WheelActionEditor: View {
    @State var action: WheelAction
    let save: (WheelAction) -> Void
    let cancel: () -> Void

    @State private var command = ""
    @State private var application = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pozycja koła").font(.headline)

            Form {
                TextField("Nazwa", text: $action.title)
                TextField("Ikona (np. folder, star, trash)", text: $action.symbol)
                Picker("Pokazuj", selection: $action.scope) {
                    ForEach(WheelAction.Scope.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if case .shell = action.kind {
                    TextField("Polecenie", text: $command)
                    Text("%f to wskazany plik lub folder, %d to folder, w którym otwarto koło.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if case .openWith = action.kind {
                    HStack {
                        TextField("Aplikacja", text: $application)
                        Button("Wybierz…") { pickApplication() }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 420)

            HStack {
                Spacer()
                Button("Anuluj", action: cancel)
                Button("Zapisz") {
                    if case .shell = action.kind { action.kind = .shell(command) }
                    if case .openWith = action.kind { action.kind = .openWith(application) }
                    save(action)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .onAppear {
            if case .shell(let value) = action.kind { command = value }
            if case .openWith(let value) = action.kind { application = value }
        }
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url { application = url.path }
    }
}
