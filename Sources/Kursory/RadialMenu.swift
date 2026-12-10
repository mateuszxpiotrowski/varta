import AppKit
import SwiftUI

/// Jedna pozycja koła.
struct RadialItem: Identifiable {
    var id: String { title }
    let title: String
    let symbol: String
    /// Wykonywane na miejscu, nad którym otwarto koło.
    let run: (WheelContext) throws -> Void
}

/// Koło menu: nakładka nad wszystkim, bez zabierania aktywności innym aplikacjom.
@MainActor
final class RadialMenuController: ObservableObject {
    /// Co pokazuje nakładka: nic, kółko ładowania przytrzymania albo gotowe koło.
    enum Stage: Equatable {
        case idle
        /// Czas, w jakim kółko ma się wypełnić.
        case loading(Double)
        case wheel
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var items: [RadialItem] = []
    /// Sektor pod wskaźnikiem; nil w martwym środku, czyli przy anulowaniu.
    @Published private(set) var selection: Int?

    nonisolated static let defaultRadius: CGFloat = 132
    /// Promień bieżącego koła — bierze się z ustawień.
    @Published private(set) var radius: CGFloat = RadialMenuController.defaultRadius
    nonisolated static let deadZone: CGFloat = 44
    /// Raz wybrany sektor trzyma się aż do powrotu bardzo blisko środka. Bez tego drgnięcie ręki
    /// przy puszczaniu przycisku potrafiło skasować wybór tuż przed wykonaniem.
    nonisolated static let releaseZone: CGFloat = 24
    /// Czas pojawiania się koła i podświetlenia sektora.
    nonisolated(unsafe) static var appearDuration: Double = 0.1

    private var panel: NSPanel?
    private var origin = CGPoint.zero

    /// Koło gotowe do wyboru. Samo pokazanie kółka ładowania to jeszcze nie to.
    var isOpen: Bool { stage == .wheel }
    var isVisible: Bool { panel != nil }

    /// Kółko ładowania: znak, że przytrzymanie zostało zauważone i za chwilę wyskoczy koło.
    func startLoading(at point: CGPoint, duration: Double, radius: CGFloat? = nil) {
        if let radius { self.radius = radius }
        items = []
        selection = nil
        origin = point
        stage = .loading(duration)
        showPanel(at: point)
    }

    func show(_ items: [RadialItem], at point: CGPoint, radius: CGFloat? = nil) {
        if let radius { self.radius = radius }
        self.items = items
        selection = nil
        origin = point
        stage = .wheel
        // Panel zwykle już jest — rośnie z kółka ładowania, bez mrugnięcia.
        showPanel(at: point)
    }

    private func showPanel(at point: CGPoint) {
        let side = radius * 2
        let frame = CGRect(x: point.x - radius, y: point.y - radius, width: side, height: side)
        if let panel {
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            return
        }
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true          // śledzimy mysz globalnie, panel tylko rysuje
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RadialMenuView(controller: self))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// Sam rachunek wyboru sektora, bez okien i stanu — dzięki temu da się go sprawdzić testem.
    nonisolated static func sector(pointer: CGPoint, origin: CGPoint, count: Int,
                                   current: Int?) -> Int? {
        guard count > 0 else { return nil }
        let dx = pointer.x - origin.x
        let dy = pointer.y - origin.y
        let away = hypot(dx, dy)
        if away < releaseZone { return nil }
        // Między strefą zwolnienia a progiem wyboru trzymamy to, co już wybrano.
        if away < deadZone { return current }
        // Kąt liczony od góry, zgodnie z ruchem wskazówek — tak samo jak rozkładamy sektory.
        let span = 2 * Double.pi / Double(count)
        let index = Int((atan2(dx, dy) / span).rounded())
        return (index % count + count) % count
    }

    /// Odległość wskaźnika od środka koła.
    func distance(from pointer: CGPoint) -> CGFloat {
        hypot(pointer.x - origin.x, pointer.y - origin.y)
    }

    /// Przelicza położenie wskaźnika na zaznaczony sektor.
    func update(pointer: CGPoint) {
        guard !items.isEmpty else { return }
        let next = Self.sector(pointer: pointer, origin: origin, count: items.count, current: selection)
        if selection != next { selection = next }
    }

    /// Zamyka koło i zwraca wybraną pozycję (nil, gdy anulowano).
    @discardableResult
    func close() -> RadialItem? {
        let chosen = stage == .wheel ? selection.map { items[$0] } : nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        stage = .idle
        selection = nil
        return chosen
    }
}

/// Kółko wypełniające się przez czas przytrzymania — widać, że gest został zauważony.
struct LoadingRing: View {
    let duration: Double
    @State private var progress: CGFloat = 0
    @State private var shown = false

    var body: some View {
        ZStack {
            Circle().fill(.regularMaterial)
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 4)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(2)
        }
        .frame(width: 46, height: 46)
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        .scaleEffect(shown ? 1 : 0.6)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.1)) { shown = true }
            withAnimation(.linear(duration: duration)) { progress = 1 }
        }
    }
}

