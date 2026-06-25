/// The complete input to the layout engine: a set of nodes and the edges between them.
public struct Graph: Sendable {
    public var nodes: [GraphNode]
    public var edges: [GraphEdge]

    public init(nodes: [GraphNode], edges: [GraphEdge]) {
        self.nodes = nodes
        self.edges = edges
    }

    /// Node lookup by id.
    public func nodesByID() -> [String: GraphNode] {
        Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Validates referential integrity: unique node ids and edges that reference existing nodes.
    /// Throws on the first problem found so callers fail fast with a clear message.
    public func validate() throws {
        var seen = Set<String>()
        for node in nodes {
            guard seen.insert(node.id).inserted else {
                throw GraphValidationError.duplicateNodeID(node.id)
            }
        }
        for edge in edges {
            if !seen.contains(edge.from) {
                throw GraphValidationError.danglingEdge(from: edge.from, to: edge.to, missing: edge.from)
            }
            if !seen.contains(edge.to) {
                throw GraphValidationError.danglingEdge(from: edge.from, to: edge.to, missing: edge.to)
            }
        }
    }
}

public enum GraphValidationError: Error, Equatable, Sendable {
    case duplicateNodeID(String)
    case danglingEdge(from: String, to: String, missing: String)
}
