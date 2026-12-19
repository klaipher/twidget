import XCTest
import CoreGraphics
@testable import TwidgetRenderer

/// The frame clock follows the window's screen; a render server parks its window off-screen (no screen), so the
/// display the host reports must take over.
final class HostDisplayTests: XCTestCase {
    func testWindowDisplayWinsOverHost() {
        XCTAssertEqual(LiteHTMLWidgetRenderer.resolveDisplay(window: 7, host: 9), 7)
    }

    func testHostDisplayUsedWhenWindowHasNoScreen() {
        XCTAssertEqual(LiteHTMLWidgetRenderer.resolveDisplay(window: nil, host: 9), 9)
    }

    func testNoDisplayAtAll() {
        XCTAssertNil(LiteHTMLWidgetRenderer.resolveDisplay(window: nil, host: nil))
    }

    func testSetHostDisplayFollowsHostWhenWindowHasNoScreen() {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.setHostDisplay(9)
        XCTAssertEqual(renderer.followedDisplay, 9)
    }

    func testSetHostDisplaySameIdIsNoOp() {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.setHostDisplay(9)
        renderer.setHostDisplay(9)
        XCTAssertEqual(renderer.followedDisplay, 9)
    }

    func testNilHostDisplayKeepsLastDisplay() {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.setHostDisplay(9)
        renderer.setHostDisplay(nil)
        XCTAssertEqual(renderer.followedDisplay, 9)
    }

    func testHostDisplayChangeFollowsNewId() {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.setHostDisplay(9)
        renderer.setHostDisplay(11)
        XCTAssertEqual(renderer.followedDisplay, 11)
    }
}
