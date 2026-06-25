import CoreGraphics

/// An extensible node glyph. New shapes (diamond, triangle, ring, …) conform to this protocol and the
/// renderer draws them without modification — it only ever asks for a `CGPath`.
///
/// `CGPath` (not SwiftUI's `Path`) keeps shapes usable from the SwiftUI-free model layer; the renderer
/// wraps the returned path in `Path(cgPath:)`.
public protocol NodeShape: Sendable {
    /// A closed path for the glyph, centered on `center`, sized to fit within a `size`×`size` box.
    func path(center: CGPoint, size: CGFloat) -> CGPath
}

/// A filled circle — the default, matching the git renderer's dots.
public struct CircleShape: NodeShape {
    public init() {}

    public func path(center: CGPoint, size: CGFloat) -> CGPath {
        let radius = size / 2
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: size, height: size)
        return CGPath(ellipseIn: rect, transform: nil)
    }
}

/// A square (optionally rounded).
public struct SquareShape: NodeShape {
    public var cornerRadius: CGFloat

    public init(cornerRadius: CGFloat = 0) {
        self.cornerRadius = cornerRadius
    }

    public func path(center: CGPoint, size: CGFloat) -> CGPath {
        let radius = size / 2
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: size, height: size)
        if cornerRadius > 0 {
            return CGPath(
                roundedRect: rect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
        }
        return CGPath(rect: rect, transform: nil)
    }
}

/// Visual description of a node: its glyph, size, and fill/stroke colors.
///
/// A `nil` fill means "use the node's lane color", so callers only override when they want something
/// specific. Stroke defaults to a subtle dark outline.
public struct NodeStyle: Sendable {
    public var shape: any NodeShape
    public var size: CGFloat
    public var fill: GraphColor?
    public var stroke: GraphColor?
    public var strokeWidth: CGFloat

    public init(
        shape: any NodeShape = CircleShape(),
        size: CGFloat = 11,
        fill: GraphColor? = nil,
        stroke: GraphColor? = .nodeStroke,
        strokeWidth: CGFloat = 1.2
    ) {
        self.shape = shape
        self.size = size
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
    }
}
