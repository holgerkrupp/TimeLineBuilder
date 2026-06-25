#if canImport(SwiftUI)
import SwiftUI

/// A `GraphCanvasView` with cross-axis editing driven by a `GraphCanvasEditing` model:
///
/// * **Lane drag** — grab a lane line (anywhere between nodes) to relocate the whole track.
/// * **Node drag** — grab a node to pull it off its lane line, bending the segments through it.
/// * **⌃-click select** — control-click nodes to add/remove them from the selection; the host can then
///   align them (see `GraphCanvasEditing.alignSelectedVertically`). A plain click on empty space clears
///   the selection.
///
/// Dragging and alignment are constrained to the cross axis (vertical in the timeline orientation), so
/// nodes never move along the time axis.
public struct InteractiveGraphCanvasView: View {
    public let graph: Graph
    public var config: GraphLayoutConfig
    public var grid: GraphGridStyle?
    public var labelFont: Font
    public var labelColor: Color
    public var labelPadding: CGFloat
    public var selectionColor: Color

    @ObservedObject private var editing: GraphCanvasEditing

    /// Smallest cross coordinate anything may be dragged to, so it can't leave the canvas edge.
    private static let minCross: CGFloat = 8

    private enum DragTarget: Equatable {
        case lane(Int)
        case node(String)
    }

    @State private var activeTarget: DragTarget?
    @State private var dragStartOffset: CGFloat?
    @State private var zoomAtGestureStart: CGFloat?

    public init(
        graph: Graph,
        config: GraphLayoutConfig = GraphLayoutConfig(),
        editing: GraphCanvasEditing,
        grid: GraphGridStyle? = nil,
        labelFont: Font = .system(size: 11, weight: .medium),
        labelColor: Color = .primary,
        labelPadding: CGFloat = 8,
        selectionColor: Color = .accentColor
    ) {
        self.graph = graph
        self.config = config
        self.editing = editing
        self.grid = grid
        self.labelFont = labelFont
        self.labelColor = labelColor
        self.labelPadding = labelPadding
        self.selectionColor = selectionColor
    }

