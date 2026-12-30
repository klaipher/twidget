public import AppKit

extension LiteHTMLWidgetRenderer {
    // Sendable: hosts in Swift 5 call it on the main thread without the annotation; the body is checked.
    @preconcurrency @MainActor
    public func menuClick(atWindowPoint location: CGPoint, event: NSEvent) -> Bool {
        return handleMenuClick(documentView.convert(location, from: nil), event: event)
    }
}
