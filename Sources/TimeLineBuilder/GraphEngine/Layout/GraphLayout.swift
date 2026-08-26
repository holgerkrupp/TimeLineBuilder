import Foundation
import CoreGraphics

/// The linear mapping between time and the axis coordinate that a time-proportional layout used.
///
/// Exposed so callers can place time-aligned decorations (e.g. a year/month background grid) on the
/// same scale as the nodes. It is `nil` for ordinal (`.uniform`) layouts, which have no time scale.
public struct TimeAxisScale: Sendable {
    /// The time that maps to `axisInset` (the earliest node's timestamp).
    public var reference: Date
    public var pointsPerSecond: CGFloat
    public var axisInset: CGFloat

    public init(reference: Date, pointsPerSecond: CGFloat, axisInset: CGFloat) {
        self.reference = reference
        self.pointsPerSecond = pointsPerSecond
        self.axisInset = axisInset
    }

    /// The axis coordinate (the time direction) for a given date.
    public func axisPosition(for date: Date) -> CGFloat {
        axisInset + CGFloat(date.timeIntervalSince(reference)) * pointsPerSecond
    }

    /// The date at a given axis coordinate — the inverse of `axisPosition(for:)`.
    public func date(forAxis position: CGFloat) -> Date {
        reference.addingTimeInterval(Double((position - axisInset) / pointsPerSecond))
    }

    /// Axis positions of every `component` boundary (e.g. `.year` or `.month`) visible within
    /// `[0, axisLength]`, in ascending order. Used to draw background grid lines.
    public func gridPositions(
        component: Calendar.Component,
        axisLength: CGFloat,
        dateRange: ClosedRange<Date>? = nil,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> [CGFloat] {
        guard pointsPerSecond > 0, axisLength > 0 else { return [] }
        let startDate = dateRange?.lowerBound ?? date(forAxis: 0)
        let endDate = dateRange?.upperBound ?? date(forAxis: axisLength)
        guard endDate > startDate else { return [] }
        guard var boundary = calendar.dateInterval(of: component, for: startDate)?.start else { return [] }
        if boundary < startDate {
            boundary = calendar.date(byAdding: component, value: 1, to: boundary) ?? boundary
        }

        var positions: [CGFloat] = []
        var iterations = 0
        while boundary <= endDate && iterations < 100_000 {
            let position = axisPosition(for: boundary)
            if position >= -0.001 && position <= axisLength + 0.001 {
                positions.append(position)
            }
            guard let next = calendar.date(byAdding: component, value: 1, to: boundary) else { break }
            boundary = next
            iterations += 1
        }
        return positions
    }
}

/// A node with its resolved position, lane, and lane color. The original `GraphNode` is carried along
/// so the renderer can read its style and label without a second lookup.
public struct PositionedNode: Identifiable, Sendable {
    public var id: String { node.id }
    public var node: GraphNode
    public var lane: Int
    public var point: CGPoint
    /// The lane's palette color, used as the default fill when the node's style doesn't override it.
    public var laneColor: GraphColor

    public init(node: GraphNode, lane: Int, point: CGPoint, laneColor: GraphColor) {
        self.node = node
        self.lane = lane
        self.point = point
        self.laneColor = laneColor
    }
}

/// An edge resolved to concrete endpoints, ready to stroke.
public struct RoutedEdge: Identifiable, Sendable {
    public var id: String
    /// Source/target node ids, carried through from the input `GraphEdge`, so a host can map a
    /// hit-tested or selected edge back to its endpoints without re-parsing `id`.
    public var sourceID: String
    public var targetID: String
    public var kind: EdgeKind
    public var style: EdgeStyle
    public var from: CGPoint
    public var to: CGPoint
    /// Resolved stroke color (style override, else the source lane color).
    public var color: GraphColor
    /// `true` for a straight along-axis segment (same-lane continuation); `false` routes as a bezier.
    public var isStraight: Bool

    public init(
        id: String,
        sourceID: String,
        targetID: String,
        kind: EdgeKind,
        style: EdgeStyle,
        from: CGPoint,
        to: CGPoint,
        color: GraphColor,
        isStraight: Bool
    ) {
        self.id = id
        self.sourceID = sourceID
        self.targetID = targetID
        self.kind = kind
        self.style = style
        self.from = from
        self.to = to
        self.color = color
        self.isStraight = isStraight
    }
}

/// The complete output of the layout pass: positioned nodes, routed edges, and the canvas size.
public struct GraphLayout: Sendable {
    public var nodes: [PositionedNode]
    public var edges: [RoutedEdge]
    public var contentSize: CGSize
    public var orientation: Orientation
    /// The time scale the layout used, or `nil` for ordinal layouts.
    public var timeScale: TimeAxisScale?

