import Testing
import Foundation
@testable import TimeLineBuilder

private func year(_ value: Int) -> Date {
    var components = DateComponents()
    components.year = value
    components.month = 1
    components.day = 1
    return Calendar(identifier: .gregorian).date(from: components)!
}

/// Axis coordinates of nodes in along-axis order, for an orientation.
private func axisCoordinates(_ layout: GraphLayout) -> [CGFloat] {
    let axis: (PositionedNode) -> CGFloat = layout.orientation == .vertical
        ? { $0.point.y }
        : { $0.point.x }
    return layout.nodes.map(axis).sorted()
}

private func consecutiveGaps(_ values: [CGFloat]) -> [CGFloat] {
    guard values.count > 1 else { return [] }
    return zip(values.dropFirst(), values).map { $0 - $1 }
}

@Test func timeProportionalSpacingProducesUnequalGaps() throws {
    let graph = Graph(
        nodes: [
            GraphNode(id: "a", timestamp: year(1990)),
            GraphNode(id: "b", timestamp: year(1991)),
            GraphNode(id: "c", timestamp: year(2000)),
        ],
        edges: [
            GraphEdge(from: "a", to: "b", kind: .continuation),
            GraphEdge(from: "b", to: "c", kind: .continuation),
        ]
    )
    let secondsPerYear: CGFloat = 365 * 24 * 60 * 60
    let config = GraphLayoutConfig(
        spacing: .timeProportional(pointsPerSecond: 10 / secondsPerYear, minimumGap: 4)
    )
    let layout = GraphLayoutEngine(config: config).layout(graph)

    let gaps = consecutiveGaps(axisCoordinates(layout))
    #expect(gaps.count == 2)
    // 1-year gap should be far smaller than the following 9-year gap.
    #expect(gaps[1] > gaps[0] * 5)
}

@Test func uniformSpacingProducesEqualGaps() throws {
    let graph = Graph(
        nodes: [
            GraphNode(id: "a", ordinal: 0),
            GraphNode(id: "b", ordinal: 1),
            GraphNode(id: "c", ordinal: 2),
        ],
        edges: []
    )
    let config = GraphLayoutConfig(spacing: .uniform(pitch: 50))
    let layout = GraphLayoutEngine(config: config).layout(graph)

    let gaps = consecutiveGaps(axisCoordinates(layout))
    #expect(gaps.count == 2)
    for gap in gaps {
        #expect(abs(gap - 50) < 0.001)
    }
}

@Test func flowDoesNotTerminateEitherBranch() throws {
    let layout = VideoGameTimelineSample.layout(orientation: .vertical)
    func lane(_ id: String) -> Int? { layout.node(id: id)?.lane }

    // Street Fighter spine stays on one lane across the whole span, including after the flow point.
    let sfLanes = ["sf1", "sf2", "sf3", "sf4"].compactMap(lane)
    #expect(sfLanes.count == 4)
    #expect(Set(sfLanes).count == 1)

    // Fatal Fury keeps its own lane and continues past the flow as well.
    let ffLanes = ["ff1", "ff2", "garou"].compactMap(lane)
    #expect(ffLanes.count == 3)
    #expect(Set(ffLanes).count == 1)

    // The two branches are on different lanes...
    #expect(sfLanes[0] != ffLanes[0])

    // ...and the flow edge actually crosses between them without being a straight continuation.
    let flow = layout.edges.first { $0.kind == .flow && $0.from == layout.node(id: "sf1")?.point }
    #expect(flow != nil)
    #expect(flow?.isStraight == false)

    // Both branches still have nodes dated after the flow (1991): continuity preserved.
    #expect(["sf2", "sf3", "sf4"].allSatisfy { lane($0) == sfLanes[0] })
    #expect(["ff2", "garou"].allSatisfy { lane($0) == ffLanes[0] })
}

