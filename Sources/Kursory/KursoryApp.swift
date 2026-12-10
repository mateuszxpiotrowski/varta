import SwiftUI
import UniformTypeIdentifiers

/// Co jest wybrane na liście: ustawienia paska, cały zestaw kursorów, pojedynczy kursor
/// albo koło menu. Jedna lista dla całej aplikacji — wcześniej pasek miał osobną zakładkę
/// z formularzem i okno wyglądało jak dwie aplikacje w jednym.
enum Panel: Hashable {
    case pasek, menuStart, okna, system, zgody
    case set(String)
    case cursor(String)
    case wheel

    var dotyczyKursorow: Bool {
        switch self {
        case .set, .cursor: return true
        default: return false
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: CursorStore
    @EnvironmentObject private var wheel: FinderWheel
    @State private var selection: Panel? = .pasek
    @State private var confirmReset = false
    @State private var globalSize = CursorStore.defaultSize

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Varta") {
                    Label("Pasek", systemImage: "rectangle.bottomthird.inset.filled").tag(Panel.pasek)
                    Label("Menu Start", systemImage: "square.grid.3x3").tag(Panel.menuStart)
                    Label("Rozmieszczanie okien", systemImage: "rectangle.split.2x1").tag(Panel.okna)
                    Label("System", systemImage: "gearshape").tag(Panel.system)
                    Label("Zgody", systemImage: "lock.shield").tag(Panel.zgody)
                }
                Section("Zestawy kursorów") {
                    ForEach(CursorSet.all) { set in
                        SetRow(set: set).tag(Panel.set(set.id))
                    }
                }
                Section("Narzędzia") {
                    WheelRow().tag(Panel.wheel)
                }
                Section("Pojedyncze kursory") {
                    ForEach(SystemCursor.all) { cursor in
                        CursorRow(cursor: cursor).tag(Panel.cursor(cursor.id))
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 270)
            .safeAreaInset(edge: .bottom) { footer }
        } detail: {
            switch selection {
            case .pasek: PasekForm()
            case .menuStart: MenuStartForm()
            case .okna: RozmieszczanieForm()
            case .system: SystemForm()
            case .zgody: ZgodyForm()
            case .set(let id):
                if let set = CursorSet.named(id) { SetDetail(set: set) }
            case .cursor(let id):
                if let cursor = SystemCursor.all.first(where: { $0.id == id }) { CursorDetail(cursor: cursor) }
            case .wheel:
                WheelDetail()
            case nil:
                Text("Wybierz pozycję z listy").foregroundStyle(.secondary)
            }
        }
        // Wiersz zamiast `.toolbar`: po scaleniu ten widok mieszka w zakładce zwykłego
        // okna, które nie ma `NSToolbar` — pozycje paska narzędzi po prostu by zniknęły,
        // a z nimi wczytywanie i zapisywanie zestawów.
        // Tylko przy kursorach: przy ustawieniach paska te przyciski nic by nie znaczyły.
        .safeAreaInset(edge: .top) {
            if selection?.dotyczyKursorow == true { pasekNarzedzi }
        }
        // Inne miejsca aplikacji (np. menu na pasku) otwierają ustawienia od razu na
        // konkretnej zakładce.
        .onReceive(NawigacjaUstawien.shared.$zadany.compactMap { $0 }) { p in
            selection = p
            DispatchQueue.main.async { NawigacjaUstawien.shared.zadany = nil }
        }
        .confirmationDialog("Przywrócić wszystkie kursory systemowe?", isPresented: $confirmReset) {
            Button("Przywróć wszystkie", role: .destructive) { store.resetAll() }
        } message: {
            Text("Wrócą kursory macOS. Twoje pliki na dysku zostaną — Varta przestanie ich używać.")
        }
        // Tytuł mówi, co się nie udało, treść — dlaczego i co zrobić.
        .alert(store.errorMessage?.tytul ?? "", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage?.tresc ?? "")
        }
        .alert("Koło menu", isPresented: Binding(
            get: { wheel.message != nil },
            set: { if !$0 { wheel.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(wheel.message ?? "")
        }
    }

    private static func open(types: [String]) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types.compactMap { UTType(filenameExtension: $0) }
        panel.allowsOtherFileTypes = true
        panel.allowsMultipleSelection = false
        panel.message = "Wybierz plik zestawu"
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func save() -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Moje kursory.kursory"
        panel.allowedContentTypes = [UTType(filenameExtension: "kursory")].compactMap { $0 }
        panel.allowsOtherFileTypes = true
        panel.message = "Zapisz zestaw, żeby przenieść go na inny komputer"
        return panel.runModal() == .OK ? panel.url : nil
    }

    private var pasekNarzedzi: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Wczytaj zestaw…") {
                    if let url = Self.open(types: ["kursory", "json"]) { store.importPack(from: url) }
                }
                Button("Wczytaj cape z Mousecape…") {
                    if let url = Self.open(types: ["cape"]) { store.importCape(url: url) }
                }
                Divider()
                Button("Zapisz zestaw do pliku…") {
                    if let url = Self.save() {
                        store.exportPack(to: url, name: url.deletingPathExtension().lastPathComponent)
                    }
                }
                .disabled(store.config.assignments.isEmpty)
            } label: {
                Label("Pliki zestawów", systemImage: "square.and.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Wczytaj zestaw z pliku, wczytaj cape z Mousecape albo zapisz swój zestaw")

            Spacer()

            Button { store.applyAll() } label: { Label("Nałóż ponownie", systemImage: "arrow.clockwise") }
                .help("Ponownie nałóż wszystkie ustawione kursory")
                .disabled(store.config.assignments.isEmpty)
            Button { confirmReset = true } label: { Label("Przywróć systemowe", systemImage: "arrow.uturn.backward") }
                .help("Przywróć wszystkie domyślne kursory macOS")
                .disabled(store.config.assignments.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            if !store.config.assignments.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Rozmiar wszystkich: \(Int(globalSize)) pt")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    Slider(value: $globalSize, in: CursorStore.sizeRange, step: 1) { editing in
                        if !editing { store.setSizeEverywhere(globalSize) }
                    }
                }
                .task(id: store.config.assignments.count) { globalSize = store.commonSize }
            }
            if !store.status.isEmpty {
                Text(store.status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding([.horizontal, .bottom], 12)
        .background(.bar)
    }
}

