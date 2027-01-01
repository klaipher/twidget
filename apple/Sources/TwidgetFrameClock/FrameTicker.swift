public import CoreGraphics
public import Foundation
import QuartzCore
import Synchronization

/// One clock's place on a display link.
public protocol FrameLinkSubscription: Sendable {
    func setRate(_ rate: FrameRate)
    func cancel()
}

public protocol FrameLinkSource: Sendable {
    /// Both callbacks get the display's highest rate: `found` once the screen is there, whether or not its link then
    /// ticks; `tick` on every tick. Neither is called when there is no screen to be had.
    func subscribe(display: CGDirectDisplayID?, rate: FrameRate, found: @escaping @Sendable (_ displayMaximum: Int) -> Void, tick: @escaping @Sendable (_ displayMaximum: Int) -> Void) -> any FrameLinkSubscription
}

/// Ticks from the display's link, and from a timer whenever the link does not deliver: before the main thread has made
/// it (which may be waiting for the caller), with no application or screen, or with a sleeping display.
///
/// Any thread. `tick` runs on the main thread or on the timer's queue.
public final class FrameTicker: Sendable {
    /// How long after the last input a clock keeps the display's full rate.
    public static let interactiveWindow: CFTimeInterval = 1.0

    private static let queue = DispatchQueue(label: "twidget.frame-clock", qos: .userInteractive)

    private struct State {
        var display: CGDirectDisplayID?
        var running = false
        var interactive = false
        var displayMaximum = 60
        var rate = FrameRate(minimum: 30, maximum: 60, preferred: 60)
        var tick: (@Sendable () -> Void)?
        /// Of the link subscription: a tick of a replaced or stopped one is ignored.
        var generation: UInt64 = 0
        var subscription: (any FrameLinkSubscription)?
        var timer: (any DispatchSourceTimer)?
        var linkAlive = false
        var lastLinkTick: CFTimeInterval = 0
        var watchdogDue: CFTimeInterval = 0
        var lastTick: CFTimeInterval = -.infinity
        /// The timer ticks once a second while the display sleeps: nobody sees the frames.
        var asleep = false
        var sleepCheckDue: CFTimeInterval = -.infinity
    }

    private struct Request {
        let generation: UInt64
        let display: CGDirectDisplayID?
        let rate: FrameRate
    }

    private let state: Mutex<State>
    private let links: any FrameLinkSource
    private let constrained: @Sendable () -> Bool
    private let linkTimeout: CFTimeInterval
    private let isAsleep: @Sendable (CGDirectDisplayID) -> Bool
    private let now: @Sendable () -> CFTimeInterval

    public convenience init(display: CGDirectDisplayID?) {
        self.init(display: display, links: ScreenLinkSource())
    }

    init(display: CGDirectDisplayID?, links: any FrameLinkSource, constrained: @escaping @Sendable () -> Bool = { FrameEnergy.shared.constrained }, linkTimeout: CFTimeInterval = 0.25, isAsleep: @escaping @Sendable (CGDirectDisplayID) -> Bool = { CGDisplayIsOnline($0) != 0 && CGDisplayIsAsleep($0) != 0 }, now: @escaping @Sendable () -> CFTimeInterval = { CACurrentMediaTime() }) {
        self.state = Mutex(State(display: display))
        self.links = links
        self.constrained = constrained
        self.linkTimeout = linkTimeout
        self.isAsleep = isAsleep
        self.now = now
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        return state.withLock { $0.running }
    }

    public var isInteractive: Bool {
        return state.withLock { $0.interactive }
    }

    /// The period of the rate asked for.
    public var interval: TimeInterval {
        return state.withLock { $0.rate.interval }
    }

    var usesFallbackTimer: Bool {
        return state.withLock { $0.running && !$0.linkAlive }
    }

    public func start(_ tick: @escaping @Sendable () -> Void) {
        let constrained = self.constrained()
        let request: Request? = state.withLock { state in
            if state.running {
                return nil
            }
            state.running = true
            state.generation &+= 1
            state.tick = tick
            state.rate = FrameRate.policy(interactive: state.interactive, displayMaximum: state.displayMaximum, constrained: constrained)
            state.linkAlive = false
            state.lastTick = -.infinity
            let timer = DispatchSource.makeTimerSource(queue: FrameTicker.queue)
            timer.setEventHandler { [weak self] in
                self?.timerFired()
            }
            state.timer = timer
            armFallback(&state)
            timer.resume()
            return Request(generation: state.generation, display: state.display, rate: state.rate)
        }
        if let request = request {
            subscribe(request)
        }
    }

    public func stop() {
        let constrained = self.constrained()
        let subscription: (any FrameLinkSubscription)? = state.withLock { state in
            state.interactive = false
            state.rate = FrameRate.policy(interactive: false, displayMaximum: state.displayMaximum, constrained: constrained)
            guard state.running else {
                return nil
            }
            state.running = false
            state.generation &+= 1
            state.tick = nil
            state.timer?.cancel()
            state.timer = nil
            let subscription = state.subscription
            state.subscription = nil
            return subscription
        }
        subscription?.cancel()
    }