    public var body: some View {
        let layout = currentLayout
        let nodes = layout.nodes
        let laneCrosses = laneCrossPositions(in: nodes)

        ZStack(alignment: .topLeading) {
            underlay(nodes: nodes, laneCrosses: laneCrosses, size: layout.contentSize)
            GraphCanvasView(
                layout: layout,
                grid: grid,
                labelFont: labelFont,
                labelColor: labelColor,
                labelPadding: labelPadding
            )
            selectionOverlay(nodes: nodes, size: layout.contentSize)
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(dragGesture(nodes: nodes, laneCrosses: laneCrosses))
        .simultaneousGesture(selectionGesture(nodes: nodes))
        .modifier(PinchZoom(onScale: applyPinch, onEnd: { zoomAtGestureStart = nil }))
    }

    // MARK: Layout

    private var effectiveConfig: GraphLayoutConfig {
        var effective = config
        effective.laneOffsets = editing.laneOffsets
        effective.nodeOffsets = editing.nodeOffsets
        // Zoom scales the time axis only; lane spacing stays fixed so tracks don't drift apart.
        effective.spacing = Self.scaled(config.spacing, byZoom: editing.zoom)
        return effective
    }

    /// Scales the along-axis spacing by the zoom factor. The minimum gap is left unscaled so it stays
    /// a readable pixel floor when zooming out.
    private static func scaled(_ spacing: AxisSpacing, byZoom zoom: CGFloat) -> AxisSpacing {
        switch spacing {
        case let .uniform(pitch):
            return .uniform(pitch: pitch * zoom)
        case let .timeProportional(pointsPerSecond, minimumGap):
            return .timeProportional(pointsPerSecond: pointsPerSecond * zoom, minimumGap: minimumGap)
        }
    }

    private func applyPinch(_ magnification: CGFloat) {
        if zoomAtGestureStart == nil { zoomAtGestureStart = editing.zoom }
        editing.setZoom((zoomAtGestureStart ?? 1) * magnification)
    }

    private var currentLayout: GraphLayout {
        GraphLayoutEngine(config: effectiveConfig).layout(graph)
    }

    /// Lane lines come from the lane's nominal cross (offsets included) — not from node points, so a
    /// node pulled off its lane doesn't drag the lane line with it.
    private func laneCrossPositions(in nodes: [PositionedNode]) -> [Int: CGFloat] {
        var result: [Int: CGFloat] = [:]
        for lane in Set(nodes.map(\.lane)) {
            result[lane] = effectiveConfig.crossPosition(forLane: lane)
        }
        return result
    }

    // MARK: Underlay (lane lines + drag halo)

    @ViewBuilder
    private func underlay(nodes: [PositionedNode], laneCrosses: [Int: CGFloat], size: CGSize) -> some View {
        Canvas { context, canvasSize in
            for (lane, crossValue) in laneCrosses {
                var path = Path()
                switch config.orientation {
                case .vertical:
                    path.move(to: CGPoint(x: crossValue, y: 0))
                    path.addLine(to: CGPoint(x: crossValue, y: canvasSize.height))
                case .horizontal:
                    path.move(to: CGPoint(x: 0, y: crossValue))
                    path.addLine(to: CGPoint(x: canvasSize.width, y: crossValue))
                }

                if activeTarget == .lane(lane) {
                    let color = laneColor(forLane: lane, in: nodes)
                    context.stroke(
                        path,
                        with: .color(Color(color).opacity(0.18)),
                        style: StrokeStyle(lineWidth: config.laneSpacing * 0.7, lineCap: .round)
                    )
                } else {
                    context.stroke(path, with: .color(.gray.opacity(0.12)), style: StrokeStyle(lineWidth: 1))
                }
            }

            if case let .node(id) = activeTarget, let node = nodes.first(where: { $0.id == id }) {
                let radius = node.node.style.size / 2 + 6
                let rect = CGRect(x: node.point.x - radius, y: node.point.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(Color(node.laneColor).opacity(0.22)))
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    // MARK: Selection rings (front)

    @ViewBuilder
    private func selectionOverlay(nodes: [PositionedNode], size: CGSize) -> some View {
        Canvas { context, _ in
            for node in nodes where editing.selection.contains(node.id) {
                let radius = node.node.style.size / 2 + 4
                let rect = CGRect(x: node.point.x - radius, y: node.point.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(selectionColor), style: StrokeStyle(lineWidth: 2))
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func laneColor(forLane lane: Int, in nodes: [PositionedNode]) -> GraphColor {
        nodes.first { $0.lane == lane }?.laneColor ?? .slate
    }

    // MARK: Selection gesture (control-click)

    private func selectionGesture(nodes: [PositionedNode]) -> some Gesture {
        let controlTap = SpatialTapGesture()
            .modifiers(.control)
            .onEnded { value in
                if let node = node(at: value.location, in: nodes) {
                    editing.toggleSelection(node.id)
                }
            }
        let plainTap = SpatialTapGesture()
            .onEnded { value in
                // A plain click off any node clears the selection.
                if node(at: value.location, in: nodes) == nil {
                    editing.clearSelection()
                }
            }
        return controlTap.exclusively(before: plainTap)
    }

    // MARK: Drag gesture

    private func dragGesture(nodes: [PositionedNode], laneCrosses: [Int: CGFloat]) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                if activeTarget == nil {
                    beginDrag(at: value.startLocation, nodes: nodes, laneCrosses: laneCrosses)
                }
                updateDrag(translation: value.translation, nodes: nodes, laneCrosses: laneCrosses)
            }
            .onEnded { _ in
                activeTarget = nil
                dragStartOffset = nil
            }
    }

    /// A node directly under the cursor wins; otherwise the nearest lane line is grabbed.
    private func beginDrag(at location: CGPoint, nodes: [PositionedNode], laneCrosses: [Int: CGFloat]) {
        if let node = node(at: location, in: nodes) {
            activeTarget = .node(node.id)
            dragStartOffset = editing.nodeOffsets[node.id] ?? 0
        } else if let lane = nearestLane(toCross: cross(of: location), in: laneCrosses) {
            activeTarget = .lane(lane)
            dragStartOffset = editing.laneOffsets[lane] ?? 0
        }
    }

    private func updateDrag(translation: CGSize, nodes: [PositionedNode], laneCrosses: [Int: CGFloat]) {
        guard let target = activeTarget else { return }
        let moved = (dragStartOffset ?? 0) + crossTranslation(translation)

        switch target {
        case let .lane(lane):
            let minOffset = Self.minCross - config.defaultCrossPosition(forLane: lane)
            editing.laneOffsets[lane] = max(moved, minOffset)
        case let .node(id):
            let lane = nodes.first { $0.id == id }?.lane ?? 0
            let laneCross = laneCrosses[lane] ?? config.crossPosition(forLane: lane)
            let minOffset = Self.minCross - laneCross
            editing.nodeOffsets[id] = max(moved, minOffset)
        }
    }

    // MARK: Hit-testing

    private func node(at location: CGPoint, in nodes: [PositionedNode]) -> PositionedNode? {
        var best: PositionedNode?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for node in nodes {
            let distance = hypot(node.point.x - location.x, node.point.y - location.y)
            let radius = max(node.node.style.size / 2 + 8, 12)
            if distance <= radius && distance < bestDistance {
                best = node
                bestDistance = distance
            }
        }
        return best
    }

    private func nearestLane(toCross crossValue: CGFloat, in laneCrosses: [Int: CGFloat]) -> Int? {
        let nearest = laneCrosses.min { abs($0.value - crossValue) < abs($1.value - crossValue) }
        guard let nearest, abs(nearest.value - crossValue) <= config.laneSpacing else { return nil }
        return nearest.key
    }

    // MARK: Orientation helpers (cross axis = the one lanes spread along)

    private func cross(of point: CGPoint) -> CGFloat {
        config.orientation == .vertical ? point.x : point.y
    }

    private func crossTranslation(_ translation: CGSize) -> CGFloat {
        config.orientation == .vertical ? translation.width : translation.height
    }
}

/// Attaches a pinch-to-zoom gesture, using the newer `MagnifyGesture` where available so the older
/// `MagnificationGesture` deprecation doesn't surface as a warning on macOS 14+.
private struct PinchZoom: ViewModifier {
    /// Called with the in-gesture magnification (relative to gesture start).
    let onScale: (CGFloat) -> Void
    let onEnd: () -> Void

    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.simultaneousGesture(
                MagnifyGesture()
                    .onChanged { onScale($0.magnification) }
                    .onEnded { _ in onEnd() }
            )
        } else {
            content.simultaneousGesture(
                MagnificationGesture()
                    .onChanged { onScale($0) }
                    .onEnded { _ in onEnd() }
            )
        }
    }
}
#endif
