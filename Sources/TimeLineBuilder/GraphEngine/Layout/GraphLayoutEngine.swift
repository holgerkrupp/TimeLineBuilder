import Foundation
import CoreGraphics

/// Turns a `Graph` + `GraphLayoutConfig` into a concrete `GraphLayout`.
///
/// The pass is: order nodes along the time axis → place them (uniform or time-proportional) → allocate
/// lanes from continuation chains → map (axis, cross) to screen points for the chosen orientation →
/// route edges.
public struct GraphLayoutEngine {
    public var config: GraphLayoutConfig

    public init(config: GraphLayoutConfig = GraphLayoutConfig()) {
        self.config = config
    }

    public func layout(_ graph: Graph) -> GraphLayout {
        let nodesByID = graph.nodesByID()
        var inputIndex: [String: Int] = [:]
        for (index, node) in graph.nodes.enumerated() { inputIndex[node.id] = index }

        let topoRank = topologicalRank(nodes: graph.nodes, edges: graph.edges, inputIndex: inputIndex)
        let orderedIDs = orderNodes(graph.nodes, topoRank: topoRank, inputIndex: inputIndex)

        let timeScale = makeTimeScale(forOrderedIDs: orderedIDs, nodesByID: nodesByID)
        let axisPositions = axisPositions(forOrderedIDs: orderedIDs, nodesByID: nodesByID, timeScale: timeScale)
        let lanes = LaneAllocator.allocate(
            orderedNodeIDs: orderedIDs,
            nodesByID: nodesByID,
            edges: graph.edges,
            axisPositions: axisPositions,
            singletonStaggerWidth: config.singletonStaggerWidth
        )

        // Resolve node positions.
        var positioned: [PositionedNode] = []
        var pointByID: [String: CGPoint] = [:]
        var laneByID: [String: Int] = [:]
        var maxCross: CGFloat = 0
        var maxAxis: CGFloat = 0

        for id in orderedIDs {
            guard let node = nodesByID[id] else { continue }
            let lane = lanes[id] ?? 0
            let axis = axisPositions[id] ?? config.axisInset
            // Cross position including any manual lane offset *and* per-node offset, so dragged lanes
            // and nodes pulled off their lane line are both honored here.
            let cross = config.crossPosition(forNode: id, lane: lane)
            let point = point(axis: axis, cross: cross)
            let color = config.palette.color(forLane: lane)

            positioned.append(PositionedNode(node: node, lane: lane, point: point, laneColor: color))
            pointByID[id] = point
            laneByID[id] = lane
            maxCross = max(maxCross, cross)
            maxAxis = max(maxAxis, axis)
        }

        // Route edges.
        var routed: [RoutedEdge] = []
        for edge in graph.edges {
            guard let from = pointByID[edge.from], let to = pointByID[edge.to] else { continue }
            let sourceLane = laneByID[edge.from] ?? 0
            let color = edge.style.color ?? config.palette.color(forLane: sourceLane)
            let sameLane = laneByID[edge.from] == laneByID[edge.to]
            let isStraight = edge.kind == .continuation && sameLane
            routed.append(
                RoutedEdge(
                    id: edge.id,
                    sourceID: edge.from,
                    targetID: edge.to,
                    kind: edge.kind,
                    style: edge.style,
                    from: from,
                    to: to,
                    color: color,
                    isStraight: isStraight
                )
            )
        }

        let contentSize = contentSize(maxAxis: maxAxis, maxCross: maxCross)
        return GraphLayout(
            nodes: positioned,
            edges: routed,
            contentSize: contentSize,
            orientation: config.orientation,
            timeScale: timeScale
        )
    }

    // MARK: Ordering

