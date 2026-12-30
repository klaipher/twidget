import Foundation
import Synchronization
public import IOSurface

/// Sendable: what changes is behind `state`; `pressure` is set once in `init`.
public final class WidgetSurfacePool: @unchecked Sendable {
    public static let shared = WidgetSurfacePool()

    private struct Key: Hashable {
        let width: Int
        let height: Int
    }

    /// IOSurfaces may be used from any thread; an idle one belongs to the pool alone.
    private struct Pooled: @unchecked Sendable {
        let surface: IOSurfaceRef
    }
    private struct State {
        var perSize = 4
        var maxBytes = 16 << 20
        var hits = 0, misses = 0, created = 0, recycled = 0
        var idle: [Key: [Pooled]] = [:]
        var bytes = 0
        var hot: [Key] = []
        var refilling = Set<Key>()
    }
    private let state = Mutex(State())
    public var perSize: Int {
        get { state.withLock { $0.perSize } }
        set { state.withLock { $0.perSize = newValue } }
    }
    public var maxBytes: Int {
        get { state.withLock { $0.maxBytes } }
        set { state.withLock { $0.maxBytes = newValue } }
    }
    public var hits: Int { state.withLock { $0.hits } }
    public var misses: Int { state.withLock { $0.misses } }
    public var created: Int { state.withLock { $0.created } }
    public var recycled: Int { state.withLock { $0.recycled } }

    private let queue = DispatchQueue(label: "twidget.surface-pool", qos: .utility)
    private var pressure: any DispatchSourceMemoryPressure?

    init(observesMemoryPressure: Bool = true) {
        guard observesMemoryPressure else {
            return
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: queue)
        source.setEventHandler { [weak self] in
            self?.purge()
        }
        source.resume()
        pressure = source
    }

    public var count: Int {
        state.withLock { $0.idle.values.reduce(0) { $0 + $1.count } }
    }

    public func take(width: Int, height: Int) -> IOSurfaceRef? {
        let key = Key(width: width, height: height)
        let surface: IOSurfaceRef? = state.withLock { s in
            var surface: IOSurfaceRef?
            if var list = s.idle[key], let index = list.lastIndex(where: { !IOSurfaceIsInUse($0.surface) }) {
                surface = list.remove(at: index).surface
                s.idle[key] = list
            }
            if surface != nil {
                s.bytes -= WidgetSurfacePool.size(of: key)
                s.hits += 1
            } else {
                s.misses += 1
            }
            if let index = s.hot.firstIndex(of: key) {
                s.hot.remove(at: index)
            }
            s.hot.append(key)
            if s.hot.count > 4 {
                let dropped = s.hot.removeFirst()
                if let gone = s.idle.removeValue(forKey: dropped) {
                    s.bytes -= gone.count * WidgetSurfacePool.size(of: dropped)
                }
            }
            return surface
        }
        scheduleRefill(key)
        return surface
    }

    public func recycle(_ surface: IOSurfaceRef) {
        let key = Key(width: IOSurfaceGetWidth(surface), height: IOSurfaceGetHeight(surface))
        let size = WidgetSurfacePool.size(of: key)
        let pooled = Pooled(surface: surface)
        state.withLock { s in
            guard s.hot.contains(key), (s.idle[key]?.count ?? 0) < s.perSize * 2, s.bytes + size <= s.maxBytes else {
                return
            }
            s.idle[key, default: []].append(pooled)
            s.bytes += size
            s.recycled += 1
        }
    }

    public func prewarm(width: Int, height: Int, count: Int = 4) {
        let key = Key(width: width, height: height)
        state.withLock { s in
            if !s.hot.contains(key) {
                s.hot.append(key)
            }
        }
        scheduleRefill(key, target: count)
    }

    public func purge() {
        // The surfaces are released outside the lock.
        let dropped = state.withLock { s in
            let dropped = s.idle
            s.idle.removeAll()
            s.bytes = 0
            return dropped
        }
        _ = dropped
    }

    private func scheduleRefill(_ key: Key, target: Int? = nil) {
        guard state.withLock({ $0.refilling.insert(key).inserted }) else {
            return
        }
        queue.async { [self] in
            refill(key, target: target ?? perSize)
        }
    }

    private func refill(_ key: Key, target: Int) {
        defer {
            state.withLock { _ = $0.refilling.remove(key) }
        }
        let size = WidgetSurfacePool.size(of: key)
        while true {
            let enough = state.withLock { s in
                !s.hot.contains(key) || (s.idle[key]?.count ?? 0) >= min(target, s.perSize) || s.bytes + size > s.maxBytes
            }
            if enough {
                return
            }
            guard let pooled = WidgetSurfacePool.make(width: key.width, height: key.height).map(Pooled.init) else {
                return
            }
            state.withLock { s in
                s.idle[key, default: []].append(pooled)
                s.bytes += size
                s.created += 1
            }
        }
    }

    private static func size(of key: Key) -> Int {
        return key.width * key.height * 4
    }

    static func make(width: Int, height: Int) -> IOSurfaceRef? {
        let properties: [CFString: Any] = [kIOSurfaceWidth: width, kIOSurfaceHeight: height, kIOSurfaceBytesPerElement: 4, kIOSurfacePixelFormat: 0x42475241]
        return IOSurfaceCreate(properties as CFDictionary)
    }

    public var status: String {
        state.withLock { s in
            "surfaces \(s.idle.values.reduce(0) { $0 + $1.count }) (\(s.bytes >> 10) KB, hits \(s.hits), misses \(s.misses), created \(s.created), recycled \(s.recycled))"
        }
    }
}
