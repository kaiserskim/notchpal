import XCTest
@testable import NotchPalCore

final class GeometryTests: XCTestCase {
    private struct Panel {
        let name: String
        /// Width in millimeters, which is what the size of the notch in points depends on.
        let width: CGFloat
        let modes: [CGSize]
    }

    /// Every step from "Larger Text" to "More Space" of the notched MacBooks.
    private let panels = [
        Panel(name: "Air 13", width: 290.3, modes: [CGSize(width: 1024, height: 666), CGSize(width: 1280, height: 832),
                                                    CGSize(width: 1470, height: 956), CGSize(width: 1710, height: 1112)]),
        Panel(name: "Air 15", width: 326.6, modes: [CGSize(width: 1024, height: 665), CGSize(width: 1440, height: 932),
                                                    CGSize(width: 1710, height: 1107), CGSize(width: 1920, height: 1243)]),
        Panel(name: "Pro 14", width: 302.4, modes: [CGSize(width: 1024, height: 665), CGSize(width: 1147, height: 745), CGSize(width: 1352, height: 878),
                                                    CGSize(width: 1512, height: 982), CGSize(width: 1800, height: 1169)]),
        Panel(name: "Pro 16", width: 345.6, modes: [CGSize(width: 1168, height: 755), CGSize(width: 1312, height: 848), CGSize(width: 1496, height: 967),
                                                    CGSize(width: 1728, height: 1117), CGSize(width: 2056, height: 1329)]),
    ]

    func testEveryNotchAtEveryScaling() throws {
        for panel in panels {
            for mode in panel.modes {
                let name = "\(panel.name) at \(Int(mode.width))"
                let points = mode.width / panel.width
                let inset = (6.4 * points).rounded(), left = ((mode.width - 37 * points) / 2).rounded(.down)
                // One point more on the right, as macOS reports for a notch of odd width.
                let right = left + 1
                // An external display to the left gives the built-in screen an offset.
                let frame = CGRect(origin: CGPoint(x: 1920, y: -40), size: mode)
                let geometry = try XCTUnwrap(NotchGeometry(
                    screenFrame: frame, topInset: inset, leftAreaWidth: left, rightAreaWidth: right, menuBarHeight: inset + 1), name)
                XCTAssertEqual(geometry.kind, .notch, name)
                XCTAssertEqual(geometry.notch, CGRect(x: 1920 + left, y: frame.maxY - inset, width: mode.width - left - right, height: inset), name)
                XCTAssertEqual(geometry.contentTop, frame.maxY, name)
                let picker = SnapPicker(notchHeight: inset, canRestore: true, showsAll: true)
                XCTAssertTrue(frame.contains(geometry.contentFrame(size: picker.size)), "picker must fit on \(name)")
                // Far enough up for the window to stop at the menu bar, wherever its title bar was grabbed.
                for depth in stride(from: CGFloat(0), through: inset + 30, by: 6) {
                    let point = CGPoint(x: geometry.notch.midX + 60, y: frame.maxY - depth)
                    XCTAssertTrue(geometry.isWindowTrigger(point, from: CGPoint(x: point.x, y: point.y - 100)), "\(name), \(depth)")
                }
            }
        }
    }

