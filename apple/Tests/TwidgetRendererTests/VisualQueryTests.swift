import XCTest
@testable import TwidgetRenderer

final class VisualQueryTests: XCTestCase {
    private func send(_ renderer: LiteHTMLWidgetRenderer, _ value: [String: Any]) throws {
        renderer.send(try XCTUnwrap(String(data: try JSONSerialization.data(withJSONObject: value), encoding: .utf8)))
    }

    private func make() throws -> LiteHTMLWidgetRenderer {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.schedule = { _ in }
        renderer.load()
        try send(renderer, ["type": "ops", "ops": [
            ["op": "el", "id": 7, "tag": "body", "adopt": "body", "attrs": []],
            ["op": "el", "id": 8, "tag": "div", "attrs": [["style", "width:100px;height:60px;background:red"]]],
            ["op": "ins", "parent": 7, "id": 8]
        ]])
        return renderer
    }

    private func query(_ renderer: LiteHTMLWidgetRenderer, _ kind: String) throws -> [String: Any] {
        var result: [String: Any] = [:]
        renderer.onMessage = { json in
            let message = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
            if message?["type"] as? String == "result" { result = message?["result"] as? [String: Any] ?? [:] }
        }
        try send(renderer, ["type": "query", "qid": 1, "query": ["q": kind, "id": 8]])
        return result
    }

