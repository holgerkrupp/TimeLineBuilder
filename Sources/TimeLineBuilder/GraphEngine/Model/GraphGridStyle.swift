import CoreGraphics

/// Styling for an optional background grid drawn along the time axis. The grid only renders for
/// time-proportional layouts (where a `TimeAxisScale` exists); ordinal layouts have no time scale.
///
/// Year and month lines are configured independently, each with its own visibility, color, and width,
/// so a caller can show, say, faint month lines under bolder year lines — or only years.
public struct GraphGridStyle: Sendable, Hashable, Codable {
    /// One level of the grid (years or months).
    public struct Line: Sendable, Hashable, Codable {
        public var isVisible: Bool
        public var color: GraphColor
        public var width: CGFloat

        public init(isVisible: Bool, color: GraphColor, width: CGFloat) {
            self.isVisible = isVisible
            self.color = color
            self.width = width
        }
    }

    public var years: Line
    public var months: Line

    public init(years: Line, months: Line) {
        self.years = years
        self.months = months
    }

    /// Year lines on (subtle slate), month lines off. A sensible starting point for a decade-spanning
    /// timeline, where month lines would otherwise be very dense.
    public static let `default` = GraphGridStyle(
        years: Line(isVisible: true, color: .slate.opacity(0.30), width: 1),
        months: Line(isVisible: false, color: .slate.opacity(0.12), width: 0.5)
    )

    /// Both year and month lines visible.
    public static let yearsAndMonths = GraphGridStyle(
        years: Line(isVisible: true, color: .slate.opacity(0.32), width: 1),
        months: Line(isVisible: true, color: .slate.opacity(0.12), width: 0.5)
    )
}
