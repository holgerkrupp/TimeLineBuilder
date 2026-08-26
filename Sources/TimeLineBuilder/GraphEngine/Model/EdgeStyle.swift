import CoreGraphics

/// Stroke pattern for an edge.
public enum LineStyle: String, Sendable, Hashable, Codable, CaseIterable {
    case solid
    case dashed
    case dotted

    /// Dash pattern to feed a stroke, scaled to the line width so dots stay round and dashes legible.
    /// An empty array means a continuous line.
    public func dashPattern(width: CGFloat) -> [CGFloat] {
        switch self {
        case .solid:
            return []
        case .dashed:
            return [width * 2.0, width * 1.6]
        case .dotted:
            // Zero-length segment + round cap renders as a dot.
            return [0.01, width * 2.2]
        }
    }
}

/// Semantic line weight; resolved to points by the renderer.
public enum LineWidth: String, Sendable, Hashable, Codable, CaseIterable {
    case thin
    case regular
    case thick

    public var points: CGFloat {
        switch self {
        case .thin: return 1.5
        case .regular: return 3
        case .thick: return 4.5
        }
    }
}

/// Visual description of an edge. A `nil` color means "derive from the source node's lane color".
public struct EdgeStyle: Sendable, Hashable, Codable {
    public var lineStyle: LineStyle
    public var width: LineWidth
    public var color: GraphColor?

    public init(
        lineStyle: LineStyle = .solid,
        width: LineWidth = .regular,
        color: GraphColor? = nil
    ) {
        self.lineStyle = lineStyle
        self.width = width
        self.color = color
    }
}
