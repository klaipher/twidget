public import Foundation
import Synchronization

/// What a frame clock asks of its display, in frames per second.
public struct FrameRate: Equatable, Sendable {
    public var minimum: Int
    public var maximum: Int
    public var preferred: Int

    public init(minimum: Int, maximum: Int, preferred: Int) {
        self.minimum = minimum
        self.maximum = maximum
        self.preferred = preferred
    }

    public var interval: TimeInterval {
        return 1.0 / Double(preferred)
    }

    /// The display's full rate only while the user interacts, 60 otherwise, 30 in Low Power Mode or when hot.
    public static func policy(interactive: Bool, displayMaximum: Int, constrained: Bool) -> FrameRate {
        if constrained {
            return FrameRate(minimum: 24, maximum: 30, preferred: 30)
        }
        let display = displayMaximum > 0 ? displayMaximum : 60
        if interactive {
            return FrameRate(minimum: min(80, display), maximum: display, preferred: display)
        }
        let preferred = min(60, display)
        return FrameRate(minimum: min(30, preferred), maximum: preferred, preferred: preferred)
    }

    /// The rate of one link that serves several clocks.
    static func merged(_ rates: [FrameRate]) -> FrameRate? {
        guard let first = rates.first else {
            return nil
        }
        return rates.dropFirst().reduce(first) { merged, rate in
            FrameRate(minimum: max(merged.minimum, rate.minimum), maximum: max(merged.maximum, rate.maximum), preferred: max(merged.preferred, rate.preferred))
        }
    }
}

/// Low Power Mode and thermal pressure, kept current by their notifications. Any thread.
final class FrameEnergy: Sendable {
    static let shared = FrameEnergy()

    private let flag = Atomic<Bool>(false)

    var constrained: Bool {
        return flag.load(ordering: .relaxed)
    }

    private init() {
        // Reading before observing: the thermal notification is posted only to a process that has asked once.
        refresh()
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.refresh()
            }
        }
    }

    private func refresh() {
        let info = ProcessInfo.processInfo
        flag.store(FrameEnergy.isConstrained(lowPower: info.isLowPowerModeEnabled, thermal: info.thermalState), ordering: .relaxed)
    }

    static func isConstrained(lowPower: Bool, thermal: ProcessInfo.ThermalState) -> Bool {
        return lowPower || thermal == .serious || thermal == .critical
    }
}
