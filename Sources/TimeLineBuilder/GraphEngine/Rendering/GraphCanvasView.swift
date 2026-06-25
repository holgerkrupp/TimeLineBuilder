#if canImport(SwiftUI)
import SwiftUI

/// Renders a `GraphLayout` with a SwiftUI `Canvas`, consuming the per-node and per-edge style
/// descriptors. It is the only place the engine touches SwiftUI; all positions and semantics are
/// already resolved by the layout pass.
public struct GraphCanvasView: View {
    public let layout: GraphLayout
    /// Optional background grid (year/month lines). Drawn only when the layout has a time scale.
    public var grid: GraphGridStyle?
    /// Font used for node labels.
    public var labelFont: Font
    /// Color used for node labels.
    public var labelColor: Color
    /// Gap between a node glyph and its label.
    public var labelPadding: CGFloat

    public init(
        layout: GraphLayout,
        grid: GraphGridStyle? = nil,
        labelFont: Font = .system(size: 11, weight: .medium),
        labelColor: Color = .primary,
        labelPadding: CGFloat = 8
    ) {
        self.layout = layout
        self.grid = grid
        self.labelFont = labelFont
        self.labelColor = labelColor
        self.labelPadding = labelPadding
    }

    public var body: some View {
        Canvas { context, size in
            // Background grid, behind everything.
            drawGrid(in: &context, size: size)
            // Edges next so nodes sit on top.
            for edge in layout.edges {
                draw(edge, in: &context)
            }
            for node in layout.nodes {
                draw(node, in: &context)
            }
            for node in layout.nodes {
                drawLabel(node, in: &context)
            }
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height)
    }

    private func drawGrid(in context: inout GraphicsContext, size: CGSize) {
        guard let grid, let scale = layout.timeScale else { return }
        let axisLength = layout.orientation == .vertical ? size.height : size.width

        // Months first so year lines sit on top where they coincide (Jan 1).
        if grid.months.isVisible {
            for position in scale.gridPositions(component: .month, axisLength: axisLength) {
                GraphDrawingPrimitives.strokeGridLine(
                    atAxis: position,
                    orientation: layout.orientation,
                    canvasSize: size,
                    color: Color(grid.months.color),
                    width: grid.months.width,
                    in: &context
                )
            }
        }
        if grid.years.isVisible {
            for position in scale.gridPositions(component: .year, axisLength: axisLength) {
                GraphDrawingPrimitives.strokeGridLine(
                    atAxis: position,
                    orientation: layout.orientation,
                    canvasSize: size,
                    color: Color(grid.years.color),
                    width: grid.years.width,
                    in: &context
                )
            }
        }
    }

    private func draw(_ edge: RoutedEdge, in context: inout GraphicsContext) {
        let lineWidth = edge.style.width.points
        let style = StrokeStyle(
            lineWidth: lineWidth,
            lineCap: .round,
            lineJoin: .round,
            dash: edge.style.lineStyle.dashPattern(width: lineWidth)
        )
        let color = Color(edge.color)

        if edge.isStraight {
            GraphDrawingPrimitives.strokeLine(
                from: edge.from,
                to: edge.to,
                color: color,
                style: style,
                in: &context
            )
        } else {
            GraphDrawingPrimitives.strokeBezier(
                from: edge.from,
                to: edge.to,
                orientation: layout.orientation,
                color: color,
                style: style,
                in: &context
            )
        }
    }

    private func draw(_ node: PositionedNode, in context: inout GraphicsContext) {
        let style = node.node.style
        let fill = style.fill ?? node.laneColor
        let cgPath = style.shape.path(center: node.point, size: style.size)
        GraphDrawingPrimitives.drawNode(
            path: cgPath,
            fill: Color(fill),
            stroke: style.stroke.map(Color.init),
            strokeWidth: style.strokeWidth,
            in: &context
        )
    }

    private func drawLabel(_ node: PositionedNode, in context: inout GraphicsContext) {
        guard let label = node.node.label, !label.isEmpty else { return }

        var text = context.resolve(Text(label).font(labelFont))
        text.shading = .color(labelColor)
        let halfSize = node.node.style.size / 2

        // Label sits off-axis so it reads in either orientation: trailing the node when time runs
        // vertically, below the node when time runs horizontally.
        switch layout.orientation {
        case .vertical:
            let anchorPoint = CGPoint(x: node.point.x + halfSize + labelPadding, y: node.point.y)
            context.draw(text, at: anchorPoint, anchor: .leading)
        case .horizontal:
            let anchorPoint = CGPoint(x: node.point.x, y: node.point.y + halfSize + labelPadding)
            context.draw(text, at: anchorPoint, anchor: .top)
        }
    }
}
#endif
