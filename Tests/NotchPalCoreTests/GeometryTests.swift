import XCTest
@testable import NotchPalCore

final class GeometryTests: XCTestCase {
    // Default scaled resolutions of the notched MacBooks.
    let screens: [(name: String, size: CGSize, inset: CGFloat, side: CGFloat)] = [
        ("Air 13", CGSize(width: 1470, height: 956), 32, 645),
        ("Air 15", CGSize(width: 1710, height: 1112), 32, 763),
        ("Pro 14", CGSize(width: 1512, height: 982), 32, 663),
        ("Pro 16", CGSize(width: 1728, height: 1117), 32, 771),
    ]

    func testNotchIsMeasuredFromScreen() throws {
        for screen in screens {
            // An external display to the left gives the built-in screen an offset.
            let frame = CGRect(origin: CGPoint(x: 1920, y: -40), size: screen.size)
            let geometry = try XCTUnwrap(NotchGeometry(
                screenFrame: frame, topInset: screen.inset, leftAreaWidth: screen.side, rightAreaWidth: screen.side))
            XCTAssertEqual(geometry.notch.midX, frame.midX, accuracy: 0.5, screen.name)
            XCTAssertEqual(geometry.notch.maxY, frame.maxY, screen.name)
            XCTAssertEqual(geometry.notch.width, screen.size.width - 2 * screen.side, screen.name)
            let picker = SnapPicker(notchHeight: screen.inset, canRestore: true, showsAll: true)
            XCTAssertTrue(frame.contains(geometry.contentFrame(size: picker.size)), "picker must fit on \(screen.name)")
        }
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
        XCTAssertTrue(geometry.windowTrigger.contains(topEdge))
        XCTAssertFalse(geometry.windowTrigger.contains(CGPoint(x: 756, y: 936)), "middle of a title bar below the menu bar")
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
