import AppKit
import XCTest
@testable import Dockfold

final class DockOverlayTests: XCTestCase {
    let screen = CGRect(x: -400, y: 300, width: 1200, height: 900)
    let cells = [
        DockCell(path: nil, start: 20, length: 30),
        DockCell(path: "/A.app", start: 50, length: 60),
        DockCell(path: "/B.app", start: 110, length: 60),
        DockCell(path: nil, start: 170, length: 30),
        DockCell(path: "/C.app", start: 200, length: 60)
    ]

    func group(_ tint: Tint, _ apps: String...) -> AppGroup {
        AppGroup(name: tint.rawValue, tint: tint, apps: apps.map {
            AppLink(name: $0, url: URL(fileURLWithPath: "/\($0).app"), bundleID: nil)
        })
    }

    func testRevealAndHideAtEveryEdge() throws {
        let groups = [group(.violet,"A","B"),group(.mint,"C")]
        for edge in [DockEdge.left, .right, .bottom] {
            var previous: DockBand?
            for depth: CGFloat in [0, 1, 12, 36, 61, 82, 82, 57, 16, 4, 0] {
                let sampled = DockEdgeProbe.measure(screen: screen, edge: edge, previous: previous) { point in
                    let along = edge == .bottom ? point.x - self.screen.minX : self.screen.maxY - point.y
                    return along >= 100 && along < edge.length(self.screen) - 100 &&
                        edge.distance(point, from: self.screen) < depth
                }
                previous = sampled
                if depth <= 3 { XCTAssertNil(sampled); continue }
                let band = try XCTUnwrap(sampled)
                XCTAssertEqual(band.depth, depth)
                XCTAssertEqual(band.start, 100)
                XCTAssertEqual(band.length, edge.length(screen)-200)
                let outlines = band.outlines(cells: cells, groups: groups)
                if depth <= 10 { XCTAssertTrue(outlines.isEmpty); continue }
                XCTAssertEqual(outlines.map(\.tint), [.violet, .mint])
                XCTAssertFalse(outlines[0].frame.intersects(outlines[1].frame))
                for outline in outlines {
                    XCTAssertTrue(screen.contains(outline.visible))
                    XCTAssertEqual(outline.frame.intersection(screen), outline.visible)
                    let exposed = edge == .bottom ? outline.visible.height : outline.visible.width
                    XCTAssertEqual(exposed, min(depth - 10, 58))
                }
            }
        }
    }

    func testCenterAndClearanceAtRetinaScale() throws {
        // At 2x the icon centers were 126 px from the crop's top edge.
        // Running dots began at 186 px. The old strokes centered at 116 px.
        let band = DockBand(screen: screen, edge: .bottom, start: 46, length: 1100, depth: 82)
        let pitch: CGFloat = 60.47
        let items = [DockCell(path: "/A.app", start: 50, length: pitch),
                     DockCell(path: "/B.app", start: 50 + pitch, length: pitch)]
        let rect = try XCTUnwrap(band.outlines(cells: items, groups: [group(.violet, "A", "B")]).first?.frame)
        let cropTop = screen.minY + 105.765
        XCTAssertEqual(2 * (cropTop - rect.midY), 126, accuracy: 0.5)
        XCTAssertLessThan(2 * (cropTop - rect.minY), 186)
        XCTAssertEqual(rect.midX, screen.minX + 46 + 50 + pitch, accuracy: 0.01)
        XCTAssertEqual(rect.width - pitch, rect.height, accuracy: 0.01)
    }

    func testMotionFollowsReversalsAndSettlesWithoutOvershoot() {
        var motion = DockMotion()
        func sample(_ depth: CGFloat, _ milliseconds: Double) -> CGFloat {
            motion.position(depth: depth, at: milliseconds / 1000, fullDepth: 82)
        }
        XCTAssertEqual(sample(0, 0), 0)
        XCTAssertEqual(sample(10, 16), 10)
        let rising = sample(19, 33)
        XCTAssertGreaterThan(rising, 19)
        XCTAssertEqual(sample(19, 41), rising)
        XCTAssertLessThan(sample(15, 50), 15)
        XCTAssertEqual(sample(15, 90), 15)
        XCTAssertEqual(sample(80, 160), 80)
        XCTAssertEqual(sample(82, 176), 82)
        XCTAssertEqual(sample(0, 190), 0)
        XCTAssertEqual(sample(12, 200), 12)
    }

