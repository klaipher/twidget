public import AppKit
import Foundation
import HTMLSandbox
import Synchronization
import TwidgetFrameClock

public protocol HTMLScriptHost: AnyObject {
    func scriptDidChange(_ script: HTMLScript)
}

/// Sendable: what other threads read is in `shared`; `host` is set and read on the main thread; everything else
/// is only touched on the engine's thread.
public final class HTMLScript: @unchecked Sendable {
    private static let maxTimers = 16
    private static let maxHTMLLength = 256 * 1024
    private static let maxLogLines = 200
    private static let minTimerInterval: TimeInterval = 0.050
    private static let transitionWindow: CFTimeInterval = 0.8
    private static let transitions = ["fade", "slide-left", "slide-right", "slide-up", "slide-down", "pop", "move", "none"]

    public weak var host: any HTMLScriptHost?
    private struct Configuration {
        var runtime: any HTMLScriptRuntime = JSCScriptRuntime.shared
        var errorMarkup: @Sendable (String, Bool) -> String = { message, stopped in
            return "\n<div class=\"lc-script-error\">⚠︎ \(message)\(stopped ? " · <a href=\"chat:restart-script\">↻ Restart</a>" : "")</div>"
        }
        var libraryFactories: [String: @Sendable () -> any HTMLScriptLibrary] = [:]
    }
    private static let configuration = Mutex(Configuration())
    public static var runtime: any HTMLScriptRuntime {
        get { configuration.withLock { $0.runtime } }
        set { configuration.withLock { $0.runtime = newValue } }
    }
    public static var errorMarkup: @Sendable (_ escapedMessage: String, _ stopped: Bool) -> String {
        get { configuration.withLock { $0.errorMarkup } }
        set { configuration.withLock { $0.errorMarkup = newValue } }
    }
    public static var libraryFactories: [String: @Sendable () -> any HTMLScriptLibrary] {
        get { configuration.withLock { $0.libraryFactories } }
        set { configuration.withLock { $0.libraryFactories = newValue } }
    }
    public let libraries: [String: any HTMLScriptLibrary]

    public static func setDisplay(_ display: CGDirectDisplayID) {
        let engine = HTMLScriptEngine.shared
        engine.perform {
            engine.setDisplay(display)
        }
    }

    private let engine = HTMLScriptEngine.shared
    private let source: String
    private let libraryOrder: [String]
    private let staticHTML: String
    private let styles: NSString

    private struct Shared {
        var html: String
        var transition: String?
        var stopped = false
        var error: String?
        var log: [String] = []
        var lastCall: Double = 0
        var total: Double = 0
        var frames = 0
        var visible = false
        var started = false
    }
    private let shared: Mutex<Shared>

    private var context: any HTMLScriptContext?
    private var started = false
    private var starting = false
    private var stopped = false
    private var error: String?
    private var pendingError: String?
    private var pendingTransition: String?
    private var pendingTransitionTime: CFTimeInterval = 0
    private var rendered: NSString?
    private var html: NSString
    private var log: [String] = []
    private var dueTimeouts: [Int] = []
    private var framesWanted = false
    private var framePending = false
    private var needsRender = false
    private var renderScheduled = false
    private var lastRenderTime: CFTimeInterval = 0
    private var handlingAction = false
    /// Until when input to this script asks for the display's full rate.
    private(set) var interactiveUntil: CFTimeInterval = 0
    private var budget = CpuBudget(cpuLimitMs: HTMLScriptEngine.callLimit * 1000, cpuQuotaMs: 200, cpuQuotaWindowMs: 1000, cpuKillAfterMs: 0)
    private let clockOrigin = CACurrentMediaTime()

    public static func make(html: String) -> HTMLScript? {
        guard let patterns = patterns else {
            return nil
        }
        let ns = html as NSString
        let blocks = patterns.scriptBlock.matches(in: html, range: NSRange(location: 0, length: ns.length))
        if blocks.isEmpty {
            return nil
        }
        let source = blocks.map { ns.substring(with: $0.range(at: 1)) }.joined(separator: "\n")
        let libraries = patterns.library.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)).lowercased() }
        return HTMLScript(source: source, libraries: libraries, staticHTML: stripScripts(html, patterns), patterns: patterns)
    }

    private init(source: String, libraries: [String], staticHTML: String, patterns: Patterns) {
        self.source = source
        var made: [String: any HTMLScriptLibrary] = [:]
        var order: [String] = []
        for name in libraries where made[name] == nil {
            if let factory = HTMLScript.libraryFactories[name] {
                made[name] = factory()
                order.append(name)
            }
        }
        self.libraries = made
        self.libraryOrder = order
        self.staticHTML = staticHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        self.styles = HTMLScript.styleBlocks(self.staticHTML, patterns) as NSString
        self.html = self.staticHTML as NSString
        self.shared = Mutex(Shared(html: self.staticHTML))
    }

    public func library<T: HTMLScriptLibrary>(_ type: T.Type) -> T? {
        return libraryOrder.lazy.compactMap { self.libraries[$0] as? T }.first
    }

    public var currentHTML: String {
        if !isStarted {
            engine.performAndWait { [self] in
                if !started {
                    start()
                }
            }
        }
        return shared.withLock { $0.html }
    }

    public var transition: String? {
        shared.withLock { $0.transition }
    }

    public var isStopped: Bool {
        shared.withLock { $0.stopped }
    }

    public var errorText: String? {
        shared.withLock { $0.error }
    }

    public var logLines: [String] {
        shared.withLock { $0.log }
    }

    public var lastCallMilliseconds: Double {
        shared.withLock { $0.lastCall }
    }

    public var totalMilliseconds: Double {
        shared.withLock { $0.total }
    }

    public var frameCount: Int {
        shared.withLock { $0.frames }
    }

    private var isStarted: Bool {
        shared.withLock { $0.started }
    }

    public func setVisible(_ visible: Bool) {
        let changed = shared.withLock { state in
            let changed = state.visible != visible
            state.visible = visible
            return changed
        }
        if changed, visible {
            engine.perform { [weak self] in
                self?.becameVisible()
            }
        }
    }

    private var isVisible: Bool {
        shared.withLock { $0.visible }
    }

    public func performAction(_ name: String, value: String?) {
        engine.perform { [weak self] in
            self?.runAction(name, value: value)
        }
    }

    public func performInput(_ type: String, _ a: HTMLScriptValue, _ b: Double) {
        engine.perform { [weak self] in
            self?.runInput(type, a, b)
        }
    }

    private func start() {
        assert(engine.thread.isCurrent)
        started = true
        starting = true
        shared.withLock { $0.started = true }
        let context = HTMLScript.runtime.makeContext(name: "HTML message", callLimit: HTMLScriptEngine.callLimit)
        self.context = context
        let native: HTMLScriptNativeCall = { [weak self] name, arguments in
            self?.native(name, arguments)
        }
        call("boot") {
            try context.boot(prelude: htmlScriptPrelude, native: HTMLScript.nativeFunctions, call: native, arguments: [.number(Double(HTMLScript.maxTimers)), .number(Double(HTMLScript.maxHTMLLength)), .array(HTMLScript.transitions.map { .string($0) })])
            return .undefined
        }
        for name in libraryOrder {
            guard let library = libraries[name] else {
                continue
            }
            call("boot") {
                try library.install(in: context, limit: HTMLScriptEngine.libraryLimit)
                return .undefined
            }
        }
        let source = self.source
        call("boot") {
            try context.evaluate(source, name: "message.js", timeLimit: nil)
            return .undefined
        }
        renderNow()
        starting = false
    }

    private static let nativeFunctions = ["schedule", "cancel", "update", "requestFrame", "log", "transition", "copy"]

    private func native(_ name: String, _ arguments: [HTMLScriptValue]) {
        func number(_ index: Int) -> Double {
            return index < arguments.count ? arguments[index].numberValue ?? .nan : .nan
        }
        func string(_ index: Int) -> String {
            guard index < arguments.count else {
                return "undefined"
            }
            switch arguments[index] {
            case let .string(value):
                return value
            case let .number(value):
                return value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
            case let .bool(value):
                return value ? "true" : "false"
            case .null:
                return "null"
            default:
                return "undefined"
            }
        }
        func integer(_ index: Int) -> Int {
            let value = number(index)
            return value.isFinite ? Int(max(min(value, Double(Int32.max)), Double(Int32.min))) : 0
        }
        switch name {
        case "schedule":
            scheduleTimer(integer(0), milliseconds: number(1).isNaN ? 0 : number(1), repeats: arguments.count > 2 && arguments[2].isTruthy)
        case "cancel":
            cancelTimer(integer(0))
        case "update":
            setNeedsRender()
        case "requestFrame":
            requestFrame()
        case "log":
            appendLog(string(1), level: string(0))
        case "transition":
            requestTransition(string(0))
        case "copy":
            copyText(string(0))
        default:
            break
        }
    }

    private func now() -> Double {
        return (CACurrentMediaTime() - clockOrigin) * 1000
    }

    @discardableResult
    private func call(_ kind: String, _ body: () throws -> HTMLScriptValue) -> HTMLScriptValue? {
        if stopped {
            return nil
        }
        engine.beginCall()
        let t0 = CACurrentMediaTime()
        var result: HTMLScriptValue?
        var failure: HTMLScriptError?
        do {
            result = try body()
        } catch let error as HTMLScriptError {
            failure = error
        } catch {
            failure = HTMLScriptError(.exception, "\(error)")
        }
        let elapsed = CACurrentMediaTime() - t0
        let memoryBefore = engine.footprintBaseline
        let memoryAfter = elapsed > 0.002 ? HTMLScriptEngine.footprint() : 0
        budget.record(kind, cpuMs: elapsed * 1000, now: now())
        shared.withLock { state in
            state.lastCall = elapsed * 1000
            state.total += elapsed * 1000
        }

        if failure?.kind == .timeLimit {
            unsafe stop(reason: String(format: "a call ran longer than %.0f ms", HTMLScriptEngine.callLimit * 1000))
            return nil
        }
        if failure?.kind == .outOfMemory || (memoryAfter > memoryBefore && memoryAfter - memoryBefore > HTMLScriptEngine.memoryLimitBytes) {
            stop(reason: "it used more than \(HTMLScriptEngine.memoryLimitBytes >> 20) MB of memory in one call")
            return nil
        }
        if let failure = failure {
            let message = failure.message.isEmpty ? "Uncaught exception" : failure.message
            pendingError = message
            appendLog(message, level: "error")
            return nil
        }
        return result
    }

    private func stop(reason: String) {
        stopped = true
        let message = "Script stopped: " + reason
        error = message
        appendLog(message, level: "error")
        engine.cancelTimers(for: self)
        dueTimeouts.removeAll()
        framesWanted = false
        engine.cancelFrames(for: self)
        context = nil
        shared.withLock { $0.stopped = true }
        publish()
    }

    private func renderNow() {
        needsRender = false
        lastRenderTime = CACurrentMediaTime()
        let out = call("frame") { try context?.invoke("callRender", []) ?? .undefined }
        if case let .string(text)? = out {
            rendered = text as NSString
        }
        if !stopped {
            error = pendingError
        }
        pendingError = nil
        publish()
    }

    private func publish() {
        var html: NSString = rendered.map { styles.appending($0 as String) as NSString } ?? staticHTML as NSString
        if let error = error {
            html = html.appending(HTMLScript.errorMarkup(HTMLScript.escape(error), stopped)) as NSString
        }
        if pendingTransition != nil, CACurrentMediaTime() - pendingTransitionTime > HTMLScript.transitionWindow {
            pendingTransition = nil
        }
        let publishedError = error
        shared.withLock { $0.error = publishedError }
        if html.isEqual(to: self.html as String) {
            return
        }
        let transition = starting ? nil : pendingTransition
        pendingTransition = nil
        self.html = html
        let text = html as String
        shared.withLock { state in
            state.html = text
            state.transition = transition
        }
        if !starting {
            engine.scriptChanged(self)
        }
    }

    func deliverChange() {
        host?.scriptDidChange(self)
    }

    private func requestTransition(_ kind: String) {
        if stopped || starting {
            return
        }
        pendingTransition = kind == "none" ? nil : kind
        pendingTransitionTime = CACurrentMediaTime()
    }

    private func setNeedsRender() {
        if stopped {
            return
        }
        needsRender = true
        if renderScheduled {
            return
        }
        renderScheduled = true
        let wait = max(0, lastRenderTime + engine.frameInterval - CACurrentMediaTime())
        let render: @Sendable () -> Void = { [weak self] in
            guard let self = self else {
                return
            }
            self.renderScheduled = false
            if self.needsRender, self.isVisible {
                self.renderNow()
            }
        }
        if wait > 0 {
            engine.perform(after: wait, render)
        } else {
            engine.perform(render)
        }
    }

    private func noteInput() {
        interactiveUntil = CACurrentMediaTime() + FrameTicker.interactiveWindow
    }

    private func runAction(_ name: String, value: String?) {
        noteInput()
        if !started {
            start()
        }
        guard !stopped, let context = context else {
            return
        }
        let argument: HTMLScriptValue = value.map { .string($0) } ?? .undefined
        handlingAction = true
        call("event") { try context.invoke("callAction", [.string(name), argument]) }
        handlingAction = false
        renderNow()
    }

    private func runInput(_ type: String, _ a: HTMLScriptValue, _ b: Double) {
        noteInput()
        if !started {
            start()
        }
        guard !stopped else {
            return
        }
        handlingAction = true
        call("event") { try context?.invoke("callInput", [.string(type), a, .number(b)]) ?? .undefined }
        handlingAction = false
        renderNow()
    }

    private func copyText(_ text: String) {
        guard handlingAction, !text.isEmpty else {
            return
        }
        DispatchQueue.main.async {
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(text, forType: .string)
        }
    }

    private func scheduleTimer(_ id: Int, milliseconds: Double, repeats: Bool) {
        if stopped {
            return
        }
        let interval = max(HTMLScript.minTimerInterval, milliseconds / 1000)
        engine.scheduleTimer(for: self, id: id, interval: interval, repeats: repeats)
    }

    private func cancelTimer(_ id: Int) {
        engine.cancelTimer(for: self, id: id)
        dueTimeouts.removeAll { $0 == id }
    }

    func timerFired(_ id: Int, repeats: Bool) {
        if !isVisible {
            if !repeats, !dueTimeouts.contains(id) {
                dueTimeouts.append(id)
            }
            return
        }
        if case let .defer_(retryAt) = budget.decide("timer", now: now()) {
            if !repeats {
                engine.perform(after: max(0, retryAt - now()) / 1000) { [weak self] in
                    self?.timerFired(id, repeats: false)
                }
            }
            return
        }
        call("timer") { try context?.invoke("fire", [.number(Double(id))]) ?? .undefined }
        setNeedsRender()
    }

    private func requestFrame() {
        if stopped {
            return
        }
        framesWanted = true
        if !isVisible {
            framePending = true
            return
        }
        engine.requestFrame(for: self)
    }

    func frameTick() {
        guard framesWanted, !stopped else {
            return
        }
        if !isVisible {
            framePending = true
            return
        }
        if case let .defer_(retryAt) = budget.decide("frame", now: now()) {
            engine.perform(after: max(0, retryAt - now()) / 1000) { [weak self] in
                guard let self = self, self.framesWanted else {
                    return
                }
                self.engine.requestFrame(for: self)
            }
            return
        }
        framesWanted = false
        let more = call("frame") { try context?.invoke("frame", []) ?? .undefined }
        shared.withLock { $0.frames += 1 }
        if let more = more, more.isTruthy {
            framesWanted = true
            engine.requestFrame(for: self)
        }
        renderNow()
    }

    private func becameVisible() {
        guard started, !stopped, isVisible else {
            return
        }
        let due = dueTimeouts
        dueTimeouts.removeAll()
        for id in due {
            call("timer") { try context?.invoke("fire", [.number(Double(id))]) ?? .undefined }
            needsRender = true
        }
        if needsRender {
            renderNow()
        }
        if framePending {
            framePending = false
            requestFrame()
        }
    }

    private func appendLog(_ text: String, level: String) {
        let line = level == "log" ? text : "[\(level)] \(text)"
        log.append(line)
        if log.count > HTMLScript.maxLogLines {
            log.removeFirst(log.count - HTMLScript.maxLogLines)
        }
        let lines = log
        shared.withLock { $0.log = lines }
    }

    /// How a message is taken apart. All or none: a message whose scripts could not be cut out is not run at all.
    private struct Patterns {
        let scriptBlock: NSRegularExpression
        let library: NSRegularExpression
        let scriptTag: NSRegularExpression
        let styleBlock: NSRegularExpression

        init() throws {
            scriptBlock = try NSRegularExpression(pattern: "<script\\b[^>]*>([\\s\\S]*?)</script\\s*>", options: [.caseInsensitive])
            library = try NSRegularExpression(pattern: "<script\\b[^>]*\\bsrc\\s*=\\s*[\"']app:([a-zA-Z0-9-]+)[\"'][^>]*>", options: [.caseInsensitive])
            scriptTag = try NSRegularExpression(pattern: "</?script\\b[^>]*>", options: [.caseInsensitive])
            styleBlock = try NSRegularExpression(pattern: "<style\\b[^>]*>[\\s\\S]*?</style\\s*>", options: [.caseInsensitive])
        }
    }

    private static let patterns: Patterns? = {
        return try? Patterns()
    }()

    private static func stripScripts(_ html: String, _ patterns: Patterns) -> String {
        let range = NSRange(location: 0, length: (html as NSString).length)
        let withoutBlocks = patterns.scriptBlock.stringByReplacingMatches(in: html, range: range, withTemplate: "")
        return patterns.scriptTag.stringByReplacingMatches(in: withoutBlocks, range: NSRange(location: 0, length: (withoutBlocks as NSString).length), withTemplate: "")
    }

    private static func styleBlocks(_ html: String, _ patterns: Patterns) -> String {
        let ns = html as NSString
        return patterns.styleBlock.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) + "\n" }.joined()
    }

    private static func escape(_ text: String) -> String {
        return text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>")
    }
}
