import XCTest
import AppKit
import HTMLSandbox
import QuartzCore
import Synchronization
@testable import TwidgetFrameClock
@testable import TwidgetRenderer
@testable import HTMLScript

private final class Counter: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}

private final class FakeTime: Sendable {
    private let time = Mutex<CFTimeInterval>(100)
    var now: CFTimeInterval { time.withLock { $0 } }
    func advance(_ seconds: CFTimeInterval) { time.withLock { $0 += seconds } }
}

/// A display link that ticks only when a test says so.
private final class FakeLinks: FrameLinkSource {
    private struct State {
        var found: (@Sendable (Int) -> Void)?
        var tick: (@Sendable (Int) -> Void)?
        var rates: [FrameRate] = []
        var subscribed = 0
        var cancelled = 0
    }
    private let state = Mutex(State())

    private final class Subscription: FrameLinkSubscription {
        private let links: FakeLinks
        init(_ links: FakeLinks) { self.links = links }
        func setRate(_ rate: FrameRate) { links.state.withLock { $0.rates.append(rate) } }
        func cancel() { links.state.withLock { $0.cancelled += 1 } }
    }

    func subscribe(display: CGDirectDisplayID?, rate: FrameRate, found: @escaping @Sendable (Int) -> Void, tick: @escaping @Sendable (Int) -> Void) -> any FrameLinkSubscription {
        state.withLock {
            $0.found = found
            $0.tick = tick
            $0.rates.append(rate)
            $0.subscribed += 1
        }
        return Subscription(self)
    }

    func tick(maximum: Int = 120) {
        let tick = state.withLock { $0.tick }
        tick?(maximum)
    }

    /// The screen is there, its link has not ticked.
    func find(maximum: Int) {
        let found = state.withLock { $0.found }
        found?(maximum)
    }

    var lastRate: FrameRate? { state.withLock { $0.rates.last } }
    var subscribed: Int { state.withLock { $0.subscribed } }
    var cancelled: Int { state.withLock { $0.cancelled } }
}

final class FrameClockTests: XCTestCase {
    private func pump(_ seconds: TimeInterval, until done: () -> Bool = { false }) {
        let deadline = Date().addingTimeInterval(seconds)
        while !done() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }

    func testRatePolicy() {
        let table: [(interactive: Bool, maximum: Int, constrained: Bool, rate: FrameRate)] = [
            (false, 120, false, FrameRate(minimum: 30, maximum: 60, preferred: 60)),
            (true, 120, false, FrameRate(minimum: 80, maximum: 120, preferred: 120)),
            (true, 144, false, FrameRate(minimum: 80, maximum: 144, preferred: 144)),
            (true, 60, false, FrameRate(minimum: 60, maximum: 60, preferred: 60)),
            (true, 0, false, FrameRate(minimum: 60, maximum: 60, preferred: 60)),
            (false, 50, false, FrameRate(minimum: 30, maximum: 50, preferred: 50)),
            (false, 120, true, FrameRate(minimum: 24, maximum: 30, preferred: 30)),
            (true, 120, true, FrameRate(minimum: 24, maximum: 30, preferred: 30)),
        ]
        for row in table {
            XCTAssertEqual(FrameRate.policy(interactive: row.interactive, displayMaximum: row.maximum, constrained: row.constrained), row.rate, "\(row)")
        }
    }

    func testSharedLinkRunsAtTheHighestRateAsked() {
        let idle = FrameRate(minimum: 30, maximum: 60, preferred: 60)
        let interactive = FrameRate(minimum: 80, maximum: 120, preferred: 120)
        XCTAssertEqual(FrameRate.merged([idle, interactive]), interactive)
        XCTAssertEqual(FrameRate.merged([idle]), idle)
        XCTAssertNil(FrameRate.merged([]))
    }

    func testLowPowerAndHeatConstrain() {
        XCTAssertFalse(FrameEnergy.isConstrained(lowPower: false, thermal: .nominal))
        XCTAssertFalse(FrameEnergy.isConstrained(lowPower: false, thermal: .fair))
        XCTAssertTrue(FrameEnergy.isConstrained(lowPower: false, thermal: .serious))
        XCTAssertTrue(FrameEnergy.isConstrained(lowPower: false, thermal: .critical))
        XCTAssertTrue(FrameEnergy.isConstrained(lowPower: true, thermal: .nominal))
    }