struct SetRow: View {
    @EnvironmentObject private var store: CursorStore
    let set: CursorSet

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let preview = set.cursors.first, let asset = BuiltInLibrary.asset(preview.id) {
                    FrameImage(image: asset.frames[0])
                }
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(set.name)
                Text(store.isApplied(set) ? "Nałożony" : set.subtitle)
                    .font(.caption)
                    .foregroundStyle(store.isApplied(set) ? Color.accentColor : .secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct CursorRow: View {
    @EnvironmentObject private var store: CursorStore
    let cursor: SystemCursor

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let asset = store.assets[cursor.id] {
                    FrameImage(image: asset.frames[0])
                } else {
                    Image(systemName: cursor.symbol).foregroundStyle(.secondary)
                }
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(cursor.name)
                Text(store.config.assignments[cursor.id]?.originalName ?? "Systemowy")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 2)
    }
}

struct CursorDetail: View {
    @EnvironmentObject private var store: CursorStore
    let cursor: SystemCursor
    @State private var size = CursorStore.defaultSize
    @State private var dropTargeted = false

    private var asset: CursorAsset? { store.assets[cursor.id] }
    private var assignment: CursorAssignment? { store.config.assignments[cursor.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(cursor.name).font(.title2.weight(.semibold))
                    Text(cursor.id).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }

                HStack(alignment: .top, spacing: 24) {
                    PreviewBox(asset: asset, hotspot: store.hotspot(for: cursor.id), symbol: cursor.symbol,
                               highlighted: dropTargeted) { point in
                        store.setHotspot(point, for: cursor.id)
                    }
                    .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                        guard let provider = providers.first else { return false }
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in
                            guard let url else { return }
                            Task { @MainActor in store.assign(fileAt: url, to: [cursor.id]) }
                        }
                        return true
                    }

