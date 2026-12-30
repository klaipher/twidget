public import AppKit

extension LiteHTMLWidgetRenderer {
    @preconcurrency @MainActor
    public func menuClick(atWindowPoint location: CGPoint, event: NSEvent) -> Bool {
        return handleMenuClick(documentView.convert(location, from: nil), event: event)
    }
}