@Test func pinnedLanesAreRespected() throws {
    let layout = VideoGameTimelineSample.layout(orientation: .horizontal)
    func lane(_ id: String) -> Int? { layout.node(id: id)?.lane }

    #expect(["sf1", "sf2", "sf3", "sf4"].allSatisfy { lane($0) == 0 })
    #expect(["ff1", "ff2", "garou"].allSatisfy { lane($0) == 1 })

    // The unpinned Mortal Kombat chain overlaps both pinned series, so it must get its own lane.
    let mkLanes = ["mk1", "mk2", "mk3"].compactMap(lane)
    #expect(Set(mkLanes).count == 1)
    #expect(mkLanes[0] != 0 && mkLanes[0] != 1)
}

@Test func orientationSwapsAxisAndCross() throws {
    let graph = VideoGameTimelineSample.graph()
    let vertical = GraphLayoutEngine(config: VideoGameTimelineSample.config(orientation: .vertical)).layout(graph)
    let horizontal = GraphLayoutEngine(config: VideoGameTimelineSample.config(orientation: .horizontal)).layout(graph)

    let vNode = vertical.node(id: "sf4")!
    let hNode = horizontal.node(id: "sf4")!
    // Vertical: time is y, lane is x. Horizontal: time is x, lane is y. The roles swap.
    #expect(vNode.point.y == hNode.point.x)
    #expect(vNode.point.x == hNode.point.y)
}

@Test func laneOffsetShiftsCrossButNotAxis() throws {
    let graph = VideoGameTimelineSample.graph()
    let base = VideoGameTimelineSample.config(orientation: .horizontal)
    let baseLayout = GraphLayoutEngine(config: base).layout(graph)

    var moved = base
    moved.laneOffsets = [1: 50] // nudge the Fatal Fury lane (lane 1) along the cross axis
    let movedLayout = GraphLayoutEngine(config: moved).layout(graph)

    // Horizontal orientation: cross = y (lane), axis = x (time).
    for id in ["ff1", "ff2", "garou"] {
        let before = baseLayout.node(id: id)!.point
        let after = movedLayout.node(id: id)!.point
        #expect(abs((after.y - before.y) - 50) < 0.001) // cross shifted by the offset
        #expect(abs(after.x - before.x) < 0.001)        // time position unchanged
    }
    // Other lanes are untouched.
    for id in ["sf1", "sf4"] {
        #expect(baseLayout.node(id: id)!.point.y == movedLayout.node(id: id)!.point.y)
    }
}

@Test func laneOffsetCanReorderPastAnotherLane() throws {
    let graph = VideoGameTimelineSample.graph()
    let config = VideoGameTimelineSample.config(orientation: .horizontal)
    let baseLayout = GraphLayoutEngine(config: config).layout(graph)

    // Mortal Kombat is auto-allocated to a higher lane index than Street Fighter (lane 0).
    let mkLane = baseLayout.node(id: "mk1")!.lane
    #expect(mkLane > 0)

    // Drag MK up so its cross sits above lane 0 — visual order no longer matches lane index.
    var moved = config
    moved.laneOffsets = [mkLane: -(CGFloat(mkLane) * config.laneSpacing) - 20]
    let movedLayout = GraphLayoutEngine(config: moved).layout(graph)

    #expect(movedLayout.node(id: "mk1")!.point.y < movedLayout.node(id: "sf1")!.point.y)
}

@Test func nodeOffsetMovesNodeOffLaneAlongCrossOnly() throws {
    let graph = VideoGameTimelineSample.graph()
    let base = VideoGameTimelineSample.config(orientation: .horizontal)
    let baseLayout = GraphLayoutEngine(config: base).layout(graph)

    var moved = base
    moved.nodeOffsets = ["sf2": 40] // pull a single Street Fighter node off its lane line
    let movedLayout = GraphLayoutEngine(config: moved).layout(graph)

    let before = baseLayout.node(id: "sf2")!.point
    let after = movedLayout.node(id: "sf2")!.point
    #expect(abs((after.y - before.y) - 40) < 0.001) // cross moved by the offset
    #expect(abs(after.x - before.x) < 0.001)        // time position unchanged

    // Its lane neighbors stay put, so the path bends at sf2.
    for id in ["sf1", "sf3", "sf4"] {
        #expect(movedLayout.node(id: id)!.point.y == baseLayout.node(id: id)!.point.y)
    }
    // The node now sits off its lane line; the lane's other nodes still share one cross.
    let laneCross = movedLayout.node(id: "sf1")!.point.y
    #expect(movedLayout.node(id: "sf2")!.point.y != laneCross)
}