    func testRendererClockStartedOffMainTicks() {
        let ticked = expectation(description: "ticks")
        ticked.expectedFulfillmentCount = 3
        ticked.assertForOverFulfill = false
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            let clock = WidgetFrameClock(post: { $0() }, tick: { ticked.fulfill() })
            clock.start()
            done.wait()
            clock.stop()
        }
        wait(for: [ticked], timeout: 5)
        done.signal()
    }

    func testScriptClockStartedOffMainTicks() {
        let ticked = expectation(description: "ticks")
        ticked.expectedFulfillmentCount = 3
        ticked.assertForOverFulfill = false
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            let clock = HTMLScriptClock(display: CGMainDisplayID(), deliver: { $0() }, tick: { ticked.fulfill() })
            clock.start()
            done.wait()
            clock.stop()
        }
        wait(for: [ticked], timeout: 5)
        done.signal()
    }

    func testStalledLinkFallsBackToTheTimerAndBack() {
        let links = FakeLinks()
        let ticks = Counter()
        let ticker = FrameTicker(display: nil, links: links, constrained: { false }, linkTimeout: 0.1)
        ticker.start { ticks.add() }
        defer { ticker.stop() }
        XCTAssertTrue(ticker.usesFallbackTimer)
        pump(5, until: { ticks.value >= 2 })
        XCTAssertGreaterThanOrEqual(ticks.value, 2)
        links.tick()
        XCTAssertFalse(ticker.usesFallbackTimer)
        pump(5, until: { ticker.usesFallbackTimer })
        XCTAssertTrue(ticker.usesFallbackTimer)
        let stalled = ticks.value
        pump(5, until: { ticks.value >= stalled + 2 })
        XCTAssertGreaterThanOrEqual(ticks.value, stalled + 2)
        links.tick()
        XCTAssertFalse(ticker.usesFallbackTimer)
    }

    func testTheTimerSlowsDownWhileTheDisplaySleeps() {
        let links = FakeLinks()
        let ticks = Counter()
        let ticker = FrameTicker(display: nil, links: links, constrained: { false }, isAsleep: { _ in true })
        ticker.start { ticks.add() }
        defer { ticker.stop() }
        pump(5, until: { ticks.value >= 1 })
        pump(0.5)
        XCTAssertLessThanOrEqual(ticks.value, 3)
        let sleeping = ticks.value
        pump(5, until: { ticks.value > sleeping })
        XCTAssertGreaterThan(ticks.value, sleeping)
        links.tick()
        XCTAssertFalse(ticker.usesFallbackTimer)
    }

    func testStopEndsTicksAtOnce() {
        let links = FakeLinks()
        let ticks = Counter()
        let ticker = FrameTicker(display: nil, links: links, constrained: { false })
        ticker.start { ticks.add() }
        pump(5, until: { ticks.value >= 1 })
        ticker.stop()
        XCTAssertFalse(ticker.isRunning)
        XCTAssertEqual(links.cancelled, 1)
        let stopped = ticks.value
        links.tick()
        pump(0.1)
        XCTAssertEqual(ticks.value, stopped)
    }

    func testReleasedTickerCancelsItsSubscription() {
        let links = FakeLinks()
        var ticker: FrameTicker? = FrameTicker(display: nil, links: links, constrained: { false })
        ticker?.start {}
        ticker = nil
        XCTAssertEqual(links.cancelled, 1)
    }

    func testChangingTheDisplaySubscribesAgain() {
        let links = FakeLinks()
        let ticker = FrameTicker(display: 1, links: links, constrained: { false })
        ticker.start {}
        defer { ticker.stop() }
        ticker.setDisplay(1)
        XCTAssertEqual(links.subscribed, 1)
        ticker.setDisplay(2)
        XCTAssertEqual(links.subscribed, 2)
        XCTAssertEqual(links.cancelled, 1)
    }

    func testInteractionRaisesTheRateAndIdleLowersIt() {
        let links = FakeLinks()
        let ticker = FrameTicker(display: nil, links: links, constrained: { false })
        ticker.start {}
        defer { ticker.stop() }
        links.tick(maximum: 120)
        XCTAssertEqual(links.lastRate?.preferred, 60)
        XCTAssertEqual(ticker.interval, 1.0 / 60, accuracy: 1e-9)
        ticker.setInteractive(true)
        XCTAssertEqual(links.lastRate?.preferred, 120)
        XCTAssertEqual(ticker.interval, 1.0 / 120, accuracy: 1e-9)
        ticker.setInteractive(false)
        XCTAssertEqual(links.lastRate?.preferred, 60)
        XCTAssertEqual(ticker.interval, 1.0 / 60, accuracy: 1e-9)
    }

    func testAScreenWhoseLinkNeverTicksStillGivesTheTimerItsFullRate() {
        let links = FakeLinks()
        let ticker = FrameTicker(display: nil, links: links, constrained: { false })
        ticker.start {}
        defer { ticker.stop() }
        links.find(maximum: 120)
        ticker.setInteractive(true)
        XCTAssertTrue(ticker.usesFallbackTimer)
        XCTAssertEqual(ticker.interval, 1.0 / 120, accuracy: 1e-9)
    }

    func testFasterSharedLinkDoesNotTickASlowerClockMoreOften() {
        let links = FakeLinks()
        let time = FakeTime()
        let ticks = Counter()
        let ticker = FrameTicker(display: nil, links: links, constrained: { false }, now: { time.now })
        ticker.start { ticks.add() }
        defer { ticker.stop() }
        for _ in 0 ..< 12 {
            links.tick()
            time.advance(1.0 / 120)
        }
        XCTAssertEqual(ticks.value, 6)
    }

    func testHoverIsNotInteractionButAPressIs() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 300)
        defer { renderer.destroy() }
        var now: CFTimeInterval = 100
        renderer.interactionClock = { now }
        renderer.onMessage = { _ in }
        renderer.view.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        window.contentView?.addSubview(renderer.view)
        renderer.load()
        let data = try JSONSerialization.data(withJSONObject: ["type": "ops", "ops": [
            ["op": "el", "id": 1, "tag": "body", "attrs": [], "adopt": "body"],
            ["op": "el", "id": 5, "tag": "div", "attrs": [["style", "width: 300px; height: 200px"]]],
            ["op": "ins", "id": 5, "parent": 1],
        ]])
        renderer.send(try XCTUnwrap(String(data: data, encoding: .utf8)))
        pump(5, until: { renderer.layoutCount > 0 && !renderer.isPreparingTiles })
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        }
        renderer.handleMouseMoved(CGPoint(x: 10, y: 10), event: try event(.mouseMoved))
        XCTAssertFalse(renderer.isInteracting)
        renderer.send("{\"type\":\"listen\",\"types\":[\"pointermove\"]}")
        renderer.handleMouseMoved(CGPoint(x: 20, y: 20), event: try event(.mouseMoved))
        XCTAssertTrue(renderer.isInteracting)
        now += 2
        XCTAssertFalse(renderer.isInteracting)
        renderer.handleMouseDown(CGPoint(x: 20, y: 20), event: try event(.leftMouseDown))
        now += 2
        XCTAssertTrue(renderer.isInteracting)
        renderer.handleMouseUp(CGPoint(x: 20, y: 20), event: try event(.leftMouseUp))
        XCTAssertTrue(renderer.isInteracting)
        now += 2
        XCTAssertFalse(renderer.isInteracting)
    }

    func testScriptActionMakesTheSharedClockInteractiveForAWhile() throws {
        let script = try XCTUnwrap(HTMLScript.make(html: "<div></div><script>function loop() { requestAnimationFrame(loop) } requestAnimationFrame(loop)</script>"))
        script.setVisible(true)
        _ = script.currentHTML
        defer { script.setVisible(false) }
        let engine = HTMLScriptEngine.shared
        let interactive = { engine.thread.sync { engine.isClockInteractive } }
        pump(3, until: { !interactive() })
        XCTAssertFalse(interactive())
        script.performAction("go", value: nil)
        pump(3, until: interactive)
        XCTAssertTrue(interactive())
        pump(3, until: { !interactive() })
        XCTAssertFalse(interactive())
    }
}
