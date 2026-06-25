// TimeLineBuilder
//
// A domain-agnostic graph-layout & rendering engine.
//
// The engine is split into three layers:
//
//   * `GraphEngine/Model`  – a real graph model (nodes, edges, edge semantics, styling).
//                            Pure Foundation/CoreGraphics, no SwiftUI, no git.
//   * `GraphEngine/Layout` – a layout pass turning the model + a config into concrete
//                            positions (variable / time-based spacing, lane allocation,
//                            orientation). Pure Foundation/CoreGraphics.
//   * `GraphEngine/Rendering` – a SwiftUI `Canvas` renderer that consumes the layout output.
//                            Gated behind `#if canImport(SwiftUI)`.
//
// The same model can describe a git commit graph or a decades-spanning timeline, and can be
// rendered either vertically (time top→bottom) or horizontally (time left→right).
//
// See `GraphEngine/Demo/VideoGameTimelineDemo.swift` for a worked example.
