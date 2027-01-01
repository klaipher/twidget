import CoreGraphics
import Foundation
import Synchronization
import TwidgetFrameClock

/// Sendable: the ticking thread only touches `pending` (atomic), `ticker` (Sendable) and `deliver` (immutable); `tick`
/// runs on the thread `deliver` runs its blocks on.
final class HTMLScriptClock: @unchecked Sendable {
    private let ticker: FrameTicker
    private let pending = Atomic<Bool>(false)
    private let deliver: (@escaping @Sendable () -> Void) -> Void
    private let tick: () -> Void

    init(display: CGDirectDisplayID, deliver: @escaping (@escaping @Sendable () -> Void) -> Void, tick: @escaping () -> Void) {
        self.ticker = FrameTicker(display: display)
        self.deliver = deliver
        self.tick = tick
    }

    deinit {
        stop()
    }

    var interval: TimeInterval {
        return ticker.interval
    }

    var isRunning: Bool {
        return ticker.isRunning
    }

    var isInteractive: Bool {
        return ticker.isInteractive
    }

    func start() {
        ticker.start { [weak self] in
            self?.fire()
        }
    }

    func stop() {
        ticker.stop()
        pending.store(false, ordering: .relaxed)
    }

    func setDisplay(_ display: CGDirectDisplayID) {
        ticker.setDisplay(display)
    }

    func setInteractive(_ interactive: Bool) {
        ticker.setInteractive(interactive)
    }

    private func fire() {
        if pending.exchange(true, ordering: .acquiringAndReleasing) {
            return
        }
        deliver { [weak self] in
            guard let self = self else {
                return
            }
            self.pending.store(false, ordering: .releasing)
            if self.ticker.isRunning {
                self.tick()
            }
        }
    }
}