@Test func nodeOffsetIsIndependentOfLaneOffset() throws {
    let graph = VideoGameTimelineSample.graph()
    var config = VideoGameTimelineSample.config(orientation: .horizontal)
    config.laneOffsets = [0: 25]
    config.nodeOffsets = ["sf2": 40]
    let layout = GraphLayoutEngine(config: config).layout(graph)

    // sf1 reflects only the lane offset; sf2 reflects lane offset + node offset (they stack).
    let sf1 = layout.node(id: "sf1")!.point.y
    let sf2 = layout.node(id: "sf2")!.point.y
    #expect(abs((sf2 - sf1) - 40) < 0.001)
}

@Test func alignSelectedNodesShareACrossCoordinate() throws {
    let graph = VideoGameTimelineSample.graph()
    let config = VideoGameTimelineSample.config(orientation: .horizontal)

    let editing = GraphCanvasEditing()
    // Two nodes that start on different lanes (different cross positions).
    editing.selection = ["sf2", "mk1"]
    let baseLayout = GraphLayoutEngine(config: config).layout(graph)
    #expect(baseLayout.node(id: "sf2")!.point.y != baseLayout.node(id: "mk1")!.point.y)

    editing.alignSelectedVertically(in: graph, config: config)

    // Re-lay-out with the resulting node offsets applied.
    var aligned = config
    aligned.nodeOffsets = editing.nodeOffsets
    let layout = GraphLayoutEngine(config: aligned).layout(graph)

    let sf2 = layout.node(id: "sf2")!.point
    let mk1 = layout.node(id: "mk1")!.point
    #expect(abs(sf2.y - mk1.y) < 0.001) // now share a cross coordinate (vertically aligned)

    // Time positions (x, the axis) are untouched by alignment.
    #expect(sf2.x == baseLayout.node(id: "sf2")!.point.x)
    #expect(mk1.x == baseLayout.node(id: "mk1")!.point.x)

    // Unselected nodes are unaffected.
    #expect(layout.node(id: "ff1")!.point.y == baseLayout.node(id: "ff1")!.point.y)
}

@Test func alignNeedsAtLeastTwoNodes() throws {
    let graph = VideoGameTimelineSample.graph()
    let config = VideoGameTimelineSample.config(orientation: .horizontal)

    let editing = GraphCanvasEditing()
    editing.selection = ["sf2"]
    editing.alignSelectedVertically(in: graph, config: config)
    #expect(editing.nodeOffsets.isEmpty) // a single selection is a no-op
}

@Test func toggleSelectionAddsAndRemoves() throws {
    let editing = GraphCanvasEditing()
    #expect(editing.hasAlignableSelection == false)
    editing.toggleSelection("a")
    editing.toggleSelection("b")
    #expect(editing.selection == ["a", "b"])
    #expect(editing.hasAlignableSelection)
    editing.toggleSelection("a") // toggles back off
    #expect(editing.selection == ["b"])
}

@Test func timeProportionalLayoutExposesTimeScaleOrdinalDoesNot() throws {
    let graph = VideoGameTimelineSample.graph()

    let timed = GraphLayoutEngine(config: VideoGameTimelineSample.config(orientation: .horizontal)).layout(graph)
    #expect(timed.timeScale != nil)

    let ordinal = GraphLayoutEngine(config: GraphLayoutConfig(spacing: .uniform(pitch: 50))).layout(graph)
    #expect(ordinal.timeScale == nil)
}