    func testSlowingDockDoesNotReverseTheOutlines() {
        // Uneven frame intervals from a real auto-hide reveal.
        let samples: [(Double, CGFloat)] = [(0, 64), (0.015, 72), (0.030, 75),
                                            (0.045, 80), (0.063, 82)]
        for direction: CGFloat in [1, -1] {
            var motion = DockMotion()
            let positions = samples.map { time, depth in
                motion.position(depth: direction > 0 ? depth : 102 - depth, at: time, fullDepth: 82)
            }
            for (a, b) in zip(positions, positions.dropFirst()) {
                XCTAssertGreaterThanOrEqual(direction * (b - a), 0)
            }
        }
    }

    func testUngroupedIconsBreakTheOutlineAndColorsCanChange() {
        let band = DockBand(screen: screen, edge: .bottom, start: 10, length: 300, depth: 82)
        let frames = band.outlines(cells: cells, groups: [group(.blue, "A", "C")])
        XCTAssertEqual(frames.map(\.tint), [.blue, .blue])
        XCTAssertLessThan(frames[0].frame.maxX, screen.minX + 10 + 110)
        XCTAssertGreaterThan(frames[1].frame.minX, screen.minX + 10 + 170)
        XCTAssertTrue(band.outlines(cells: cells, groups: []).isEmpty)
        XCTAssertEqual(band.outlines(cells: cells, groups: [group(.rose, "A")]).first?.tint, .rose)
    }

    func testEstimatedPitchIncludesFinderSpacersAndUnpinnedApps() throws {
        let pins = [
            DockPinLayout.Pin(path: "/A.app", units: 1),
            DockPinLayout.Pin(path: nil, units: 0.5),
            DockPinLayout.Pin(path: "/B.app", units: 1)
        ]
        let layout = DockPinLayout(pins: pins, trailingUnits: 2, preferredSize: 61, recentApps: false)
        // Finder, 2 pinned apps, half spacer, 3 running apps, separator,
        // 2 folders and Trash with margins at both ends.
        let estimate = layout.estimatedCells(width: 10.23 * 60.47, fullDepth: 82)
        XCTAssertEqual(estimate.count, 3)
        XCTAssertEqual(estimate[0].length, 60.47, accuracy: 0.01)
        XCTAssertEqual(estimate[2].start, 2.64 * 60.47, accuracy: 0.01)
    }

    func testPointerFindsItsGroupAndTheNameClearsTheDock() throws {
        let groups = [group(.violet, "A", "B"), group(.mint, "C")]
        let spans = DockBand.spans(cells: cells, groups: groups)
        XCTAssertEqual(spans.map(\.name), ["violet", "mint"])
        for edge in [DockEdge.bottom, .left, .right] {
            let band = DockBand(screen: screen, edge: edge, start: 100, length: 600, depth: 82)
            let over = edge.point(screen, along: 100 + 120, depth: 40)
            XCTAssertEqual(band.span(at: over, in: spans)?.name, "violet")
            // The spacer between groups, a point past the Dock and another screen belong to no group.
            XCTAssertNil(band.span(at: edge.point(screen, along: 100 + 185, depth: 40), in: spans))
            XCTAssertNil(band.span(at: edge.point(screen, along: 100 + 120, depth: 90), in: spans))
            XCTAssertNil(band.span(at: CGPoint(x: screen.maxX + 50, y: screen.minY - 50), in: spans))
            let anchor = band.nameAnchor(try XCTUnwrap(spans.first))
            XCTAssertGreaterThan(edge.distance(anchor, from: screen), band.depth)
            XCTAssertTrue(screen.contains(anchor))
        }
    }

