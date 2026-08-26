#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Pure-geometry drawing helpers, carved out of gitMenu's `GitGraphCanvas` and made
/// orientation-agnostic. They take screen-space points and know nothing about the graph model.
enum GraphDrawingPrimitives {
    /// A straight stroked segment between two points.
    static func strokeLine(
        from start: CGPoint,
        to end: CGPoint,
        color: Color,
        style: StrokeStyle,
        in context: inout GraphicsContext
    ) {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        context.stroke(path, with: .color(color), style: style)
    }

    /// A bezier connector between two lanes. Mirrors gitMenu's `drawDiagonal`, but the control points
    /// are offset along the *axis* direction (time), so the S-curve works in either orientation.
    static func strokeBezier(
        from start: CGPoint,
        to end: CGPoint,
        orientation: Orientation,
        color: Color,
        style: StrokeStyle,
        in context: inout GraphicsContext
    ) {
        var path = Path()
        path.move(to: start)

        switch orientation {
        case .vertical:
            let distance = (end.y - start.y) * 0.42
            path.addCurve(
                to: end,
                control1: CGPoint(x: start.x, y: start.y + distance),
                control2: CGPoint(x: end.x, y: end.y - distance)
            )
        case .horizontal:
            let distance = (end.x - start.x) * 0.42
            path.addCurve(
                to: end,
                control1: CGPoint(x: start.x + distance, y: start.y),
                control2: CGPoint(x: end.x - distance, y: end.y)
            )
        }

        context.stroke(path, with: .color(color), style: style)
    }

    /// A background grid line spanning the full cross axis at a given position along the time axis.
    static func strokeGridLine(
        atAxis position: CGFloat,
        orientation: Orientation,
        canvasSize: CGSize,
        color: Color,
        width: CGFloat,
        in context: inout GraphicsContext
    ) {
        var path = Path()
        switch orientation {
        case .vertical:
            // Time runs down y, so a constant-time line is horizontal.
            path.move(to: CGPoint(x: 0, y: position))
            path.addLine(to: CGPoint(x: canvasSize.width, y: position))
        case .horizontal:
            // Time runs along x, so a constant-time line is vertical.
            path.move(to: CGPoint(x: position, y: 0))
            path.addLine(to: CGPoint(x: position, y: canvasSize.height))
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width))
    }

    /// Fills a node glyph and optionally outlines it — the generalized form of gitMenu's dot rendering.
    static func drawNode(
        path cgPath: CGPath,
        fill: Color,
        stroke: Color?,
        strokeWidth: CGFloat,
        in context: inout GraphicsContext
    ) {
        let path = Path(cgPath)
        context.fill(path, with: .color(fill))
        if let stroke {
            context.stroke(path, with: .color(stroke), lineWidth: strokeWidth)
        }
    }
}

extension Color {
    /// Bridges the model's platform-neutral `GraphColor` into SwiftUI.
    public init(_ graphColor: GraphColor) {
        self.init(
            .sRGB,
            red: graphColor.red,
            green: graphColor.green,
            blue: graphColor.blue,
            opacity: graphColor.opacity
        )
    }
}

extension GraphColor {
    /// Resolves a SwiftUI `Color` into a platform-neutral `GraphColor` (sRGB). Lets a host bind a
    /// `ColorPicker` directly to model colors.
    public init(_ color: Color) {
        #if os(macOS)
        let native = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.black
        #else
        let native = UIColor(color)
        #endif
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        native.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }
}
#endif
