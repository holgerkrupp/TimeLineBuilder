import CoreGraphics

/// Which way time flows. The model never bakes this in — the same graph renders either way.
public enum Orientation: Sendable, Hashable {
    /// Time runs top→bottom (the git-graph case). Lanes spread along x.
    case vertical
    /// Time runs left→right (the timeline case). Lanes spread along y.
    case horizontal
}

/// How distance along the time axis is determined.
public enum AxisSpacing: Sendable {
    /// Fixed pitch between consecutive nodes in sort order — a purely ordinal layout.
    case uniform(pitch: CGFloat)

    /// Distance proportional to elapsed time. `pointsPerSecond` scales the gap; `minimumGap` clamps
    /// the spacing between consecutive nodes so closely-timed events never overlap. Nodes without a
    /// timestamp fall back to `minimumGap` stepping.
    case timeProportional(pointsPerSecond: CGFloat, minimumGap: CGFloat)

    public static let uniformDefault = AxisSpacing.uniform(pitch: 56)
}

/// Everything the layout pass needs beyond the graph itself.
public struct GraphLayoutConfig: Sendable {
    public var orientation: Orientation
    public var spacing: AxisSpacing
    /// Distance between adjacent lanes on the cross axis.
    public var laneSpacing: CGFloat
    /// Padding before the first node along the time axis.
    public var axisInset: CGFloat
    /// Padding before lane 0 on the cross axis.
    public var laneInset: CGFloat
    /// Extra room reserved on the cross axis for node labels.
    public var labelAllowance: CGFloat
    /// Per-lane manual nudge along the cross axis, added to the lane's default position. This lets a
    /// caller (or an interactive drag) relocate a lane so the visual order need not match lane index.
    public var laneOffsets: [Int: CGFloat]
    /// Per-node manual nudge along the cross axis, added on top of the node's lane position. Pulling a
    /// node off its lane line bends the segments running through it. Keyed by node id.
    public var nodeOffsets: [String: CGFloat]
    /// How many lanes single-node chains (a standalone item with no continuation/sequel) are spread
    /// across when they aren't pinned. `1` keeps the classic "lowest free lane" packing, which stacks
    /// all non-overlapping singletons into lane 0. A value > 1 rotates each singleton's starting lane
    /// through `0..<width` so standalone items fan out a little instead of piling into one column.
    public var singletonStaggerWidth: Int
    public var palette: GraphPalette

    public init(
        orientation: Orientation = .vertical,
        spacing: AxisSpacing = .uniformDefault,
        laneSpacing: CGFloat = 30,
        axisInset: CGFloat = 30,
        laneInset: CGFloat = 30,
        labelAllowance: CGFloat = 150,
        laneOffsets: [Int: CGFloat] = [:],
        nodeOffsets: [String: CGFloat] = [:],
        singletonStaggerWidth: Int = 1,
        palette: GraphPalette = .default
    ) {
        self.orientation = orientation
        self.spacing = spacing
        self.laneSpacing = laneSpacing
        self.axisInset = axisInset
        self.laneInset = laneInset
        self.labelAllowance = labelAllowance
        self.laneOffsets = laneOffsets
        self.nodeOffsets = nodeOffsets
        self.singletonStaggerWidth = max(1, singletonStaggerWidth)
        self.palette = palette
    }

    /// The cross-axis coordinate for a specific node: its lane position plus any per-node offset.
    public func crossPosition(forNode id: String, lane: Int) -> CGFloat {
        crossPosition(forLane: lane) + (nodeOffsets[id] ?? 0)
    }

    /// The cross-axis coordinate for a lane, including any manual offset.
    public func crossPosition(forLane lane: Int) -> CGFloat {
        laneInset + CGFloat(lane) * laneSpacing + (laneOffsets[lane] ?? 0)
    }

    /// The default cross-axis coordinate for a lane, ignoring manual offsets.
    public func defaultCrossPosition(forLane lane: Int) -> CGFloat {
        laneInset + CGFloat(lane) * laneSpacing
    }
}
