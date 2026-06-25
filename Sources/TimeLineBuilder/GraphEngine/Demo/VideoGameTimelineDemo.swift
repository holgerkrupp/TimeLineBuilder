import Foundation

/// A fabricated dataset exercising the engine against the driving use case: a video-game-series
/// timeline spanning decades, with cross-branch "flows" (people / ideas / mechanics moving between
/// series) where **both branches keep going**.
///
/// This builder is pure model (no SwiftUI), so it is also used by the tests.
public enum VideoGameTimelineSample {
    private static func year(_ value: Int) -> Date {
        var components = DateComponents()
        components.year = value
        components.month = 6
        components.day = 15
        return Calendar(identifier: .gregorian).date(from: components)
            ?? Date(timeIntervalSinceReferenceDate: 0)
    }

    private static let circle = NodeStyle(shape: CircleShape(), size: 12)
    private static let square = NodeStyle(shape: SquareShape(cornerRadius: 2), size: 12)

    /// Time-proportional config tuned for the sample's ~1987–2008 span. Roughly 16 pt per year.
    public static func config(orientation: Orientation) -> GraphLayoutConfig {
        let pointsPerYear: CGFloat = 16
        let secondsPerYear: CGFloat = 365.25 * 24 * 60 * 60
        return GraphLayoutConfig(
            orientation: orientation,
            spacing: .timeProportional(pointsPerSecond: pointsPerYear / secondsPerYear, minimumGap: 46),
            laneSpacing: 34,
            axisInset: 36,
            laneInset: 36,
            labelAllowance: orientation == .vertical ? 160 : 40
        )
    }

    public static func graph() -> Graph {
        let nodes: [GraphNode] = [
            // Street Fighter — pinned to lane 0, the spine of the timeline.
            GraphNode(id: "sf1", timestamp: year(1987), pinnedLane: 0, label: "Street Fighter", style: circle),
            GraphNode(id: "sf2", timestamp: year(1991), pinnedLane: 0, label: "Street Fighter II", style: circle),
            GraphNode(id: "sf3", timestamp: year(1997), pinnedLane: 0, label: "Street Fighter III", style: circle),
            GraphNode(id: "sf4", timestamp: year(2008), pinnedLane: 0, label: "Street Fighter IV", style: circle),

            // Fatal Fury — pinned to lane 1. Born from SF1's developers, continues on its own.
            GraphNode(id: "ff1", timestamp: year(1991), pinnedLane: 1, label: "Fatal Fury", style: circle),
            GraphNode(id: "ff2", timestamp: year(1992), pinnedLane: 1, label: "Fatal Fury 2", style: circle),
            GraphNode(id: "garou", timestamp: year(1999), pinnedLane: 1, label: "Garou: MOTW", style: circle),

            // Mortal Kombat — square glyphs, lane allocated automatically.
            GraphNode(id: "mk1", timestamp: year(1992), label: "Mortal Kombat", style: square),
            GraphNode(id: "mk2", timestamp: year(1993), label: "Mortal Kombat II", style: square),
            GraphNode(id: "mk3", timestamp: year(1995), label: "Mortal Kombat 3", style: square),

            // A short SF Alpha offshoot that branches off and later merges back — SF's spine continues.
            GraphNode(id: "sfa", timestamp: year(1995), label: "SF Alpha", style: circle),
        ]

        let flowDashed = EdgeStyle(lineStyle: .dashed, width: .thick, color: .amber)
        let flowDotted = EdgeStyle(lineStyle: .dotted, width: .regular, color: .green)
        let thin = EdgeStyle(lineStyle: .solid, width: .thin)

        let edges: [GraphEdge] = [
            // Continuations (these define the branch chains / lanes).
            GraphEdge(from: "sf1", to: "sf2", kind: .continuation),
            GraphEdge(from: "sf2", to: "sf3", kind: .continuation),
            GraphEdge(from: "sf3", to: "sf4", kind: .continuation),
            GraphEdge(from: "ff1", to: "ff2", kind: .continuation),
            GraphEdge(from: "ff2", to: "garou", kind: .continuation),
            GraphEdge(from: "mk1", to: "mk2", kind: .continuation),
            GraphEdge(from: "mk2", to: "mk3", kind: .continuation),

            // Branch + merge: the Alpha sub-series splits off SF II and folds back into SF III.
            GraphEdge(from: "sf2", to: "sfa", kind: .branch),
            GraphEdge(from: "sfa", to: "sf3", kind: .merge, style: thin),

            // Cross-branch FLOWS — neither endpoint's branch terminates.
            // Developers moved Capcom → SNK, seeding Fatal Fury while Street Fighter continues.
            GraphEdge(from: "sf1", to: "ff1", kind: .flow, style: flowDashed),
            // A mechanics influence (special-move/combo vocabulary) reaching Mortal Kombat.
            GraphEdge(from: "sf2", to: "mk1", kind: .flow, style: flowDotted),
        ]

        return Graph(nodes: nodes, edges: edges)
    }

