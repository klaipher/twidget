import Foundation
import Synchronization

final class WidgetRasterLifetime: Sendable {
    private let active = Atomic<Bool>(true)

    var isActive: Bool {
        active.load(ordering: .acquiring)
    }

    func cancel() {
        active.store(false, ordering: .releasing)
    }
}
