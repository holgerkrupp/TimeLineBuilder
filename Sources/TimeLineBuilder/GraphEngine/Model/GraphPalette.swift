import Foundation

/// A platform-neutral RGBA color used throughout the model and layout layers.
///
/// The model deliberately avoids importing SwiftUI so it stays usable in any context. The rendering
/// layer converts `GraphColor` into a SwiftUI `Color` at draw time.
public struct GraphColor: Hashable, Sendable, Codable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    /// Returns a copy of the color with a different opacity.
    public func opacity(_ opacity: Double) -> GraphColor {
        GraphColor(red: red, green: green, blue: blue, opacity: opacity)
    }
}

extension GraphColor {
    // Carved out of gitMenu's `GitLaneColor` palette so the visual identity is preserved while the
    // colors are no longer tied to git semantics.
    public static let main = GraphColor(red: 0.27, green: 0.56, blue: 1.0)
    public static let violet = GraphColor(red: 0.69, green: 0.36, blue: 0.97)
    public static let green = GraphColor(red: 0.50, green: 0.85, blue: 0.36)
    public static let amber = GraphColor(red: 1.0, green: 0.69, blue: 0.20)
    public static let slate = GraphColor(red: 0.48, green: 0.55, blue: 0.63)

    /// Default stroke applied around node shapes.
    public static let nodeStroke = GraphColor(red: 0, green: 0, blue: 0, opacity: 0.55)
}

/// Maps lane indices to colors, cycling through a fixed set the way the git renderer did.
public struct GraphPalette: Sendable, Hashable, Codable {
    public var laneColors: [GraphColor]

    public init(laneColors: [GraphColor] = GraphPalette.defaultLaneColors) {
        self.laneColors = laneColors
    }

    /// Stable color for a lane. Negative and out-of-range lanes wrap, never crash.
    public func color(forLane lane: Int) -> GraphColor {
        guard !laneColors.isEmpty else { return .main }
        let count = laneColors.count
        let index = ((lane % count) + count) % count
        return laneColors[index]
    }

    public static let defaultLaneColors: [GraphColor] = [.main, .violet, .green, .amber, .slate]
    public static let `default` = GraphPalette()
}