                    controls
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Z zestawów").font(.headline)
                    BuiltInGallery(items: CursorSet.all.compactMap { set in
                        set.cursor(for: cursor.id).map { GalleryItem(cursor: $0, caption: set.name) }
                    }, selected: assignment?.builtIn) { store.assign(builtIn: $0, to: [cursor.id]) }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Pojedyncze wzory").font(.headline)
                    BuiltInGallery(items: BuiltInCursor.palette.map { GalleryItem(cursor: $0, caption: $0.name) },
                                   selected: assignment?.builtIn) { store.assign(builtIn: $0, to: [cursor.id]) }
                }

                Text("Obsługiwane pliki: .cur i .ani (Windows), .ico, PNG, GIF (animowany), JPEG, WebP, HEIC, SVG, PDF. Możesz też przeciągnąć plik na podgląd.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: cursor.id) { size = assignment?.size ?? CursorStore.defaultSize }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Wybierz plik…") {
                    if let url = Self.pickFile() { store.assign(fileAt: url, to: [cursor.id]) }
                }
                .keyboardShortcut("o")
                .buttonStyle(.borderedProminent)

                Button("Przywróć systemowy") { store.remove(cursor.id) }
                    .disabled(assignment == nil)
            }

            if let asset, let assignment {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text(assignment.builtIn == nil ? "Plik" : "Wzór").foregroundStyle(.secondary)
                        Text(assignment.originalName).lineLimit(1).truncationMode(.middle)
                    }
                    GridRow {
                        Text("Obraz").foregroundStyle(.secondary)
                        Text(describe(asset))
                    }
                    if let hotspot = store.hotspot(for: cursor.id) {
                        GridRow {
                            Text("Punkt aktywny").foregroundStyle(.secondary)
                            HStack {
                                Text("\(Int(hotspot.x * asset.pixelSize.width)), \(Int(hotspot.y * asset.pixelSize.height)) px")
                                    .monospacedDigit()
                                if assignment.hotspot != nil {
                                    Button(assignment.builtIn == nil ? "Z pliku" : "Z wzoru") {
                                        store.setHotspot(nil, for: cursor.id)
                                    }
                                        .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Rozmiar: \(Int(size)) pt").monospacedDigit()
                    Slider(value: $size, in: CursorStore.sizeRange, step: 1) { editing in
                        if !editing { store.setSize(size, for: cursor.id) }
                    }
                    .frame(maxWidth: 280)
                }

                Text("Kliknij w podglądzie, aby ustawić punkt aktywny (miejsce, które „klika”).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Użyj dla wszystkich kursorów") { store.useEverywhere(from: cursor.id) }
            }
        }
        .frame(maxWidth: 340, alignment: .leading)
    }

    private func describe(_ asset: CursorAsset) -> String {
        let pixels = "\(Int(asset.pixelSize.width))×\(Int(asset.pixelSize.height)) px"
        guard asset.isAnimated else { return pixels }
        return pixels + ", \(asset.frames.count) klatek, \(Int(asset.frameDuration * 1000)) ms"
    }

    private static func pickFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = CursorDecoder.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.message = "Wybierz plik kursora lub obraz"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

struct WheelRow: View {
    @EnvironmentObject private var wheel: FinderWheel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.circle")
                .foregroundStyle(wheel.isEnabled ? Color.accentColor : .secondary)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("Koło menu w Finderze")
                Text(wheel.isEnabled ? (wheel.isTrusted ? "Włączone" : "Czeka na zgodę") : "Wyłączone")
                    .font(.caption)
                    .foregroundStyle(wheel.isEnabled && !wheel.isTrusted ? Color.orange
                                     : (wheel.isEnabled ? Color.accentColor : .secondary))
            }
        }
        .padding(.vertical, 2)
    }
}

struct SetDetail: View {
    @EnvironmentObject private var store: CursorStore
    let set: CursorSet
    @State private var size = CursorStore.defaultSize

