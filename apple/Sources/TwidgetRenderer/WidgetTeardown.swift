import Foundation

public enum WidgetTeardown {
    private static let queue = DispatchQueue(label: "twidget.teardown", qos: .utility)

    public static func release(_ objects: [AnyObject]) {
        guard !objects.isEmpty else {
            return
        }
        let box = Box(objects)
        queue.asyncAfter(deadline: .now() + 0.05) {
            box.objects.removeAll()
        }
    }

    public static func flush() {
        queue.sync {}
    }

    /// Sendable: only the one block on `queue` touches it after it is handed over.
    private final class Box: @unchecked Sendable {
        var objects: [AnyObject]

        init(_ objects: [AnyObject]) {
            self.objects = objects
        }
    }
}