@Test func yearGridLinesAreEvenlySpacedAndAlignToTheScale() throws {
    let secondsPerYear: CGFloat = 365.25 * 24 * 60 * 60
    let pointsPerSecond: CGFloat = 16 / secondsPerYear
    let reference = year(1990)
    let scale = TimeAxisScale(reference: reference, pointsPerSecond: pointsPerSecond, axisInset: 30)

    // Cover ~5 years past the reference (the grid also spans the inset padding on both ends).
    let axisLength = scale.axisPosition(for: year(1995)) + 30
    let yearLines = scale.gridPositions(component: .year, axisLength: axisLength)

    #expect(yearLines.count >= 6) // at least 1990...1995

    // Consecutive year gaps are equal (~16 pt/year; a leap year shifts by <1pt at this scale).
    let gaps = consecutiveGaps(yearLines)
    for gap in gaps {
        #expect(abs(gap - 16) < 1.0)
    }

    // The lines align to the scale: there is a line exactly where 1990 and 1995 map.
    #expect(yearLines.contains { abs($0 - scale.axisPosition(for: year(1990))) < 0.6 })
    #expect(yearLines.contains { abs($0 - scale.axisPosition(for: year(1995))) < 0.6 })

    // Each year line maps back to Jan 1 of a year.
    let calendar = Calendar(identifier: .gregorian)
    for position in yearLines {
        let date = scale.date(forAxis: position)
        let components = calendar.dateComponents([.month, .day], from: date)
        #expect(components.month == 1)
        #expect(components.day == 1)
    }
}

@Test func monthGridIsDenserThanYearGrid() throws {
    let secondsPerYear: CGFloat = 365.25 * 24 * 60 * 60
    let scale = TimeAxisScale(reference: year(2000), pointsPerSecond: 80 / secondsPerYear, axisInset: 20)
    let axisLength = scale.axisPosition(for: year(2002)) + 20

    let years = scale.gridPositions(component: .year, axisLength: axisLength)
    let months = scale.gridPositions(component: .month, axisLength: axisLength)
    #expect(months.count > years.count)
    // Roughly 12 months per year of span.
    #expect(months.count >= 24)
}

@Test func zoomScalesTimeAxisButNotLanes() throws {
    let graph = Graph(
        nodes: [
            GraphNode(id: "a", timestamp: year(1990)),
            GraphNode(id: "b", timestamp: year(1995)),
            GraphNode(id: "c", timestamp: year(2000)),
        ],
        edges: [
            GraphEdge(from: "a", to: "b", kind: .continuation),
            GraphEdge(from: "b", to: "c", kind: .continuation),
        ]
    )
    let secondsPerYear: CGFloat = 365.25 * 24 * 60 * 60
    func config(zoom: CGFloat) -> GraphLayoutConfig {
        GraphLayoutConfig(
            orientation: .horizontal,
            spacing: .timeProportional(pointsPerSecond: (20 / secondsPerYear) * zoom, minimumGap: 4)
        )
    }

    let base = GraphLayoutEngine(config: config(zoom: 1)).layout(graph)
    let zoomed = GraphLayoutEngine(config: config(zoom: 2)).layout(graph)

    // Horizontal: axis = x. The time span doubles.
    let baseSpan = base.node(id: "c")!.point.x - base.node(id: "a")!.point.x
    let zoomedSpan = zoomed.node(id: "c")!.point.x - zoomed.node(id: "a")!.point.x
    #expect(abs(zoomedSpan - baseSpan * 2) < 0.01)

    // Cross = y. The single lane stays put — zoom doesn't move tracks.
    for id in ["a", "b", "c"] {
        #expect(base.node(id: id)!.point.y == zoomed.node(id: id)!.point.y)
    }
}

@Test func zoomClampsToBounds() throws {
    let editing = GraphCanvasEditing(minZoom: 0.5, maxZoom: 4)

    editing.setZoom(100)
    #expect(editing.zoom == 4)
    editing.setZoom(0.01)
    #expect(editing.zoom == 0.5)

    editing.resetZoom()
    #expect(editing.zoom == 1)
    editing.zoomIn(by: 2)
    #expect(editing.zoom == 2)
    editing.zoomOut(by: 2)
    #expect(editing.zoom == 1)

    // A full reset also returns zoom to 1.
    editing.setZoom(3)
    editing.reset()
    #expect(editing.zoom == 1)
}

@Test func validationCatchesDanglingEdge() throws {
    let graph = Graph(
        nodes: [GraphNode(id: "a")],
        edges: [GraphEdge(from: "a", to: "missing", kind: .flow)]
    )
    #expect(throws: GraphValidationError.danglingEdge(from: "a", to: "missing", missing: "missing")) {
        try graph.validate()
    }
}
