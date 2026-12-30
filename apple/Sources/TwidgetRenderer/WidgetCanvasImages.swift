public import AppKit
import LiteHTML
import Synchronization

public enum WidgetCanvasImages {
    public static var fallback: (@Sendable (String) -> NSImage?)? {
        get { state.withLock { $0.fallback } }
        set { state.withLock { $0.fallback = newValue } }
    }

    // Sendable: set once and read under `state`'s lock; the canvas is asked for its picture by the layout, on the executor that draws it.
    private struct Weak: @unchecked Sendable {
        weak var canvas: WidgetCanvas?
        init(_ canvas: WidgetCanvas) {
            self.canvas = canvas
        }
    }

    private struct State {
        var fallback: (@Sendable (String) -> NSImage?)?
        var canvases: [String: Weak] = [:]
        var installed = false
    }
    private static let state = Mutex(State())

    static var registeredCount: Int {
        state.withLock { $0.canvases.count }
    }

    static func install() {
        guard state.withLock({ s in
            if s.installed {
                return false
            }
            s.installed = true
            return true
        }) else {
            return
        }
        let previous = LHImages.provider
        LHImages.setProvider { url in
            if url.hasPrefix("twcanvas:") {
                return WidgetCanvasImages.image(url)
            }
            return previous?(url) ?? WidgetCanvasImages.fallback?(url)
        }
    }

    static func register(_ key: String, _ canvas: WidgetCanvas) {
        let entry = Weak(canvas)
        state.withLock { $0.canvases[key] = entry }
    }

    static func unregister(_ key: String) {
        state.withLock { $0.canvases[key] = nil }
    }

    private static let placeholder: CGImage? = {
        let ctx = unsafe CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace.widgetSRGB, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return ctx?.makeImage()
    }()

    private static func image(_ url: String) -> NSImage? {
        let body = url.dropFirst("twcanvas:".count)
        guard let dash = body.lastIndex(of: "-") else {
            return nil
        }
        let tail = body[body.index(after: dash)...]
        let key = String(body[..<dash])
        let canvas = state.withLock { $0.canvases[key] }?.canvas
        if tail.hasPrefix("p") {
            guard let target = canvas, target.width > 0, target.height > 0, let clear = placeholder else {
                return nil
            }
            return NSImage(cgImage: clear, size: NSSize(width: target.width, height: target.height))
        }
        guard let version = Int(tail), let target = canvas, target.version == version, let image = target.image else {
            return nil
        }
        return NSImage(cgImage: image, size: NSSize(width: target.width, height: target.height))
    }
}