    public init(
        nodes: [PositionedNode],
        edges: [RoutedEdge],
        contentSize: CGSize,
        orientation: Orientation,
        timeScale: TimeAxisScale? = nil
    ) {
        self.nodes = nodes
        self.edges = edges
        self.contentSize = contentSize
        self.orientation = orientation
        self.timeScale = timeScale
    }

    /// The length of the canvas along the time axis (height when vertical, width when horizontal).
    public var axisLength: CGFloat {
        orientation == .vertical ? contentSize.height : contentSize.width
    }

    public var timestampRange: ClosedRange<Date>? {
        let dates = nodes.compactMap(\.node.timestamp)
        guard let start = dates.min(), let end = dates.max(), end > start else { return nil }
        return start...end
    }

    public func axisPosition(of node: PositionedNode) -> CGFloat {
        orientation == .vertical ? node.point.y : node.point.x
    }

    /// Maps a date onto the final laid-out axis, not merely the raw linear time scale. This keeps
    /// date guides aligned when dense events are stretched apart by the layout's minimum gap.
    public func axisPosition(for date: Date) -> CGFloat? {
        let anchors = datedAxisAnchors
        guard let first = anchors.first, let last = anchors.last else { return nil }
        guard first.date < last.date else { return first.position }
        if date <= first.date { return first.position }
        if date >= last.date { return last.position }

        var low = first
        for high in anchors.dropFirst() {
            guard high.date >= date else {
                low = high
                continue
            }
            let interval = high.date.timeIntervalSince(low.date)
            guard interval > 0 else { return high.position }
            let fraction = date.timeIntervalSince(low.date) / interval
            return low.position + CGFloat(fraction) * (high.position - low.position)
        }
        return last.position
    }

    public func gridPositions(
        component: Calendar.Component,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> [CGFloat] {
        guard let range = timestampRange else { return [] }
        guard var boundary = calendar.dateInterval(of: component, for: range.lowerBound)?.start else { return [] }
        if boundary < range.lowerBound {
            boundary = calendar.date(byAdding: component, value: 1, to: boundary) ?? boundary
        }

        var positions: [CGFloat] = []
        var iterations = 0
        while boundary <= range.upperBound && iterations < 100_000 {
            if let position = axisPosition(for: boundary), position >= -0.001, position <= axisLength + 0.001 {
                positions.append(position)
            }
            guard let next = calendar.date(byAdding: component, value: 1, to: boundary) else { break }
            boundary = next
            iterations += 1
        }
        return positions
    }

    private var datedAxisAnchors: [(date: Date, position: CGFloat)] {
        nodes
            .compactMap { node -> (date: Date, position: CGFloat)? in
                guard let date = node.node.timestamp else { return nil }
                return (date, axisPosition(of: node))
            }
            .sorted {
                if $0.date == $1.date { return $0.position < $1.position }
                return $0.date < $1.date
            }
    }

    public func node(id: String) -> PositionedNode? {
        nodes.first { $0.id == id }
    }

    // MARK: - Hit testing

    /// The nearest node whose glyph is within `extraRadius` points of `point` (the node's own size is
    /// added to the tolerance), or nil. Generic geometry for any interactive host.
    public func node(at point: CGPoint, extraRadius: CGFloat = 8) -> PositionedNode? {
        var best: PositionedNode?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for node in nodes {
            let distance = hypot(node.point.x - point.x, node.point.y - point.y)
            let radius = Swift.max(node.node.style.size / 2 + extraRadius, 12)
            if distance <= radius && distance < bestDistance {
                best = node
                bestDistance = distance
            }
        }
        return best
    }

    /// The nearest edge whose segment passes within `tolerance` points of `point`, or nil. Treats the
    /// edge as the straight segment between its endpoints (a close-enough approximation for beziers).
    public func edge(near point: CGPoint, tolerance: CGFloat = 7) -> RoutedEdge? {
        var best: RoutedEdge?
        var bestDistance = tolerance
        for edge in edges {
            let distance = Self.distanceToSegment(point, edge.from, edge.to)
            if distance <= bestDistance {
                best = edge
                bestDistance = distance
            }
        }
        return best
    }

    /// Shortest distance from a point to a line segment.
    public static func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        var t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
        t = Swift.max(0, Swift.min(1, t))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
