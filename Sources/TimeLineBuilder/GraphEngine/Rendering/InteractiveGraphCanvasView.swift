#if canImport(SwiftUI)
import SwiftUI

/// A set of nodes a host wants to move as a unit (e.g. a cluster), grabbed by a `handle` region in
/// canvas coordinates. Dragging anywhere inside the handle (that isn't on a single node) slides every
/// node in `nodeIDs` together, rigidly, along the cross axis.
///
/// Moving the *nodes* rather than their lanes is deliberate: several clusters are often packed onto the
/// same physical lanes (at different times), so a lane-based move would drag every cluster sharing that
/// lane. Offsetting only this group's nodes moves one cluster and leaves the others put.
///
/// `id`, `label`, and `color` let the canvas disambiguate when several groups' handles overlap: a
/// click on the overlap shows a small picker naming each group, so the user can choose which one to
/// grab even when one band sits on top of another.
public struct LaneDragGroup: Equatable, Identifiable {
    public var id: String
    public var label: String
    public var color: GraphColor?
    public var nodeIDs: [String]
    public var handle: CGRect

    public init(id: String = "", label: String = "", color: GraphColor? = nil, nodeIDs: [String], handle: CGRect) {
        self.id = id
        self.label = label
        self.color = color
        self.nodeIDs = nodeIDs
        self.handle = handle
    }
}