    public func setDisplay(_ display: CGDirectDisplayID?) {
        let replaced: ((any FrameLinkSubscription)?, Request)? = state.withLock { state in
            if state.display == display {
                return nil
            }
            state.display = display
            guard state.running else {
                return nil
            }
            state.generation &+= 1
            let old = state.subscription
            state.subscription = nil
            state.linkAlive = false
            armFallback(&state)
            return (old, Request(generation: state.generation, display: display, rate: state.rate))
        }
        if let (old, request) = replaced {
            old?.cancel()
            subscribe(request)
        }
    }

    public func setInteractive(_ interactive: Bool) {
        let constrained = self.constrained()
        let change: ((any FrameLinkSubscription)?, FrameRate)? = state.withLock { state in
            state.interactive = interactive
            guard applyRate(&state, constrained: constrained) else {
                return nil
            }
            return (state.subscription, state.rate)
        }
        if let (subscription, rate) = change {
            subscription?.setRate(rate)
        }
    }

    private func subscribe(_ request: Request) {
        let generation = request.generation
        let subscription = links.subscribe(display: request.display, rate: request.rate, found: { [weak self] maximum in
            self?.screenFound(generation: generation, displayMaximum: maximum)
        }, tick: { [weak self] maximum in
            self?.linkTicked(generation: generation, displayMaximum: maximum)
        })
        let (kept, rate): (Bool, FrameRate) = state.withLock { state in
            guard state.running, state.generation == generation else {
                return (false, state.rate)
            }
            state.subscription = subscription
            return (true, state.rate)
        }
        if !kept {
            subscription.cancel()
        } else if rate != request.rate {
            subscription.setRate(rate)
        }
    }

    private func screenFound(generation: UInt64, displayMaximum: Int) {
        let constrained = self.constrained()
        let change: ((any FrameLinkSubscription)?, FrameRate)? = state.withLock { state in
            guard state.running, state.generation == generation else {
                return nil
            }
            state.displayMaximum = displayMaximum
            guard applyRate(&state, constrained: constrained) else {
                return nil
            }
            return (state.subscription, state.rate)
        }
        if let (subscription, rate) = change {
            subscription?.setRate(rate)
        }
    }

    private func linkTicked(generation: UInt64, displayMaximum: Int) {
        let constrained = self.constrained()
        let now = self.now()
        let (tick, change): ((@Sendable () -> Void)?, ((any FrameLinkSubscription)?, FrameRate)?) = state.withLock { state in
            guard state.running, state.generation == generation else {
                return (nil, nil)
            }
            let wasAlive = state.linkAlive
            state.linkAlive = true
            state.asleep = false
            state.lastLinkTick = now
            state.displayMaximum = displayMaximum
            let changed = applyRate(&state, constrained: constrained)
            // Pushed forward while the link ticks, so a healthy link costs no timer wakeups.
            if !wasAlive || state.watchdogDue - now < linkTimeout / 2 {
                armWatchdog(&state, now: now)
            }
            return (due(&state, now: now), changed ? (state.subscription, state.rate) : nil)
        }
        if let (subscription, rate) = change {
            subscription?.setRate(rate)
        }
        tick?()
    }

    private func timerFired() {
        let constrained = self.constrained()
        let now = self.now()
        let (tick, change): ((@Sendable () -> Void)?, ((any FrameLinkSubscription)?, FrameRate)?) = state.withLock { state in
            guard state.running else {
                return (nil, nil)
            }
            if state.linkAlive {
                if now - state.lastLinkTick < linkTimeout {
                    armWatchdog(&state, now: now)
                    return (nil, nil)
                }
                state.linkAlive = false
                armFallback(&state)
            }
            if now >= state.sleepCheckDue {
                state.sleepCheckDue = now + 0.5
                let asleep = isAsleep(state.display ?? CGMainDisplayID())
                if asleep != state.asleep {
                    state.asleep = asleep
                    armFallback(&state)
                }
            }
            let changed = applyRate(&state, constrained: constrained)
            return (due(&state, now: now), changed ? (state.subscription, state.rate) : nil)
        }
        if let (subscription, rate) = change {
            subscription?.setRate(rate)
        }
        tick?()
    }

    /// A link shared with a faster clock, or the link and the timer together, must not tick more often than asked.
    private func due(_ state: inout State, now: CFTimeInterval) -> (@Sendable () -> Void)? {
        if now - state.lastTick < state.rate.interval * 0.75 {
            return nil
        }
        state.lastTick = now
        return state.tick
    }

    private func applyRate(_ state: inout State, constrained: Bool) -> Bool {
        let rate = FrameRate.policy(interactive: state.interactive, displayMaximum: state.displayMaximum, constrained: constrained)
        if rate == state.rate {
            return false
        }
        state.rate = rate
        if state.running && !state.linkAlive {
            armFallback(&state)
        }
        return true
    }

    private func armFallback(_ state: inout State) {
        let interval = state.asleep ? 1 : state.rate.interval
        state.timer?.schedule(deadline: .now() + interval, repeating: interval, leeway: state.interactive ? .nanoseconds(0) : .milliseconds(1))
    }

    private func armWatchdog(_ state: inout State, now: CFTimeInterval) {
        state.watchdogDue = state.lastLinkTick + linkTimeout
        state.timer?.schedule(deadline: .now() + max(0, state.watchdogDue - now), repeating: .never, leeway: .milliseconds(20))
    }
}
