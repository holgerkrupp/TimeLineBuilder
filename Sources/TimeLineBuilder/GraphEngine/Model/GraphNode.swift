import Foundation

/// A single node/event in the graph.
///
/// Position along the time axis is driven by `timestamp` when present (and the config asks for
/// time-based spacing), otherwise by `ordinal` / topology. `pinnedLane` lets a caller force a series
/// onto a specific lane, overriding automatic allocation.
public struct GraphNode: Identifiable, Sendable {
    public var id: String

    /// Concrete time of the event. Optional — a graph may be purely ordinal.
    public var timestamp: Date?

    /// Explicit ordering hint used when no timestamps are available. Lower sorts earlier.
    public var ordinal: Int?

    /// Forces this node's branch onto a specific lane. `nil` lets the engine allocate one.
    public var pinnedLane: Int?

    /// Optional label drawn next to the node.
    public var label: String?

    public var style: NodeStyle

    public init(
        id: String,
        timestamp: Date? = nil,
        ordinal: Int? = nil,
        pinnedLane: Int? = nil,
        label: String? = nil,
        style: NodeStyle = NodeStyle()
    ) {
        self.id = id
        self.timestamp = timestamp
        self.ordinal = ordinal
        self.pinnedLane = pinnedLane
        self.label = label
        self.style = style
    }
}