    /// The MacBook Pro of late 2026 at its default scaling, as measured by others.
    func testIsland() throws {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 993)
        let geometry = try XCTUnwrap(NotchGeometry(
            screenFrame: frame, topInset: 40, leftAreaWidth: 726, rightAreaWidth: 727, menuBarHeight: 45))
        XCTAssertEqual(geometry.kind, .island)
        XCTAssertEqual(geometry.notch, CGRect(x: 726, y: 953, width: 59, height: 40))
        XCTAssertEqual(geometry.hole, CGRect(x: 726, y: 953, width: 59, height: 35))
        let content = geometry.contentFrame(size: CGSize(width: 500, height: 200))
        XCTAssertEqual(content.maxY, 942, "below the menu bar, where macOS shows nothing of its own")
        XCTAssertEqual(content.midX, geometry.notch.midX)
        // From the island down into the content, without a gap.
        for y in stride(from: 993.0, through: 760, by: -1) {
            XCTAssertTrue(geometry.contains(CGPoint(x: 755, y: y), content: content), "\(y)")
        }
        XCTAssertFalse(geometry.contains(CGPoint(x: 600, y: 980), content: content), "a menu beside it")
        let titleBar = CGPoint(x: 700, y: 993 - 45 - 14)
        XCTAssertTrue(geometry.isWindowTrigger(titleBar, from: CGPoint(x: 700, y: 600)))
    }

    func testIslandAtEveryScalingAndWithHiddenMenuBar() throws {
        for scale in [0.68, 0.76, 0.9, 1, 1.19] {
            for menuBar in [0, 45 * scale] {
                let size = CGSize(width: 1512 * scale, height: 993 * scale), side = (size.width - 59 * scale) / 2
                let geometry = try XCTUnwrap(NotchGeometry(screenFrame: CGRect(origin: .zero, size: size), topInset: 40 * scale,
                                                           leftAreaWidth: side, rightAreaWidth: side, menuBarHeight: menuBar))
                XCTAssertEqual(geometry.kind, .island)
                XCTAssertLessThan(geometry.contentTop, geometry.notch.minY)
                XCTAssertLessThan(geometry.hole.height, geometry.notch.height)
                XCTAssertGreaterThan(geometry.hole.height, geometry.notch.height / 2)
            }
        }
    }

    func testImplausibleValues() throws {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        for (left, right) in [(nil, nil), (0, 0), (-5, 800), (1512, 1512), (100, 100), (CGFloat.nan, 5)] as [(CGFloat?, CGFloat?)] {
            let geometry = try XCTUnwrap(NotchGeometry(screenFrame: frame, topInset: 32, leftAreaWidth: left, rightAreaWidth: right))
            XCTAssertEqual(geometry.notch, CGRect(x: 656, y: 950, width: 200, height: 32), "\(String(describing: left))")
        }
        XCTAssertNil(NotchGeometry(screenFrame: frame, topInset: 900, leftAreaWidth: 663, rightAreaWidth: 663))
        XCTAssertNil(NotchGeometry(screenFrame: .zero, topInset: 32, leftAreaWidth: nil, rightAreaWidth: nil))
        XCTAssertNil(NotchGeometry(screenFrame: frame, topInset: .nan, leftAreaWidth: 663, rightAreaWidth: 663))
    }

    func testNoNotch() {
        XCTAssertNil(NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                   topInset: 0, leftAreaWidth: nil, rightAreaWidth: nil))
    }

    func testPointerAgainstTopEdgeCounts() throws {
        let geometry = try XCTUnwrap(NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                                   topInset: 32, leftAreaWidth: 663, rightAreaWidth: 663))
        let topEdge = CGPoint(x: 756, y: 982)
        XCTAssertFalse(geometry.notch.contains(topEdge))
        XCTAssertTrue(NotchGeometry.hitArea(geometry.notch).contains(topEdge))
        XCTAssertTrue(geometry.fileTrigger.contains(CGPoint(x: 756, y: 920)))
        XCTAssertFalse(geometry.fileTrigger.contains(CGPoint(x: 756, y: 900)))
        XCTAssertTrue(geometry.isWindowTrigger(topEdge, from: CGPoint(x: 756, y: 936)))
        let titleBar = CGPoint(x: 756, y: 936)
        XCTAssertFalse(geometry.isWindowTrigger(titleBar, from: CGPoint(x: 300, y: 936)), "moved along the menu bar")
        XCTAssertTrue(geometry.isWindowTrigger(titleBar, from: CGPoint(x: 300, y: 700)), "came from below")
        XCTAssertFalse(geometry.isWindowTrigger(CGPoint(x: 500, y: 936), from: CGPoint(x: 300, y: 700)), "beside the notch")
    }

    let visible = CGRect(x: 0, y: 33, width: 1512, height: 880)

    func testHalvesTileExactly() throws {
        for gap in [CGFloat(0), 7, 12] {
            let left = try XCTUnwrap(SnapLayout.leftHalf.frame(in: visible, gap: gap))
            let right = try XCTUnwrap(SnapLayout.rightHalf.frame(in: visible, gap: gap))
            XCTAssertEqual(right.minX - left.maxX, gap, accuracy: 1)
            XCTAssertEqual(left.minX - visible.minX, gap, accuracy: 1)
            XCTAssertEqual(visible.maxX - right.maxX, gap, accuracy: 1)
        }
    }

    func testEveryLayoutStaysOnScreen() {
        for layout in SnapLayout.allCases where layout != .restore {
            for gap in [CGFloat(0), 20] {
                XCTAssertTrue(visible.contains(layout.frame(in: visible, gap: gap)!), layout.rawValue)
            }
        }
        XCTAssertNil(SnapLayout.restore.frame(in: visible))
    }

    func testTopHalfIsAtTheTop() {
        XCTAssertEqual(SnapLayout.topHalf.frame(in: visible)!.minY, visible.minY)
        XCTAssertEqual(SnapLayout.bottomHalf.frame(in: visible)!.maxY, visible.maxY)
    }

    func testMinimumSizeWindowIsPulledBack() {
        let target = SnapLayout.rightThird.frame(in: visible)!
        let origin = SnapLayout.keepOnScreen(origin: target.origin, actualSize: CGSize(width: 800, height: 880), visible: visible)
        XCTAssertEqual(origin, CGPoint(x: 712, y: 33))
    }

    func testFlipRoundTrips() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 200)
        let flipped = ScreenSpace.flip(rect, primaryHeight: 982)
        XCTAssertEqual(flipped.minY, 762)
        XCTAssertEqual(ScreenSpace.flip(flipped, primaryHeight: 982), rect)
    }

    func testPickerHitTesting() {
        let picker = SnapPicker(notchHeight: 32, canRestore: true, showsAll: true)
        XCTAssertEqual(Set(picker.zones.map(\.layout)), Set(SnapLayout.allCases), "every layout is reachable")
        XCTAssertEqual(Set(picker.zones.map(\.id)).count, picker.zones.count)
        for zone in picker.zones {
            XCTAssertEqual(picker.layout(at: CGPoint(x: zone.rect.midX, y: zone.rect.midY)), zone.layout)
        }
        XCTAssertNil(picker.layout(at: CGPoint(x: 2, y: 2)))
        // The undrawn part of a single-layout tile still selects it.
        let twoThirds = picker.zones.first { $0.layout == .leftTwoThirds }!
        XCTAssertEqual(picker.layout(at: CGPoint(x: twoThirds.rect.maxX + 5, y: twoThirds.rect.midY)), .leftTwoThirds)
        XCTAssertFalse(SnapPicker(notchHeight: 32, canRestore: false).zones.contains { $0.layout == .restore })
    }

    func testWindowMotion() {
        let start = CGRect(x: 100, y: 100, width: 800, height: 600)
        XCTAssertEqual(WindowMotion.classify(from: start, to: start), .still)
        XCTAssertEqual(WindowMotion.classify(from: start, to: start.offsetBy(dx: 30, dy: -60)), .moved)
        // Resizing from the top-left corner moves the origin too.
        XCTAssertEqual(WindowMotion.classify(from: start, to: CGRect(x: 150, y: 50, width: 750, height: 650)), .resized)
        XCTAssertEqual(WindowMotion.classify(from: start, to: CGRect(x: 100, y: 40, width: 800, height: 660)), .resized)
        // Dragging a tiled window restores its old size mid-drag.
        XCTAssertEqual(WindowMotion.classify(from: CGRect(x: 0, y: 33, width: 756, height: 880),
                                             to: CGRect(x: 300, y: 33, width: 600, height: 400)), .moved)
    }
}