    func testEstimateCountsRunningAppsWhenRoundingIsOffByOne() {
        // Measured on a 1824 pt Dock: 21 pinned apps, 5 half spacers, Zoom
        // running without a pin. Tiles were 62.4 pt wide for a 61 pt icon.
        var pins = (0..<21).map { DockPinLayout.Pin(path: "/\($0).app", units: 1) }
        for index in [3, 14, 17, 19, 23] { pins.insert(.init(path: nil, units: 0.5), at: index) }
        var layout = DockPinLayout(pins: pins, trailingUnits: 2, preferredSize: 61, recentApps: false)
        XCTAssertEqual(layout.estimatedCells(width: 1824, fullDepth: 82)[4].start, 4.64 * 60.34, accuracy: 0.5)
        layout.unpinned = 1
        let cells = layout.estimatedCells(width: 1824, fullDepth: 82)
        XCTAssertEqual(cells[4].start, 289, accuracy: 0.6)
        XCTAssertEqual(cells[4].length, 62.4, accuracy: 0.05)
        // Later the same Dock had no unpinned apps running and drew 64.4 pt
        // tiles. Rounding alone is two tiles off there.
        layout.unpinned = nil
        XCTAssertEqual(layout.estimatedCells(width: 1818, fullDepth: 85)[4].length, 60.14, accuracy: 0.05)
        layout.unpinned = 0
        let roomy = layout.estimatedCells(width: 1818, fullDepth: 85)
        XCTAssertEqual(roomy[4].length, 64.4, accuracy: 0.05)
        XCTAssertEqual(roomy[4].start, 297, accuracy: 2)
        // A count that would need impossibly wide tiles is ignored.
        XCTAssertLessThan(layout.estimatedCells(width: 2011, fullDepth: 85)[4].length, 61 * 1.1)
    }

    func testHandoffTileDoesNotStretchPinnedGroups() {
        // Same pins and running apps in both captures. Handoff adds one
        // tile after the pins without launching another Mac application.
        var pins = (0..<20).map { DockPinLayout.Pin(path: "/\($0).app", units: 1) }
        for index in [3, 14, 17, 19, 23] { pins.insert(.init(path: nil, units: 0.5), at: index) }
        var layout = DockPinLayout(pins: pins, trailingUnits: 2, preferredSize: 61,
                                   recentApps: false, unpinned: 0)
        let groups = [group(.violet, "3", "4", "5", "6", "7", "8", "9", "10", "11", "12"),
                      group(.mint, "13", "14"), group(.blue, "16", "17", "18")]
        // Check both ends of all three groups, including during auto-hide
        // reveal when the full depth isn't known yet.
        for (width, depth, pitch) in [(1768.0, 87.0, 65.0), (1818.0, 86.0, 64.47)] {
            for fullDepth in [0, depth] {
                let cells = layout.estimatedCells(width: width, fullDepth: fullDepth)
                let spans = DockBand.spans(cells: cells, groups: groups)
                XCTAssertEqual(spans.count, 3)
                for (span, bounds) in zip(spans, [(4.625, 14.625), (15.125, 17.125), (19.125, 22.125)]) {
                    XCTAssertEqual(span.start, bounds.0 * pitch, accuracy: 1)
                    XCTAssertEqual(span.end, bounds.1 * pitch, accuracy: 1)
                }
            }
        }
        // A crowded Dock can fit under the requested size even with the
        // wrong count. Its settled depth distinguishes two extras from three.
        layout.unpinned = 2
        XCTAssertEqual(layout.estimatedCells(width: 1828, fullDepth: 82)[4].length, 60.47, accuracy: 0.05)
    }

    @MainActor
    func testPanelTranslatesOffscreenWithoutResizing() throws {
        guard ProcessInfo.processInfo.environment["DOCKFOLD_WINDOW_TEST"] == "1" else {
            throw XCTSkip("Use ./script/build_and_run.sh --test in a graphical session.")
        }
        _ = NSApplication.shared
        let real = try XCTUnwrap(NSScreen.screens.min { $0.frame.minY < $1.frame.minY }?.frame)
        let panel = OutlinePanel()
        defer { panel.close() }
        let screens = NSScreen.screens.map(\.frame)
        panel.prepare(tint: .violet, screens: screens)
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(screens.allSatisfy { !$0.intersects(panel.frame) })
        let spans = DockBand.spans(cells: cells, groups: [group(.violet, "A", "B")])
        for depth: CGFloat in [12, 28, 50, 82, 63, 30, 14] {
            let band = DockBand(screen: real, edge: .bottom, start: 30, length: 600, depth: depth)
            let outline = try XCTUnwrap(band.outlines(spans: spans).first)
            panel.present(outline)
            XCTAssertEqual(panel.frame, outline.frame.integral)
            XCTAssertEqual(panel.frame.height, 58)
            XCTAssertEqual(panel.frame.intersection(real), outline.visible.integral)
        }
        let lastFrame = panel.frame
        panel.prepare(tint: .violet, screens: screens)
        XCTAssertEqual(panel.frame, lastFrame)
        panel.orderOut(nil)
        panel.prepare(tint: .violet, screens: screens)
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(screens.allSatisfy { !$0.intersects(panel.frame) })
    }

