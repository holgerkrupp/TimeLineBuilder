#if canImport(SwiftUI)
import Foundation
import Combine
import CoreGraphics

/// Observable editing state for an interactive graph canvas: the manual lane/node offsets plus the
/// current node selection. A host owns one of these (e.g. as `@StateObject`), so it can drive actions
/// like alignment, persist the arrangement, or reset it.
public final class GraphCanvasEditing: ObservableObject {
    /// Per-lane cross-axis offsets (relocating whole tracks).
    @Published public var laneOffsets: [Int: CGFloat]
    /// Per-node cross-axis offsets (pulling a node off its lane line to bend the path).
    @Published public var nodeOffsets: [String: CGFloat]
    /// Currently selected node ids.
    @Published public var selection: Set<String>
    /// Zoom factor applied to the time axis only (1 = no zoom). Lane spacing is unaffected.
    @Published public var zoom: CGFloat

    /// Bounds the zoom factor can reach.
    public var minZoom: CGFloat
    public var maxZoom: CGFloat

    public init(
        laneOffsets: [Int: CGFloat] = [:],
        nodeOffsets: [String: CGFloat] = [:],
        selection: Set<String> = [],
        zoom: CGFloat = 1,
        minZoom: CGFloat = 0.25,
        maxZoom: CGFloat = 6
    ) {
        self.laneOffsets = laneOffsets
        self.nodeOffsets = nodeOffsets
        self.selection = selection
        self.minZoom = minZoom
        self.maxZoom = maxZoom
        self.zoom = min(max(zoom, minZoom), maxZoom)
    }

    // MARK: Selection

    public func toggleSelection(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    public func clearSelection() {
        if !selection.isEmpty { selection.removeAll() }
    }

    /// Alignment needs at least two nodes to be meaningful.
    public var hasAlignableSelection: Bool { selection.count >= 2 }

    public func reset() {
        laneOffsets = [:]
        nodeOffsets = [:]
        selection = []
        zoom = 1
    }

    // MARK: Zoom (time axis only)

    /// Sets the zoom, clamped to `[minZoom, maxZoom]`.
    public func setZoom(_ value: CGFloat) {
        zoom = min(max(value, minZoom), maxZoom)
    }

    public func zoomIn(by factor: CGFloat = 1.25) { setZoom(zoom * factor) }
    public func zoomOut(by factor: CGFloat = 1.25) { setZoom(zoom / factor) }
    public func resetZoom() { setZoom(1) }

    // MARK: Effective geometry

    /// The config the interactive canvas actually renders with: the base config plus the current
    /// lane/node offsets and the time-axis zoom. Hosts use this to lay out overlays, hit-test, scroll
    /// to a node, or export — all aligned with what's drawn.
    public func effectiveConfig(base: GraphLayoutConfig) -> GraphLayoutConfig {
        var config = base
        config.laneOffsets = laneOffsets
        config.nodeOffsets = nodeOffsets
        config.spacing = Self.scaled(base.spacing, byZoom: zoom)
        return config
    }

    /// Lays out `graph` exactly as the canvas shows it (offsets + zoom applied).
    public func layout(of graph: Graph, base: GraphLayoutConfig) -> GraphLayout {
        GraphLayoutEngine(config: effectiveConfig(base: base)).layout(graph)
    }

    /// Scales the whole time axis by the zoom factor, including the minimum gap used for dense data.
    public static func scaled(_ spacing: AxisSpacing, byZoom zoom: CGFloat) -> AxisSpacing {
        switch spacing {
        case let .uniform(pitch):
            return .uniform(pitch: pitch * zoom)
        case let .timeProportional(pointsPerSecond, minimumGap):
            return .timeProportional(pointsPerSecond: pointsPerSecond * zoom, minimumGap: minimumGap * zoom)
        }
    }

    // MARK: Persistable snapshot

    /// A Codable capture of the manual arrangement (offsets + zoom). Selection is intentionally not
    /// persisted. Hosts save this in their document and restore it to reopen with the same layout.
    public struct Snapshot: Codable, Hashable, Sendable {
        public var laneOffsets: [Int: CGFloat]
        public var nodeOffsets: [String: CGFloat]
        public var zoom: CGFloat

        public init(laneOffsets: [Int: CGFloat] = [:], nodeOffsets: [String: CGFloat] = [:], zoom: CGFloat = 1) {
            self.laneOffsets = laneOffsets
            self.nodeOffsets = nodeOffsets
            self.zoom = zoom
        }
    }

    public var snapshot: Snapshot {
        Snapshot(laneOffsets: laneOffsets, nodeOffsets: nodeOffsets, zoom: zoom)
    }

    public func restore(_ snapshot: Snapshot) {
        laneOffsets = snapshot.laneOffsets
        nodeOffsets = snapshot.nodeOffsets
        setZoom(snapshot.zoom)
    }

    // MARK: Alignment

    /// Aligns the selected nodes to a shared cross coordinate — their average — by nudging each node's
    /// offset by the delta needed to reach it. Purely cross-axis: time positions are untouched.
    ///
    /// `currentCross` is a snapshot of each node's present cross coordinate (y in the horizontal
    /// timeline orientation, x in the vertical orientation), so the math is independent of lanes.
    public func alignSelectedVertically(currentCross: [String: CGFloat]) {
        let crosses = selection.compactMap { currentCross[$0] }
        guard crosses.count >= 2 else { return }
        let target = crosses.reduce(0, +) / CGFloat(crosses.count)
        for id in selection {
            guard let current = currentCross[id] else { continue }
            nodeOffsets[id, default: 0] += target - current
        }
    }

    /// Convenience that lays out `graph` with the current offsets to obtain each node's cross
    /// coordinate, then aligns the selection.
    public func alignSelectedVertically(in graph: Graph, config: GraphLayoutConfig) {
        var effective = config
        effective.laneOffsets = laneOffsets
        effective.nodeOffsets = nodeOffsets
        let layout = GraphLayoutEngine(config: effective).layout(graph)

        var crosses: [String: CGFloat] = [:]
        for node in layout.nodes {
            crosses[node.id] = config.orientation == .vertical ? node.point.x : node.point.y
        }
        alignSelectedVertically(currentCross: crosses)
    }
}
#endif
