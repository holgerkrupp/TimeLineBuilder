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
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> [CGFloat] {
        guard pointsPerSecond > 0, axisLength > 0 else { return [] }
        let startDate = date(forAxis: 0)
        let endDate = date(forAxis: axisLength)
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
        kind: EdgeKind,
        style: EdgeStyle,
        from: CGPoint,
        to: CGPoint,
        color: GraphColor,
        isStraight: Bool
    ) {
        self.id = id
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

    public func node(id: String) -> PositionedNode? {
        nodes.first { $0.id == id }
    }
}
