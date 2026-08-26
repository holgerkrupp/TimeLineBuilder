import CoreGraphics

/// A translucent, labeled background band spanning the lanes of one cluster, in canvas coordinates.
///
/// A cluster occupying several *contiguous* lanes yields a single band covering all of them; a gap
/// in lane indices (a non-cluster lane wedged in between) splits it into one band per contiguous run.
public struct ClusterBand: Identifiable, Sendable {
    public let id: String
    /// The cluster key — also the band's display title.
    public let cluster: String
    public let rect: CGRect
    public let color: GraphColor
    /// The lane indices this band spans, ascending.
    public let lanes: [Int]
    /// The ids of the nodes in this band — the cluster's own nodes, which move together when a host
    /// lets the user drag the whole cluster by its band. Dragging these (rather than the lanes) is what
    /// lets one cluster move independently even when several clusters are packed onto the same lanes.
    public let nodeIDs: [String]

    public init(id: String, cluster: String, rect: CGRect, color: GraphColor, lanes: [Int], nodeIDs: [String] = []) {
        self.id = id
        self.cluster = cluster
        self.rect = rect
        self.color = color
        self.lanes = lanes
        self.nodeIDs = nodeIDs
    }
}

/// Computes cluster background bands from a laid-out graph. Pure geometry over `GraphLayout`, so any
/// host can group lanes (by company, team, category…) without reimplementing the rect math; the host
/// supplies only the node→cluster mapping and the per-cluster color.
public enum ClusterBandLayout {
    /// - Parameters:
    ///   - layout: the positioned nodes/edges to band.
    ///   - config: the layout config the `layout` was produced with (for spacing/orientation).
    ///   - minimumNodeCount: clusters with fewer *total* nodes are omitted (gates on the whole
    ///     cluster, not per lane, so a cluster spread one-event-per-lane is kept or dropped as a unit).
    ///   - clusterForNode: the cluster key for a node; return `""` to leave the node ungrouped.
    ///   - colorForCluster: the band color for a cluster, given its index in sorted-cluster order.
    public static func bands(
        layout: GraphLayout,
        config: GraphLayoutConfig,
        minimumNodeCount: Int = 1,
        clusterForNode: (PositionedNode) -> String,
        colorForCluster: (_ cluster: String, _ index: Int) -> GraphColor
    ) -> [ClusterBand] {
        let nodesByCluster = layout.nodes.reduce(into: [String: [PositionedNode]]()) { result, node in
            let cluster = clusterForNode(node)
            guard !cluster.isEmpty else { return }
            result[cluster, default: []].append(node)
        }
        let clusters = nodesByCluster.keys.sorted()
        guard !clusters.isEmpty else { return [] }

        return clusters.enumerated().flatMap { index, cluster -> [ClusterBand] in
            let nodes = nodesByCluster[cluster] ?? []
            guard nodes.count >= minimumNodeCount else { return [ClusterBand]() }
            let color = colorForCluster(cluster, index)
            return contiguousLaneRuns(for: nodes).enumerated().compactMap { runIndex, runNodes in
                guard let rect = bandRect(for: runNodes, config: config, layout: layout) else { return nil }
                let lanes = Set(runNodes.map(\.lane)).sorted()
                return ClusterBand(id: "\(cluster)#\(runIndex)", cluster: cluster, rect: rect, color: color, lanes: lanes, nodeIDs: runNodes.map(\.id))
            }
        }
    }

    /// Splits a cluster's nodes into maximal runs of consecutive lane indices. Each run becomes one
    /// band that spans across its lanes, so cluster-mates sitting next to each other read as a single
    /// group rather than a separate background per lane.
    private static func contiguousLaneRuns(for nodes: [PositionedNode]) -> [[PositionedNode]] {
        let byLane = Dictionary(grouping: nodes, by: \.lane).sorted { $0.key < $1.key }
        var runs: [[PositionedNode]] = []
        var current: [PositionedNode] = []
        var previousLane: Int?
        for (lane, laneNodes) in byLane {
            if let previous = previousLane, lane != previous + 1, !current.isEmpty {
                runs.append(current)
                current = []
            }
            current.append(contentsOf: laneNodes)
            previousLane = lane
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    private static func bandRect(for nodes: [PositionedNode], config: GraphLayoutConfig, layout: GraphLayout) -> CGRect? {
        guard !nodes.isEmpty else { return nil }

        let crossValues = nodes.map { cross(of: $0.point, orientation: config.orientation) }
        let axisValues = nodes.map { axis(of: $0.point, orientation: config.orientation) }
        guard
            let minCross = crossValues.min(),
            let maxCross = crossValues.max(),
            let minAxis = axisValues.min(),
            let maxAxis = axisValues.max()
        else { return nil }

        let maxNodeHalfSize = nodes.map { $0.node.style.size / 2 }.max() ?? 6
        let axisSpan = maxAxis - minAxis
        let crossPadding = paddingForCrossAxis(nodeHalfSize: maxNodeHalfSize, config: config)
        let axisPadding = padding(forAxisSpan: axisSpan, nodeCount: nodes.count, nodeHalfSize: maxNodeHalfSize, config: config)
        let lowCross = max(0, minCross - crossPadding)
        let highCross = min(crossExtent(config: config, layout: layout), maxCross + crossPadding)
        let lowAxis = max(0, minAxis - axisPadding)
        let highAxis = min(axisExtent(config: config, layout: layout), maxAxis + axisPadding)

        switch config.orientation {
        case .horizontal:
            return CGRect(x: lowAxis, y: lowCross, width: max(1, highAxis - lowAxis), height: max(1, highCross - lowCross))
        case .vertical:
            return CGRect(x: lowCross, y: lowAxis, width: max(1, highCross - lowCross), height: max(1, highAxis - lowAxis))
        }
    }

    private static func paddingForCrossAxis(nodeHalfSize: CGFloat, config: GraphLayoutConfig) -> CGFloat {
        let padding = max(nodeHalfSize + 4, 8)
        let maxPadding = max(8, config.laneSpacing * 0.25)
        return min(padding, maxPadding)
    }

    private static func padding(forAxisSpan span: CGFloat, nodeCount: Int, nodeHalfSize: CGFloat, config: GraphLayoutConfig) -> CGFloat {
        if nodeCount <= 1 {
            return max(nodeHalfSize + 10, 18)
        }
        if span < config.laneSpacing {
            return max(nodeHalfSize + 12, 22)
        }
        return min(max(config.axisInset * 0.55, 28), 44)
    }

    private static func axisExtent(config: GraphLayoutConfig, layout: GraphLayout) -> CGFloat {
        config.orientation == .vertical ? layout.contentSize.height : layout.contentSize.width
    }

    private static func crossExtent(config: GraphLayoutConfig, layout: GraphLayout) -> CGFloat {
        config.orientation == .vertical ? layout.contentSize.width : layout.contentSize.height
    }

    private static func axis(of point: CGPoint, orientation: Orientation) -> CGFloat {
        orientation == .vertical ? point.y : point.x
    }

    private static func cross(of point: CGPoint, orientation: Orientation) -> CGFloat {
        orientation == .vertical ? point.x : point.y
    }
}