    /// Kahn topological ranking over all edges (which all point forward in time, earlier→later).
    /// Cyclic or unreachable nodes fall back to their input order.
    private func topologicalRank(nodes: [GraphNode], edges: [GraphEdge], inputIndex: [String: Int]) -> [String: Int] {
        var indegree: [String: Int] = [:]
        var adjacency: [String: [String]] = [:]
        for node in nodes { indegree[node.id] = 0 }
        for edge in edges where indegree[edge.from] != nil && indegree[edge.to] != nil {
            adjacency[edge.from, default: []].append(edge.to)
            indegree[edge.to, default: 0] += 1
        }

        // Seed with all indegree-0 nodes, processed in input order for determinism.
        var queue = nodes.map(\.id).filter { indegree[$0] == 0 }
        queue.sort { (inputIndex[$0] ?? 0) < (inputIndex[$1] ?? 0) }

        var rank: [String: Int] = [:]
        var next = 0
        var head = 0
        while head < queue.count {
            let id = queue[head]; head += 1
            rank[id] = next; next += 1
            for neighbor in (adjacency[id] ?? []).sorted(by: { (inputIndex[$0] ?? 0) < (inputIndex[$1] ?? 0) }) {
                indegree[neighbor, default: 0] -= 1
                if indegree[neighbor] == 0 { queue.append(neighbor) }
            }
        }

        // Any nodes left unranked (cycles) get ranks after the rest, by input order.
        for node in nodes where rank[node.id] == nil {
            rank[node.id] = next; next += 1
        }
        return rank
    }

    /// A total order along the time axis. Timestamped nodes sort by time even when some imported rows
    /// have no date; undated nodes fall back to ordinal, topology, then input order after dated nodes.
    private func orderNodes(_ nodes: [GraphNode], topoRank: [String: Int], inputIndex: [String: Int]) -> [String] {
        func fallbackLess(_ a: GraphNode, _ b: GraphNode) -> Bool {
            if let oa = a.ordinal, let ob = b.ordinal, oa != ob { return oa < ob }
            let ra = topoRank[a.id] ?? 0, rb = topoRank[b.id] ?? 0
            if ra != rb { return ra < rb }
            return (inputIndex[a.id] ?? 0) < (inputIndex[b.id] ?? 0)
        }

        return nodes.sorted { a, b in
            switch (a.timestamp, b.timestamp) {
            case let (ta?, tb?):
                if ta != tb { return ta < tb }
                return fallbackLess(a, b)
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return fallbackLess(a, b)
            }
        }.map(\.id)
    }

    // MARK: Axis placement

    /// The time scale for the layout, or `nil` unless spacing is time-proportional and at least one
    /// node is timestamped.
    private func makeTimeScale(forOrderedIDs orderedIDs: [String], nodesByID: [String: GraphNode]) -> TimeAxisScale? {
        guard case let .timeProportional(pointsPerSecond, _) = config.spacing else { return nil }
        guard let reference = orderedIDs.lazy.compactMap({ nodesByID[$0]?.timestamp }).first else { return nil }
        return TimeAxisScale(reference: reference, pointsPerSecond: pointsPerSecond, axisInset: config.axisInset)
    }

    private func axisPositions(
        forOrderedIDs orderedIDs: [String],
        nodesByID: [String: GraphNode],
        timeScale: TimeAxisScale?
    ) -> [String: CGFloat] {
        switch config.spacing {
        case let .uniform(pitch):
            var result: [String: CGFloat] = [:]
            for (index, id) in orderedIDs.enumerated() {
                result[id] = config.axisInset + CGFloat(index) * pitch
            }
            return result

        case let .timeProportional(_, minimumGap):
            var result: [String: CGFloat] = [:]
            var lastPos: CGFloat?
            for id in orderedIDs {
                // Raw (unclamped) position straight off the time scale; the min-gap clamp follows.
                let raw = (nodesByID[id]?.timestamp).flatMap { timeScale?.axisPosition(for: $0) }
                let floorPos = lastPos.map { $0 + minimumGap } ?? config.axisInset
                let position = max(raw ?? floorPos, floorPos)
                result[id] = position
                lastPos = position
            }
            return result
        }
    }

    // MARK: Geometry

    /// The single orientation-aware mapping. Everything else works in (axis, cross) space.
    private func point(axis: CGFloat, cross: CGFloat) -> CGPoint {
        switch config.orientation {
        case .vertical:
            return CGPoint(x: cross, y: axis)
        case .horizontal:
            return CGPoint(x: axis, y: cross)
        }
    }

    private func contentSize(maxAxis: CGFloat, maxCross: CGFloat) -> CGSize {
        let axisExtent = maxAxis + config.axisInset
        // Derived from the actual furthest lane (offsets included) so a dragged lane is never clipped.
        let crossExtent = maxCross + config.laneInset + config.labelAllowance
        switch config.orientation {
        case .vertical:
            return CGSize(width: crossExtent, height: axisExtent)
        case .horizontal:
            return CGSize(width: axisExtent, height: crossExtent)
        }
    }
}
