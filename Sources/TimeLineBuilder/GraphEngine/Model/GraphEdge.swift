/// A directed relationship between two nodes, referenced by node id.
///
/// The `kind` carries the semantics (continuation / branch / merge / flow) that the layout pass uses
/// to decide routing and lane behavior; `style` carries the visual treatment.
public struct GraphEdge: Identifiable, Sendable {
    public var from: String
    public var to: String
    public var kind: EdgeKind
    public var style: EdgeStyle
    /// Optional identity tag baked into `id` in place of the routing kind name. Lets a host give two
    /// edges that route the same way (e.g. distinct user-defined link types both drawn as `.flow`)
    /// distinct, stable ids for selection, style overrides, and removal. `nil` falls back to the kind
    /// name, preserving the default `"<from>-><to>#<kind>"` scheme.
    public var tag: String?

    public var id: String { Self.makeID(from: from, to: to, kindName: tag ?? "\(kind)") }

    public init(
        from: String,
        to: String,
        kind: EdgeKind,
        style: EdgeStyle = EdgeStyle(),
        tag: String? = nil
    ) {
        self.from = from
        self.to = to
        self.kind = kind
        self.style = style
        self.tag = tag
    }
}

extension GraphEdge {
    /// The id format the engine uses everywhere: "<from>-><to>#<kind>". Exposed so hosts can build
    /// and parse edge ids (for per-edge overlays, style overrides, selection) without guessing the
    /// scheme. Node ids are expected to contain neither "->" nor "#".
    public static func makeID(from: String, to: String, kindName: String) -> String {
        "\(from)->\(to)#\(kindName)"
    }

    public static func makeID(from: String, to: String, kind: EdgeKind) -> String {
        makeID(from: from, to: to, kindName: "\(kind)")
    }

    /// Splits an edge id back into its parts. Returns nil if `id` isn't in the expected shape.
    public static func parseID(_ id: String) -> (from: String, to: String, kind: String)? {
        guard let hash = id.lastIndex(of: "#") else { return nil }
        let endpoints = id[id.startIndex..<hash]
        let kind = String(id[id.index(after: hash)...])
        guard let arrow = endpoints.range(of: "->") else { return nil }
        let from = String(endpoints[endpoints.startIndex..<arrow.lowerBound])
        let to = String(endpoints[arrow.upperBound...])
        guard !from.isEmpty, !to.isEmpty, !kind.isEmpty else { return nil }
        return (from, to, kind)
    }
}
