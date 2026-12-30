import Foundation
import Synchronization
import IOSurface

enum WidgetTileSpares {
    final class Reservation {
        private let surface: IOSurfaceRef
        private var transferred = false

        init(_ surface: IOSurfaceRef) {
            self.surface = surface
        }

        func transfer() {
            transferred = true
        }

        deinit {
            if !transferred {
                WidgetTileSpares.release(surface)
                if WidgetDocumentView.recycleSurfaces {
                    WidgetSurfacePool.shared.recycle(surface)
                }
            }
        }
    }

    static let enabled = ProcessInfo.processInfo.environment["TW_NO_TILE_SPARES"] == nil
    static let budgetBytes = (ProcessInfo.processInfo.environment["TW_TILE_SPARE_MB"].flatMap { Int($0) } ?? 32) << 20
    static let streakNeeded = 2
    static let idleSeconds: CFTimeInterval = 0.1
    private struct State {
        var bytes = 0
        var pressureEpoch = 0
        var source: any DispatchSourceMemoryPressure?
        var granted = 0
        var reused = 0
        var peakBytes = 0
    }
    private static let state = Mutex(State())
    public static var granted: Int { state.withLock { $0.granted } }
    public static var reused: Int { state.withLock { $0.reused } }
    public static var peakBytes: Int { state.withLock { $0.peakBytes } }

    static func size(_ surface: IOSurfaceRef) -> Int {
        return IOSurfaceGetAllocSize(surface)
    }

    static func reserve(_ surface: IOSurfaceRef) -> Bool {
        installPressureHandler()
        let size = size(surface)
        return state.withLock { s in
            guard s.bytes + size <= budgetBytes else {
                return false
            }
            s.bytes += size
            s.granted += 1
            s.peakBytes = max(s.peakBytes, s.bytes)
            return true
        }
    }

    static func release(_ surface: IOSurfaceRef) {
        let size = size(surface)
        state.withLock { $0.bytes = max(0, $0.bytes - size) }
    }

    static func noteReuse() {
        state.withLock { $0.reused += 1 }
    }

    static var epoch: Int {
        state.withLock { $0.pressureEpoch }
    }

    static var currentBytes: Int {
        state.withLock { $0.bytes }
    }

    static func simulatePressure() {
        state.withLock { $0.pressureEpoch += 1 }
    }

    private static func installPressureHandler() {
        state.withLock { s in
            if s.source != nil {
                return
            }
            let made = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
            made.setEventHandler {
                simulatePressure()
            }
            made.resume()
            s.source = made
        }
    }
}
