import AppKit
public import CoreGraphics
import QuartzCore
import Synchronization

/// The display links of NSScreen: one per display, on the main run loop, shared by every clock on that display.
struct ScreenLinkSource: FrameLinkSource {
    func subscribe(display: CGDirectDisplayID?, rate: FrameRate, found: @escaping @Sendable (Int) -> Void, tick: @escaping @Sendable (Int) -> Void) -> any FrameLinkSubscription {
        let subscription = ScreenLinkSubscription(display: display, rate: rate, found: found, tick: tick)
        onMain { ScreenLinkHub.shared.add(subscription) }
        return subscription
    }
}

/// Runs `body` at once on the main thread, else queues it there without waiting.
private func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated(body)
    } else {
        DispatchQueue.main.async {
            body()
        }
    }
}

private final class ScreenLinkSubscription: FrameLinkSubscription {
    let display: CGDirectDisplayID?
    let found: @Sendable (Int) -> Void
    let tick: @Sendable (Int) -> Void
    private let wanted: Mutex<FrameRate>
    private let ended = Atomic<Bool>(false)

    init(display: CGDirectDisplayID?, rate: FrameRate, found: @escaping @Sendable (Int) -> Void, tick: @escaping @Sendable (Int) -> Void) {
        self.display = display
        self.wanted = Mutex(rate)
        self.found = found
        self.tick = tick
    }

    var rate: FrameRate {
        return wanted.withLock { $0 }
    }

    var isCancelled: Bool {
        return ended.load(ordering: .acquiring)
    }

    func setRate(_ rate: FrameRate) {
        wanted.withLock { $0 = rate }
        onMain { ScreenLinkHub.shared.update(self) }
    }

    func cancel() {
        ended.store(true, ordering: .releasing)
        onMain { ScreenLinkHub.shared.remove(self) }
    }
}

@MainActor private final class ScreenLinkHub {
    static let shared = ScreenLinkHub()

    private var subscriptions: [ObjectIdentifier: ScreenLinkSubscription] = [:]
    private var drivers: [CGDirectDisplayID: ScreenLinkDriver] = [:]
    /// The display of each subscription whose screen was found.
    private var placed: [ObjectIdentifier: CGDirectDisplayID] = [:]
    private var observer: (any NSObjectProtocol)?

    func add(_ subscription: ScreenLinkSubscription) {
        guard !subscription.isCancelled else {
            return
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    ScreenLinkHub.shared.screensChanged()
                }
            }
        }
        subscriptions[ObjectIdentifier(subscription)] = subscription
        attach(subscription)
    }

    func update(_ subscription: ScreenLinkSubscription) {
        let key = ObjectIdentifier(subscription)
        guard subscriptions[key] != nil else {
            return
        }
        if let display = placed[key] {
            drivers[display]?.applyRate()
        } else {
            attach(subscription)
        }
    }

    func remove(_ subscription: ScreenLinkSubscription) {
        let key = ObjectIdentifier(subscription)
        subscriptions[key] = nil
        guard let display = placed.removeValue(forKey: key), let driver = drivers[display] else {
            return
        }
        driver.remove(key)
        if driver.isEmpty {
            driver.invalidate()
            drivers[display] = nil
        }
    }

    private func screensChanged() {
        for driver in drivers.values {
            driver.invalidate()
        }
        drivers.removeAll()
        placed.removeAll()
        for subscription in subscriptions.values {
            attach(subscription)
        }
    }

    private func attach(_ subscription: ScreenLinkSubscription) {
        guard NSApp != nil else {
            return
        }
        let screen: NSScreen?
        if let display = subscription.display {
            screen = NSScreen.screens.first { $0.cgDirectDisplayID == display }
        } else {
            screen = NSScreen.main ?? NSScreen.screens.first
        }
        guard let screen = screen, let display = screen.cgDirectDisplayID else {
            return
        }
        let driver = drivers[display] ?? ScreenLinkDriver(screen: screen)
        drivers[display] = driver
        placed[ObjectIdentifier(subscription)] = display
        driver.add(subscription)
        subscription.found(driver.maximum)
    }
}

@MainActor private final class ScreenLinkDriver: NSObject {
    let maximum: Int
    private var link: CADisplayLink?
    private var rate: FrameRate?
    private var subscriptions: [ObjectIdentifier: ScreenLinkSubscription] = [:]

    init(screen: NSScreen) {
        maximum = screen.maximumFramesPerSecond
        super.init()
        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    var isEmpty: Bool {
        return subscriptions.isEmpty
    }

    func add(_ subscription: ScreenLinkSubscription) {
        subscriptions[ObjectIdentifier(subscription)] = subscription
        applyRate()
    }

    func remove(_ key: ObjectIdentifier) {
        subscriptions[key] = nil
        applyRate()
    }

    func applyRate() {
        guard let merged = FrameRate.merged(subscriptions.values.map { $0.rate }), merged != rate else {
            return
        }
        rate = merged
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(merged.minimum), maximum: Float(merged.maximum), preferred: Float(merged.preferred))
    }

    /// The link retains its target until this.
    func invalidate() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        for subscription in Array(subscriptions.values) where !subscription.isCancelled {
            subscription.tick(maximum)
        }
    }
}
