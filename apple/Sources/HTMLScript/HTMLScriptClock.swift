import CoreGraphics
import CoreVideo
import Foundation
import Synchronization

/// Sendable: the display link thread only touches `pending` (atomic) and `deliver` (immutable); the rest belongs
/// to the thread `deliver` runs its blocks on.
///
/// CVDisplayLink is deprecated and stays: a CADisplayLink comes only from a view, window or screen on the main thread and
/// ticks a run loop, while this clock is started and stopped on the script thread and knows only a display id.
@diagnose(DeprecatedDeclaration, as: ignored, reason: "CVDisplayLink ticks a display id on the caller's executor")
final class HTMLScriptClock: @unchecked Sendable {
    private var link: CVDisplayLink?
    private let pending = Atomic<Bool>(false)
    private var display: CGDirectDisplayID
    private let deliver: (@escaping @Sendable () -> Void) -> Void
    private let tick: () -> Void

    private(set) var interval: TimeInterval = 1.0 / 60

    init(display: CGDirectDisplayID, deliver: @escaping (@escaping @Sendable () -> Void) -> Void, tick: @escaping () -> Void) {
        self.display = display
        self.deliver = deliver
        self.tick = tick
    }

    deinit {
        stop()
    }

    var isRunning: Bool {
        return link != nil
    }

    func start() {
        if link != nil {
            return
        }
        var created: CVDisplayLink?
        guard unsafe CVDisplayLinkCreateWithCGDisplay(display, &created) == kCVReturnSuccess, let link = created else {
            return
        }
        let opaque = unsafe Unmanaged.passUnretained(self).toOpaque()
        unsafe CVDisplayLinkSetOutputCallback(link, { _, _, _, _, _, context in
            guard let context = unsafe context else {
                return kCVReturnSuccess
            }
            unsafe Unmanaged<HTMLScriptClock>.fromOpaque(context).takeUnretainedValue().fire()
            return kCVReturnSuccess
        }, unsafe opaque)
        updateInterval(link)
        self.link = link
        CVDisplayLinkStart(link)
    }

    func stop() {
        guard let link = link else {
            return
        }
        CVDisplayLinkStop(link)
        self.link = nil
        pending.store(false, ordering: .relaxed)
    }

    func setDisplay(_ display: CGDirectDisplayID) {
        if display == self.display {
            return
        }
        self.display = display
        if let link = link {
            CVDisplayLinkSetCurrentCGDisplay(link, display)
            updateInterval(link)
        }
    }

    private func updateInterval(_ link: CVDisplayLink) {
        let period = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(link)
        if period.timeScale > 0, period.timeValue > 0 {
            interval = max(1.0 / 240, Double(period.timeValue) / Double(period.timeScale))
        } else {
            interval = 1.0 / 60
        }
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
            if self.link != nil {
                self.tick()
            }
        }
    }
}
