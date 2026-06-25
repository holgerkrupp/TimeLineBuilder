/// A directed relationship between two nodes, referenced by node id.
///
/// The `kind` carries the semantics (continuation / branch / merge / flow) that the layout pass uses
/// to decide routing and lane behavior; `style` carries the visual treatment.
public struct GraphEdge: Identifiable, Sendable {
    public var from: String
    public var to: String
    public var kind: EdgeKind
    public var style: EdgeStyle

    public var id: String { "\(from)->\(to)#\(kind)" }

    public init(
        from: String,
        to: String,
        kind: EdgeKind,
        style: EdgeStyle = EdgeStyle()
    ) {
        self.from = from
        self.to = to
        self.kind = kind
        self.style = style
    }
}