/// A `GraphCanvasView` with cross-axis editing driven by a `GraphCanvasEditing` model:
///
/// * **Group drag** — grab a `laneGroup` handle (e.g. a cluster band) to slide all its lanes together.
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
    /// Optional host-provided layout. When supplied, the view renders and hit-tests this layout
    /// instead of recomputing one in `body`; useful for document apps that rebuild on demand.
    public var precomputedLayout: GraphLayout?
    /// Optional host-provided lane cross positions matching `precomputedLayout`.
    public var precomputedLaneCrosses: [Int: CGFloat]?
    /// Lane groups (e.g. clusters) the user can drag as a unit by their handle region.
    public var laneGroups: [LaneDragGroup]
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
        case nodeGroup([String])
    }

    /// A pending "which cluster?" prompt: the click point plus the overlapping groups to choose from.
    private struct GroupPicker {
        var location: CGPoint
        var candidates: [LaneDragGroup]
    }

    @State private var activeTarget: DragTarget?
    @State private var dragStartOffset: CGFloat?
    /// Per-node offsets captured when a group drag begins, so the group moves rigidly from its start.
    @State private var dragStartGroupOffsets: [String: CGFloat]?
    @State private var zoomAtGestureStart: CGFloat?
    /// The group the user picked to move when handles overlap; it wins hit-testing and stays highlighted.
    @State private var armedGroupID: String?
    /// Shown when a click lands on 2+ overlapping group handles, to let the user pick one.
    @State private var groupPicker: GroupPicker?

    public init(
        graph: Graph,
        config: GraphLayoutConfig = GraphLayoutConfig(),
        editing: GraphCanvasEditing,
        precomputedLayout: GraphLayout? = nil,
        precomputedLaneCrosses: [Int: CGFloat]? = nil,
        laneGroups: [LaneDragGroup] = [],
        grid: GraphGridStyle? = nil,
        labelFont: Font = .system(size: 11, weight: .medium),
        labelColor: Color = .primary,
        labelPadding: CGFloat = 8,
        selectionColor: Color = .accentColor
    ) {
        self.graph = graph
        self.config = config
        self.editing = editing
        self.precomputedLayout = precomputedLayout
        self.precomputedLaneCrosses = precomputedLaneCrosses
        self.laneGroups = laneGroups
        self.grid = grid
        self.labelFont = labelFont
        self.labelColor = labelColor
        self.labelPadding = labelPadding
        self.selectionColor = selectionColor
    }

    public var body: some View {
        let layout = precomputedLayout ?? currentLayout
        let nodes = layout.nodes
        let laneCrosses = precomputedLaneCrosses ?? laneCrossPositions(in: nodes)

        ZStack(alignment: .topLeading) {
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
            // While the cluster picker is open, only the picker takes input.
            .allowsHitTesting(groupPicker == nil)

            if let picker = groupPicker {
                groupPickerOverlay(picker, size: layout.contentSize)
            }
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height, alignment: .topLeading)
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

    /// Scales the whole time axis by the zoom factor, including the minimum gap used for dense data.
    private static func scaled(_ spacing: AxisSpacing, byZoom zoom: CGFloat) -> AxisSpacing {
        switch spacing {
        case let .uniform(pitch):
            return .uniform(pitch: pitch * zoom)
        case let .timeProportional(pointsPerSecond, minimumGap):
            return .timeProportional(pointsPerSecond: pointsPerSecond * zoom, minimumGap: minimumGap * zoom)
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
        Canvas(rendersAsynchronously: true) { context, canvasSize in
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

                if isHighlighted(lane: lane) {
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

            // Halo the nodes currently in play: the node being dragged, the whole cluster being
            // dragged, or the armed cluster waiting to be dragged. Cluster moves shift nodes (not the
            // shared lane), so the feedback lives on the nodes.
            let highlighted = highlightedNodeIDs()
            if !highlighted.isEmpty {
                for node in nodes where highlighted.contains(node.id) {
                    let radius = node.node.style.size / 2 + 6
                    let rect = CGRect(x: node.point.x - radius, y: node.point.y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(Color(node.laneColor).opacity(0.22)))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    /// Node ids to halo: a single dragged node, an actively dragged cluster, or the armed cluster.
    private func highlightedNodeIDs() -> Set<String> {
        switch activeTarget {
        case let .node(id): return [id]
        case let .nodeGroup(ids): return Set(ids)
        case .lane: return []
        case .none:
            if let armedGroupID, let group = laneGroups.first(where: { $0.id == armedGroupID }) {
                return Set(group.nodeIDs)
            }
            return []
        }
    }

    // MARK: Selection rings (front)

    @ViewBuilder
    private func selectionOverlay(nodes: [PositionedNode], size: CGSize) -> some View {
        Canvas(rendersAsynchronously: true) { context, _ in
            for node in nodes where editing.selection.contains(node.id) {
                let radius = node.node.style.size / 2 + 4
                let rect = CGRect(x: node.point.x - radius, y: node.point.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(selectionColor), style: StrokeStyle(lineWidth: 2))
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    // MARK: Cluster picker (overlap disambiguation)

    private static let pickerWidth: CGFloat = 200

    @ViewBuilder
    private func groupPickerOverlay(_ picker: GroupPicker, size: CGSize) -> some View {
        // A tap anywhere off the menu dismisses it. Nearly-transparent so it stays invisible but hit-tests.
        Color.black.opacity(0.0001)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { groupPicker = nil }

        groupPickerMenu(picker)
            .frame(width: Self.pickerWidth, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .offset(
                x: min(max(8, picker.location.x + 8), max(8, size.width - Self.pickerWidth - 8)),
                y: min(max(8, picker.location.y + 8),
                       max(8, size.height - 8 - estimatedPickerHeight(count: picker.candidates.count)))
            )
    }

    private func estimatedPickerHeight(count: Int) -> CGFloat {
        // Header + one row per candidate; keeps the menu on-canvas without measuring it.
        28 + CGFloat(count) * 30
    }

    @ViewBuilder
    private func groupPickerMenu(_ picker: GroupPicker) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Move cluster")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 7)
                .padding(.bottom, 3)
            ForEach(picker.candidates) { group in
                Button {
                    armedGroupID = group.id
                    editing.clearSelection()
                    groupPicker = nil
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(group.color.map { Color($0) } ?? Color.secondary)
                            .frame(width: 10, height: 10)
                        Text(group.label.isEmpty ? "Cluster" : group.label)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary, lineWidth: 1))
        .shadow(radius: 8, y: 2)
    }

    private func laneColor(forLane lane: Int, in nodes: [PositionedNode]) -> GraphColor {
        nodes.first { $0.lane == lane }?.laneColor ?? .slate
    }

    /// Whether a lane line should draw its dragging halo — only while that single lane is being dragged.
    private func isHighlighted(lane: Int) -> Bool {
        if case let .lane(active) = activeTarget { return active == lane }
        return false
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
                // A plain click on a node leaves the group state alone.
                guard node(at: value.location, in: nodes) == nil else { return }

                let hits = laneGroups.filter { $0.handle.contains(value.location) }
                if hits.count >= 2 {
                    // Overlapping cluster handles: ask which one to move.
                    groupPicker = GroupPicker(location: value.location, candidates: hits)
                } else {
                    // Exactly one (or no) cluster here: arm it directly, and clear node selection.
                    armedGroupID = hits.first?.id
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
                dragStartGroupOffsets = nil
            }
    }

    /// Priority: a node directly under the cursor wins (so nodes inside a group stay draggable), then a
    /// lane group whose handle contains the cursor, then the nearest lane line.
    private func beginDrag(at location: CGPoint, nodes: [PositionedNode], laneCrosses: [Int: CGFloat]) {
        if let node = node(at: location, in: nodes) {
            activeTarget = .node(node.id)
            dragStartOffset = editing.nodeOffsets[node.id] ?? 0
        } else if let group = groupToDrag(at: location), !group.nodeIDs.isEmpty {
            activeTarget = .nodeGroup(group.nodeIDs)
            dragStartGroupOffsets = Dictionary(uniqueKeysWithValues: group.nodeIDs.map { ($0, editing.nodeOffsets[$0] ?? 0) })
        } else if let lane = nearestLane(toCross: cross(of: location), in: laneCrosses) {
            activeTarget = .lane(lane)
            dragStartOffset = editing.laneOffsets[lane] ?? 0
        }
    }

    /// Among the group handles under `location`, prefer the armed one (chosen from the picker) so an
    /// overlapping cluster the user explicitly selected wins; otherwise fall back to the topmost.
    private func groupToDrag(at location: CGPoint) -> LaneDragGroup? {
        let hits = laneGroups.filter { $0.handle.contains(location) }
        if let armedGroupID, let armed = hits.first(where: { $0.id == armedGroupID }) {
            return armed
        }
        return hits.first
    }

    private func updateDrag(translation: CGSize, nodes: [PositionedNode], laneCrosses: [Int: CGFloat]) {
        guard let target = activeTarget else { return }

        switch target {
        case let .lane(lane):
            let moved = (dragStartOffset ?? 0) + crossTranslation(translation)
            let minOffset = Self.minCross - config.defaultCrossPosition(forLane: lane)
            editing.laneOffsets[lane] = max(moved, minOffset)
        case let .node(id):
            let moved = (dragStartOffset ?? 0) + crossTranslation(translation)
            let lane = nodes.first { $0.id == id }?.lane ?? 0
            let laneCross = laneCrosses[lane] ?? config.crossPosition(forLane: lane)
            let minOffset = Self.minCross - laneCross
            editing.nodeOffsets[id] = max(moved, minOffset)
        case let .nodeGroup(ids):
            moveNodeGroup(ids: ids, translation: translation, nodes: nodes, laneCrosses: laneCrosses)
        }
    }

    /// Slides every node of a group by a single clamped delta so the cluster stays rigid: the delta is
    /// limited so no node crosses the canvas edge (the whole group stops when its leading node would).
    /// Node offsets are used (not lane offsets) so clusters sharing a lane move independently.
    private func moveNodeGroup(ids: [String], translation: CGSize, nodes: [PositionedNode], laneCrosses: [Int: CGFloat]) {
        let starts = dragStartGroupOffsets ?? [:]
        let laneByNode = Dictionary(nodes.map { ($0.id, $0.lane) }, uniquingKeysWith: { a, _ in a })
        let raw = crossTranslation(translation)
        var minAllowedDelta = -CGFloat.greatestFiniteMagnitude
        for id in ids {
            let start = starts[id] ?? 0
            let lane = laneByNode[id] ?? 0
            let laneCross = laneCrosses[lane] ?? config.crossPosition(forLane: lane)
            let nodeMinOffset = Self.minCross - laneCross
            minAllowedDelta = max(minAllowedDelta, nodeMinOffset - start)
        }
        let delta = max(raw, minAllowedDelta)
        var offsets = editing.nodeOffsets
        for id in ids { offsets[id] = (starts[id] ?? 0) + delta }
        editing.nodeOffsets = offsets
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