    @MainActor
    func testLiveClickThroughAndClipping() async throws {
        guard ProcessInfo.processInfo.environment["DOCKFOLD_WINDOW_TEST"] == "1" else {
            throw XCTSkip("Use ./script/build_and_run.sh --test in a graphical session.")
        }
        _ = NSApplication.shared
        let real = try XCTUnwrap(NSScreen.screens.first).visibleFrame
        let stage = CGRect(x: real.midX - 300, y: real.minY + 160, width: 600, height: 320)
        let fixture = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        fixture.isReleasedWhenClosed = false
        fixture.animationBehavior = .none
        fixture.hidesOnDeactivate = false
        fixture.backgroundColor = .windowBackgroundColor
        fixture.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        fixture.hasShadow = false
        let panel = OutlinePanel()
        defer { panel.close(); fixture.close() }
        var previous: DockBand?
        let owner = group(.violet, "A", "B")
        for depth: CGFloat in [16, 41, 65, 82, 65, 41, 16, 0] {
            if depth == 0 { fixture.orderOut(nil) }
            else {
                fixture.setFrame(CGRect(x: stage.minX + 40, y: stage.minY, width: 520, height: depth),
                                 display: true, animate: false)
                if !fixture.isVisible { fixture.orderFrontRegardless() }
            }
            // WindowServer may still expose the previous hit region after a
            // resize. Wait for the fixture itself before testing our probe.
            func fixtureHit(_ y: CGFloat) -> Bool {
                NSWindow.windowNumber(at: CGPoint(x: stage.midX, y: stage.minY + y),
                                      belowWindowWithWindowNumber: 0) == fixture.windowNumber
            }
            var ready = 0
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(10))
                if fixtureHit(3) == (depth > 0) && (depth == 0 || fixtureHit(depth - 2))
                    && !fixtureHit(depth + 2) {
                    ready += 1
                    if ready == 2 { break }
                } else { ready = 0 }
            }
            XCTAssertEqual(ready, 2, "Unstable fixture at depth \(depth)")
            XCTAssertFalse(fixtureHit(depth + 2))
            if depth > 0 { XCTAssertTrue(fixtureHit(depth - 2)) }
            let measured = DockEdgeProbe.measure(screen: stage, edge: .bottom, previous: previous) {
                NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) == fixture.windowNumber
            }
            previous = measured
            guard depth > 0 else {
                XCTAssertNil(measured)
                panel.orderOut(nil)
                XCTAssertFalse(panel.isVisible)
                continue
            }
            let band = try XCTUnwrap(measured, "Expected depth \(depth) in \(fixture.frame), edge hit \(fixtureHit(3))")
            XCTAssertEqual(band.depth, depth, accuracy: 1)
            let stroke = try XCTUnwrap(band.outlines(cells: cells, groups: [owner]).first)
            panel.present(stroke)
            XCTAssertTrue(panel.isVisible)
            XCTAssertTrue(panel.ignoresMouseEvents)
            XCTAssertFalse(panel.canBecomeMain)
            XCTAssertFalse(panel.canBecomeKey)
            XCTAssertEqual(panel.frame, stroke.visible.integral)
            if depth == 82 {
                let view = try XCTUnwrap(panel.contentView)
                let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: image)
                let x = image.pixelsWide / 2
                XCTAssertEqual(image.colorAt(x: x, y: image.pixelsHigh / 2)?.alphaComponent, 0)
                let border = (0..<(image.pixelsHigh / 4)).compactMap { image.colorAt(x: x, y: $0)?.alphaComponent }
                XCTAssertGreaterThan(border.max() ?? 0, 0.9)
            }
            let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            XCTAssertEqual(NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: 0), fixture.windowNumber)
        }
    }
}