struct RadialMenuView: View {
    @ObservedObject var controller: RadialMenuController
    /// Koło wjeżdża w 0,1 s — na tyle szybko, żeby nie opóźniać wyboru, a widać, że się pojawiło.
    @State private var shown = false

    private var radius: CGFloat { controller.radius }
    private var hole: CGFloat { RadialMenuController.deadZone }

    var body: some View {
        ZStack {
            if case .loading(let duration) = controller.stage {
                LoadingRing(duration: duration)
            } else {
                wheel
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }

    private var wheel: some View {
        ZStack {
            ForEach(Array(controller.items.enumerated()), id: \.element.id) { index, item in
                let isSelected = controller.selection == index
                sector(index)
                    .fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.85))
                                     : AnyShapeStyle(Material.regular))
                    .animation(.easeOut(duration: RadialMenuController.appearDuration), value: isSelected)
                    .overlay(sector(index).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                label(item, index: index, selected: isSelected)
            }
            center
        }
        // Bez cienia: okno koła jest dokładnie wielkości koła, więc cień wychodzący poza
        // nie urywał się prostą krawędzią okna.
        .scaleEffect(shown ? 1 : 0.82)
        .opacity(shown ? 1 : 0)
        .animation(.easeOut(duration: RadialMenuController.appearDuration), value: shown)
        .onAppear { shown = true }
    }

    /// Szerokość przerwy między wycinkami — taka sama przy środku i przy krawędzi koła.
    static let przerwa: CGFloat = 8

    /// Wycinek pierścienia. Kąty SwiftUI rosną zgodnie z ruchem wskazówek, 0° jest w prawo,
    /// więc pierwszą pozycję przesuwamy o −90°, żeby wypadła na górze.
    ///
    /// Boki wycinka to odcinki równoległe do promienia na granicy sektorów, odsunięte od
    /// niego o pół przerwy. Wcześniej wycinek był skracany o stały kąt, a stały kąt daje
    /// przerwę rosnącą ku krawędzi koła — sąsiednie boki rozchodziły się w klin.
    private func sector(_ index: Int) -> Path {
        let count = max(controller.items.count, 1)
        let origin = CGPoint(x: radius, y: radius)
        let zewnetrzny = Double(radius - 4)
        let wewnetrzny = Double(hole + 10)
        var path = Path()
        guard count > 1 else {
            // Jedna pozycja: pełny pierścień, bez przerwy.
            path.addArc(center: origin, radius: zewnetrzny, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
            path.addArc(center: origin, radius: wewnetrzny, startAngle: .degrees(360), endAngle: .degrees(0), clockwise: true)
            return path
        }
        let span = 2 * Double.pi / Double(count)
        let middle = Double(index) * span - Double.pi / 2
        let polowa = Double(Self.przerwa) / 2
        // Punkt na okręgu o promieniu r, który leży na boku odsuniętym o pół przerwy:
        // kąt granicy przesunięty o asin(pół przerwy / r) w stronę środka wycinka.
        func rog(_ r: Double, _ granica: Double, _ wStrone: Double) -> (CGPoint, Double) {
            let kat = granica + wStrone * asin(polowa / r)
            return (CGPoint(x: origin.x + r * cos(kat), y: origin.y + r * sin(kat)), kat)
        }
        let (wew1, katWew1) = rog(wewnetrzny, middle - span / 2, 1)
        let (zew1, katZew1) = rog(zewnetrzny, middle - span / 2, 1)
        let (wew2, katWew2) = rog(wewnetrzny, middle + span / 2, -1)
        let (_, katZew2) = rog(zewnetrzny, middle + span / 2, -1)

        path.move(to: wew1)
        path.addLine(to: zew1)
        path.addArc(center: origin, radius: zewnetrzny, startAngle: .radians(katZew1),
                    endAngle: .radians(katZew2), clockwise: false)
        path.addLine(to: wew2)
        path.addArc(center: origin, radius: wewnetrzny, startAngle: .radians(katWew2),
                    endAngle: .radians(katWew1), clockwise: true)
        path.closeSubpath()
        return path
    }

    private func label(_ item: RadialItem, index: Int, selected: Bool) -> some View {
        let count = max(controller.items.count, 1)
        let middle = (Double(index) * 360.0 / Double(count) - 90) * .pi / 180
        let distance = (radius - 4 + hole + 10) / 2
        // Sama ikona, bez podpisu. Ikona jest większa niż gdy była nad tekstem —
        // inaczej koło wyglądałoby na takie, z którego ktoś usunął napisy.
        // Nazwa zostaje dla VoiceOver, bo poza nią nic by pozycji nie nazywało.
        return Image(systemName: item.symbol)
            .font(.system(size: 28, weight: .medium))
            .foregroundStyle(selected ? Color.white : Color.primary)
            .accessibilityLabel(item.title)
            .frame(width: 60, height: 60)
            .position(x: radius + cos(middle) * distance, y: radius + sin(middle) * distance)
    }

    private var center: some View {
        ZStack {
            Circle().fill(.regularMaterial).frame(width: hole * 2, height: hole * 2)
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1).frame(width: hole * 2, height: hole * 2)
            Text(controller.selection == nil ? "Anuluj" : "Puść")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}