    func testVisualWritesAndSizeReadsDoNotRenderUntilPaintIsNeeded() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        let count = renderer.layoutCount
        for (name, value) in [("color", "blue"), ("background-color", "green"), ("box-shadow", "0 2px 4px black"), ("opacity", "0.7"), ("transform", "translateY(20px)")] {
            try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": name, "value": value]]])
            XCTAssertEqual(try query(renderer, "box")["offsetHeight"] as? Double, 60)
            XCTAssertEqual(renderer.layoutCount, count, name)
        }
        _ = try query(renderer, "rect")
        XCTAssertGreaterThan(renderer.layoutCount, count)
    }

    func testPositionOffsetsAreRelativeToThePositionedParentPaddingEdge() throws {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.schedule = { _ in }
        renderer.load()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [
            ["op": "el", "id": 7, "tag": "body", "adopt": "body", "attrs": [["style", "margin:0;padding:12px"]]],
            ["op": "el", "id": 9, "tag": "div", "attrs": [["style", "position:relative;width:300px;height:180px;border:2px solid black;padding:10px"]]],
            ["op": "el", "id": 8, "tag": "div", "attrs": [["style", "position:absolute;left:20px;top:25px;width:60px;height:60px;border:1px solid red;padding:3px"]]],
            ["op": "ins", "parent": 7, "id": 9],
            ["op": "ins", "parent": 9, "id": 8]
        ]])
        let box = try query(renderer, "box")
        XCTAssertEqual(box["offsetLeft"] as? Double, 20)
        XCTAssertEqual(box["offsetTop"] as? Double, 25)
        XCTAssertEqual(box["offsetParent"] as? Double, 9)
        try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 9, "name": "transform", "value": "translate(30px,40px)"]]])
        _ = try query(renderer, "rect")
        XCTAssertEqual(try query(renderer, "box")["offsetLeft"] as? Double, 20)
        XCTAssertEqual(try query(renderer, "box")["offsetTop"] as? Double, 25)
    }

    func testOffsetDimensionsIgnoreVisualTransforms() throws {
        for (tag, style) in [("div", "display:block"), ("div", "display:inline-block"), ("textarea", "display:block"), ("div", "overflow:auto"), ("img", "display:inline")] {
            let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
            renderer.schedule = { _ in }
            renderer.load()
            defer { renderer.destroy() }
            try send(renderer, ["type": "ops", "ops": [
                ["op": "el", "id": 7, "tag": "body", "adopt": "body", "attrs": [["style", "margin:0;transform:scale(1.2);transform-origin:0 0"]]],
                ["op": "el", "id": 8, "tag": tag, "attrs": [["style", "\(style);box-sizing:content-box;width:100.25px;height:60.25px;padding:3px;border:2px solid black;transform:scale(1.5);transform-origin:0 0"]]],
                ["op": "ins", "parent": 7, "id": 8]
            ]])
            let visual = try query(renderer, "rect")
            XCTAssertEqual(visual["width"] as? Double ?? 0, 198.45, accuracy: 0.01, "\(tag) \(style)")
            XCTAssertEqual(visual["height"] as? Double ?? 0, 126.45, accuracy: 0.01, "\(tag) \(style)")
            let box = try query(renderer, "box")
            XCTAssertEqual(box["offsetWidth"] as? Double, 110, "\(tag) \(style)")
            XCTAssertEqual(box["offsetHeight"] as? Double, 70, "\(tag) \(style)")
        }
    }

    func testVisualRectCacheUpdatesAfterRotationAndAncestorTranslation() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        let initial = try query(renderer, "rect")
        try send(renderer, ["type": "ops", "ops": [
            ["op": "style", "id": 8, "name": "transform-origin", "value": "0 0"],
            ["op": "style", "id": 8, "name": "transform", "value": "rotate(90deg)"],
            ["op": "style", "id": 7, "name": "transform", "value": "translate(20px,30px)"]
        ]])
        let transformed = try query(renderer, "rect")
        XCTAssertEqual(transformed["x"] as? Double ?? 0, (try XCTUnwrap(initial["x"] as? Double)) - 40, accuracy: 0.01)
        XCTAssertEqual(transformed["y"] as? Double ?? 0, (try XCTUnwrap(initial["y"] as? Double)) + 30, accuracy: 0.01)
        XCTAssertEqual(transformed["width"] as? Double ?? 0, 60, accuracy: 0.01)
        XCTAssertEqual(transformed["height"] as? Double ?? 0, 100, accuracy: 0.01)
        XCTAssertEqual(try query(renderer, "box")["offsetWidth"] as? Double, 100)
        try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": "transform", "value": "none"]]])
        XCTAssertEqual(try query(renderer, "rect")["width"] as? Double, 100)
    }

    func testPositionOffsetsDoNotChangeWhenAnAncestorScrolls() throws {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.schedule = { _ in }
        renderer.load()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [
            ["op": "el", "id": 7, "tag": "body", "adopt": "body", "attrs": [["style", "margin:0;padding:12px"]]],
            ["op": "el", "id": 9, "tag": "div", "attrs": [["style", "position:relative;width:300px;height:100px;overflow:auto;border:2px solid black"]]],
            ["op": "el", "id": 10, "tag": "div", "attrs": [["style", "height:400px"]]],
            ["op": "el", "id": 8, "tag": "div", "attrs": [["style", "position:absolute;left:20px;top:200px;width:60px;height:60px"]]],
            ["op": "ins", "parent": 7, "id": 9],
            ["op": "ins", "parent": 9, "id": 10],
            ["op": "ins", "parent": 10, "id": 8],
            ["op": "prop", "id": 9, "name": "scrollTop", "value": 80]
        ]])
        XCTAssertEqual(try query(renderer, "box")["offsetLeft"] as? Double, 20)
        XCTAssertEqual(try query(renderer, "box")["offsetTop"] as? Double, 200)
        XCTAssertEqual(try query(renderer, "box")["offsetParent"] as? Double, 9)
    }

    func testTextareaSizeQueriesFlushValuesAndRows() throws {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.schedule = { _ in }
        renderer.load()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [
            ["op": "el", "id": 7, "tag": "body", "adopt": "body", "attrs": []],
            ["op": "el", "id": 8, "tag": "textarea", "attrs": [["style", "display:block;width:300px;height:auto;font:16px/20px monospace;padding:6px 10px;border:2px solid black"]]],
            ["op": "ins", "parent": 7, "id": 8],
            ["op": "prop", "id": 8, "name": "value", "value": "a"]
        ]])
        XCTAssertEqual(try query(renderer, "box")["offsetHeight"] as? Double, 56)
        XCTAssertEqual(try query(renderer, "box")["clientHeight"] as? Double, 52)
        try send(renderer, ["type": "ops", "ops": [["op": "prop", "id": 8, "name": "value", "value": "one\ntwo\nthree\nfour\nfive"]]])
        XCTAssertEqual(try query(renderer, "box")["offsetHeight"] as? Double, 56)
        XCTAssertEqual(try query(renderer, "box")["scrollHeight"] as? Double, 112)
        try send(renderer, ["type": "ops", "ops": [["op": "attr", "id": 8, "name": "rows", "value": "4"]]])
        XCTAssertEqual(try query(renderer, "box")["offsetHeight"] as? Double, 96)
        XCTAssertEqual(try query(renderer, "box")["clientHeight"] as? Double, 92)
        try send(renderer, ["type": "ops", "ops": [
            ["op": "style", "id": 8, "name": "box-sizing", "value": "border-box"],
            ["op": "style", "id": 8, "name": "height", "value": "40px"]
        ]])
        XCTAssertEqual(try query(renderer, "box")["clientHeight"] as? Double, 36)
        XCTAssertEqual(try query(renderer, "box")["scrollHeight"] as? Double, 112)
        try send(renderer, ["type": "ops", "ops": [["op": "prop", "id": 8, "name": "value", "value": ""]]])
        XCTAssertEqual(try query(renderer, "box")["scrollHeight"] as? Double, 36)
    }

    func testStickyOffsetsIncludeTheAppliedStickyPosition() throws {
        let renderer = LiteHTMLWidgetRenderer(theme: "light", width: 400)
        renderer.schedule = { _ in }
        renderer.load()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [
            ["op": "el", "id": 7, "tag": "body", "adopt": "body", "attrs": [["style", "margin:0;padding:12px"]]],
            ["op": "el", "id": 9, "tag": "div", "attrs": [["style", "position:relative;width:300px;height:70px;overflow:auto;border:2px solid black"]]],
            ["op": "el", "id": 10, "tag": "div", "attrs": [["style", "height:25px"]]],
            ["op": "el", "id": 8, "tag": "div", "attrs": [["style", "position:sticky;top:0;height:20px"]]],
            ["op": "el", "id": 11, "tag": "div", "attrs": [["style", "height:200px"]]],
            ["op": "ins", "parent": 7, "id": 9],
            ["op": "ins", "parent": 9, "id": 10],
            ["op": "ins", "parent": 9, "id": 8],
            ["op": "ins", "parent": 9, "id": 11]
        ]])
        XCTAssertEqual(try query(renderer, "box")["offsetTop"] as? Double, 25)
        try send(renderer, ["type": "ops", "ops": [["op": "prop", "id": 9, "name": "scrollTop", "value": 80]]])
        XCTAssertEqual(try query(renderer, "box")["offsetTop"] as? Double, 80)
        XCTAssertEqual(try query(renderer, "box")["offsetParent"] as? Double, 9)
    }

    func testLayoutMutationAfterVisualWritesStillFlushes() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [
            ["op": "style", "id": 8, "name": "color", "value": "green"],
            ["op": "style", "id": 8, "name": "height", "value": "90px"]
        ]])
        XCTAssertEqual(try query(renderer, "box")["offsetHeight"] as? Double, 90)
    }

    func testVisualWritesCoalesceAndEventuallyPaint() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        var scheduled: [() -> Void] = []
        renderer.schedule = { scheduled.append($0) }
        let count = renderer.layoutCount
        for color in ["blue", "green", "yellow"] {
            try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": "color", "value": color]]])
        }
        XCTAssertEqual(renderer.layoutCount, count)
        XCTAssertEqual(scheduled.count, 1)
        scheduled.forEach { $0() }
        XCTAssertEqual(renderer.layoutCount, count + 1)
        XCTAssertEqual(try query(renderer, "cs")["color"] as? String, "rgb(255, 255, 0)")
    }

    func testComputedStylesFlushPendingVisualWrites() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        let count = renderer.layoutCount
        try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": "color", "value": "blue"]]])
        XCTAssertEqual(try query(renderer, "cs")["color"] as? String, "rgb(0, 0, 255)")
        XCTAssertGreaterThan(renderer.layoutCount, count)
    }

    func testComputedLineHeightPreservesNormalAndResolvesLengths() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": "line-height", "value": "normal"]]])
        XCTAssertEqual(try query(renderer, "cs")["line-height"] as? String, "normal")
        try send(renderer, ["type": "ops", "ops": [
            ["op": "style", "id": 8, "name": "font-size", "value": "20px"],
            ["op": "style", "id": 8, "name": "line-height", "value": "1.5"]
        ]])
        XCTAssertEqual(try query(renderer, "cs")["line-height"] as? String, "30px")
    }

    func testVisualFeedbackAfterUserInputRendersImmediately() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        let count = renderer.layoutCount
        renderer.noteUserInput()
        try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": "color", "value": "blue"]]])
        XCTAssertGreaterThan(renderer.layoutCount, count)
        XCTAssertEqual(try query(renderer, "cs")["color"] as? String, "rgb(0, 0, 255)")
    }

    func testStyleAttributeSelectorsDisableTheVisualShortcut() throws {
        let renderer = try make()
        defer { renderer.destroy() }
        try send(renderer, ["type": "ops", "ops": [
            ["op": "el", "id": 9, "tag": "style", "attrs": []],
            ["op": "text", "id": 10, "data": "div[style*=blue]{height:120px!important}"],
            ["op": "ins", "parent": 9, "id": 10],
            ["op": "ins", "parent": 7, "id": 9]
        ]])
        let count = renderer.layoutCount
        try send(renderer, ["type": "ops", "ops": [["op": "style", "id": 8, "name": "color", "value": "blue"]]])
        XCTAssertGreaterThan(renderer.layoutCount, count)
    }
}
