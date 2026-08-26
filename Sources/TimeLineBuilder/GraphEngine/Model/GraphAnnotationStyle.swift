import CoreGraphics

/// Visual style for graph annotations (free-text "background details" attached to nodes or edges).
/// The data — which node/edge ids carry text — lives with the host; this is only the look.
public struct GraphAnnotationStyle: Sendable, Hashable, Codable {
    public var textColor: GraphColor
    public var backgroundColor: GraphColor
    public var showBackground: Bool
    public var fontSize: Double

    public init(
        textColor: GraphColor = GraphColor(red: 0.16, green: 0.16, blue: 0.18),
        backgroundColor: GraphColor = GraphColor(red: 1.0, green: 0.96, blue: 0.70, opacity: 0.92),
        showBackground: Bool = true,
        fontSize: Double = 10
    ) {
        self.textColor = textColor
        self.backgroundColor = backgroundColor
        self.showBackground = showBackground
        self.fontSize = fontSize
    }

    public static let `default` = GraphAnnotationStyle()
}