    /// Convenience: build the laid-out graph for an orientation.
    public static func layout(orientation: Orientation) -> GraphLayout {
        GraphLayoutEngine(config: config(orientation: orientation)).layout(graph())
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// A small view that renders the sample timeline in a scroll view, used by the previews below.
struct VideoGameTimelineDemoView: View {
    let orientation: Orientation

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            GraphCanvasView(
                layout: VideoGameTimelineSample.layout(orientation: orientation),
                grid: .default
            )
            .padding(24)
        }
    }
}

/// Same sample data, but interactive: drag a lane line to relocate a whole track, drag an individual
/// node off its lane line to bend the path, or ⌃-click several nodes and align them vertically.
struct InteractiveVideoGameTimelineDemoView: View {
    let orientation: Orientation

    @StateObject private var editing = GraphCanvasEditing()
    @State private var showYears = true
    @State private var showMonths = false
    private let graph = VideoGameTimelineSample.graph()

    private var config: GraphLayoutConfig {
        VideoGameTimelineSample.config(orientation: orientation)
    }

    private var grid: GraphGridStyle {
        GraphGridStyle(
            years: .init(isVisible: showYears, color: .slate.opacity(0.32), width: 1),
            months: .init(isVisible: showMonths, color: .slate.opacity(0.14), width: 0.5)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button("Align Selected Vertically") {
                    editing.alignSelectedVertically(in: graph, config: config)
                }
                .disabled(!editing.hasAlignableSelection)

                Text("\(editing.selection.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 4) {
                    Button("−") { editing.zoomOut() }
                    Text("\(Int((editing.zoom * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 44)
                    Button("+") { editing.zoomIn() }
                }

                Toggle("Years", isOn: $showYears)
                Toggle("Months", isOn: $showMonths)

                Button("Reset") { editing.reset() }
                    .disabled(editing.laneOffsets.isEmpty && editing.nodeOffsets.isEmpty && editing.selection.isEmpty)
            }
            .toggleStyle(.checkbox)
            .padding(.horizontal)

            Text("Drag a lane line to move a track · drag a node off its lane to bend · ⌃-click nodes to select · pinch or ± to zoom time")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal)

            ScrollView([.vertical, .horizontal]) {
                InteractiveGraphCanvasView(graph: graph, config: config, editing: editing, grid: grid)
                    .padding(24)
            }
        }
    }
}

#Preview("Timeline — drag & align (⌃-click + Align)") {
    InteractiveVideoGameTimelineDemoView(orientation: .horizontal)
        .frame(width: 600, height: 360)
}

#Preview("Timeline — horizontal (time →)") {
    VideoGameTimelineDemoView(orientation: .horizontal)
        .frame(width: 560, height: 280)
}

#Preview("Timeline — vertical (time ↓)") {
    VideoGameTimelineDemoView(orientation: .vertical)
        .frame(width: 380, height: 560)
}
#endif
