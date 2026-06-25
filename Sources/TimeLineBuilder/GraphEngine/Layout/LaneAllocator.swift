import CoreGraphics

/// Assigns every node to a lane (the cross-axis track).
///
/// Lanes are derived from **branch chains**: a maximal run of nodes linked by `.continuation` edges.
/// Each chain becomes one branch occupying an interval on the time axis, and overlapping branches are
/// given distinct lanes by greedy interval coloring. A `pinnedLane` on any node forces its whole chain
/// onto that lane.
///
/// Because lanes come from continuation chains *only*, `.branch` / `.merge` / `.flow` edges never move a
/// node to another lane — so a flow between two branches cannot terminate either of them.
struct LaneAllocator {
    /// A run of node ids linked by continuation edges, with its axis interval.
    struct Chain {
        var nodeIDs: [String]
        var minPos: CGFloat
        var maxPos: CGFloat
        var pinnedLane: Int?
    }

    /// Returns `nodeID -> lane` for every node.
    static func allocate(
        orderedNodeIDs: [String],
        nodesByID: [String: GraphNode],
        edges: [GraphEdge],
        axisPositions: [String: CGFloat]
    ) -> [String: Int] {
        let chains = buildChains(
            orderedNodeIDs: orderedNodeIDs,
            edges: edges,
            axisPositions: axisPositions
        )
        return colorize(chains: chains, nodesByID: nodesByID)
    }

    // MARK: Chain construction

    private static func buildChains(
        orderedNodeIDs: [String],
        edges: [GraphEdge],
        axisPositions: [String: CGFloat]
    ) -> [Chain] {
        // Continuation links. If a node happens to have several continuation successors, only the first
        // keeps the lane; the rest naturally start their own chains.
        var successor: [String: String] = [:]
        var predecessor: [String: String] = [:]
        for edge in edges where edge.kind.formsContinuation {
            if successor[edge.from] == nil { successor[edge.from] = edge.to }
            if predecessor[edge.to] == nil { predecessor[edge.to] = edge.from }
        }

        var visited = Set<String>()
        var chains: [Chain] = []

        for startID in orderedNodeIDs where !visited.contains(startID) {
            // Walk back to the head of this chain (skipping nodes already consumed).
            var head = startID
            while let prev = predecessor[head], !visited.contains(prev) {
                head = prev
            }

            // Walk forward collecting the chain.
            var ids: [String] = []
            var cursor: String? = head
            while let current = cursor, !visited.contains(current) {
                visited.insert(current)
                ids.append(current)
                cursor = successor[current]
            }

            let positions = ids.compactMap { axisPositions[$0] }
            // The pin is resolved later, in `colorize`, once we have node styles.
            chains.append(
                Chain(
                    nodeIDs: ids,
                    minPos: positions.min() ?? 0,
                    maxPos: positions.max() ?? 0,
                    pinnedLane: nil
                )
            )
        }

        return chains
    }

    // MARK: Interval coloring

    private static func colorize(chains rawChains: [Chain], nodesByID: [String: GraphNode]) -> [String: Int] {
        // Resolve each chain's pin (first node in the chain that pins a lane).
        var chains = rawChains
        for index in chains.indices {
            chains[index].pinnedLane = chains[index].nodeIDs
                .compactMap { nodesByID[$0]?.pinnedLane }
                .first
        }

        // Process pinned chains first so they reserve their lanes, then unpinned chains by start time.
        let pinned = chains.filter { $0.pinnedLane != nil }
        let unpinned = chains.filter { $0.pinnedLane == nil }.sorted { $0.minPos < $1.minPos }

        // Per-lane list of occupied intervals.
        var occupancy: [Int: [(CGFloat, CGFloat)]] = [:]
        var result: [String: Int] = [:]

        func overlaps(_ interval: (CGFloat, CGFloat), inLane lane: Int) -> Bool {
            guard let intervals = occupancy[lane] else { return false }
            return intervals.contains { $0.0 <= interval.1 && interval.0 <= $0.1 }
        }

        func place(_ chain: Chain, inLane lane: Int) {
            occupancy[lane, default: []].append((chain.minPos, chain.maxPos))
            for id in chain.nodeIDs { result[id] = lane }
        }

        for chain in pinned {
            place(chain, inLane: chain.pinnedLane ?? 0)
        }

        for chain in unpinned {
            var lane = 0
            while overlaps((chain.minPos, chain.maxPos), inLane: lane) {
                lane += 1
            }
            place(chain, inLane: lane)
        }

        return result
    }
}