    private var isApplied: Bool { store.isApplied(set) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(set.name).font(.title2.weight(.semibold))
                    Text(set.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Button(isApplied ? "Nałóż ponownie" : "Nałóż zestaw") { store.apply(set: set) }
                        .buttonStyle(.borderedProminent)
                    if isApplied {
                        Label("Zestaw jest nałożony", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                }

                if isApplied {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Rozmiar wszystkich kursorów: \(Int(size)) pt").monospacedDigit()
                        Slider(value: $size, in: CursorStore.sizeRange, step: 1) { editing in
                            if !editing { store.setSize(size, for: set) }
                        }
                        .frame(maxWidth: 280)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Co dostanie każdy kursor").font(.headline)
                    BuiltInGallery(items: set.cursors.map {
                        GalleryItem(cursor: $0, caption: $0.label ?? $0.name)
                    }, selected: nil) { builtIn in
                        guard let role = builtIn.role else { return }
                        store.assign(builtIn: builtIn, to: [role])
                    }
                }

                Text("Kliknięcie kafelka ustawia tylko ten jeden kursor. Pojedyncze kursory z listy obok mają własne ustawienia rozmiaru i punktu aktywnego.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: set.id) { size = store.size(of: set) }
    }

}

struct GalleryItem: Identifiable {
    let cursor: BuiltInCursor
    let caption: String
    var id: String { cursor.id }
}

struct BuiltInGallery: View {
    let items: [GalleryItem]
    /// `BuiltInCursor.id` aktualnie wybranego wzoru.
    let selected: String?
    let onPick: (BuiltInCursor) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], alignment: .leading, spacing: 10) {
            ForEach(items) { item in
                Button { onPick(item.cursor) } label: { tile(item) }
                    .buttonStyle(.plain)
                    .help("Ustaw kursor „\(item.cursor.name)”")
            }
        }
    }

    private func tile(_ item: GalleryItem) -> some View {
        let isSelected = selected == item.cursor.id
        return VStack(spacing: 4) {
            ZStack {
                if let asset = BuiltInLibrary.asset(item.cursor.id) {
                    AnimatedFrames(asset: asset).padding(9)
                }
            }
            .frame(width: 58, height: 58)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.3),
                                  lineWidth: isSelected ? 2.5 : 1)
            )
            Text(item.caption)
                .font(.caption)
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
        }
        // Stała szerokość podpisu — dłuższa nazwa nie rozpycha kolumny siatki.
        .frame(width: 94)
        .lineLimit(1)
        .multilineTextAlignment(.center)
    }
}

struct PreviewBox: View {
    let asset: CursorAsset?
    let hotspot: CGPoint?
    let symbol: String
    let highlighted: Bool
    let onPickHotspot: (CGPoint) -> Void

    private let side: CGFloat = 220

    var body: some View {
        ZStack {
            Checkerboard()
            if let asset {
                let pixels = asset.pixelSize
                let scale = min(side / pixels.width, side / pixels.height) * 0.85
                let width = pixels.width * scale
                let height = pixels.height * scale
                AnimatedFrames(asset: asset)
                    .frame(width: width, height: height)
                    .overlay {
                        if let hotspot {
                            HotspotMarker().position(x: hotspot.x * width, y: hotspot.y * height)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { point in
                        onPickHotspot(CGPoint(x: point.x / width, y: point.y / height))
                    }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: symbol).font(.system(size: 56))
                    Text("Przeciągnij tu plik").font(.callout)
                }
                .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(highlighted ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: highlighted ? 3 : 1)
        )
    }
}

struct AnimatedFrames: View {
    let asset: CursorAsset

    var body: some View {
        if asset.isAnimated {
            TimelineView(.periodic(from: .now, by: asset.frameDuration)) { context in
                let index = Int(context.date.timeIntervalSinceReferenceDate / asset.frameDuration) % asset.frames.count
                FrameImage(image: asset.frames[index])
            }
        } else {
            FrameImage(image: asset.frames[0])
        }
    }
}

struct FrameImage: View {
    let image: CGImage

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(max(image.width, image.height) <= 64 ? .none : .high)
            .aspectRatio(contentMode: .fit)
    }
}

struct HotspotMarker: View {
    var body: some View {
        ZStack {
            Circle().stroke(.white, lineWidth: 3)
            Circle().stroke(.red, lineWidth: 1.5)
        }
        .frame(width: 12, height: 12)
        .allowsHitTesting(false)
    }
}

struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 10
            for row in 0..<Int(ceil(size.height / tile)) {
                for column in 0..<Int(ceil(size.width / tile)) where (row + column).isMultiple(of: 2) {
                    let rect = CGRect(x: CGFloat(column) * tile, y: CGFloat(row) * tile, width: tile, height: tile)
                    context.fill(Path(rect), with: .color(.secondary.opacity(0.15)))
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}
