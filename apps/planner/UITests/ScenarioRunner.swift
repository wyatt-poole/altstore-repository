import XCTest

// Runs scripted UI scenarios against the real app in the Simulator.
//
// Scenarios are JSON files (UITests/scenarios/<name>.json), so new flows need no Swift:
//
//   {"name": "...", "steps": [ {"do": "tap", "label": "Done"}, ... ]}
//
// Steps ("do"):
//   launch        {"fresh": true} = start as a first launch (setup screen); "setup": true opens the setup link
//   reset_server  put the seed state back on the server (done automatically before every scenario)
//   tap           find an element and tap it. "count" + "interval" tap again on the same spot (rapid taps)
//   double_tap    two taps as fast as the system makes them
//   long_press    "seconds" (default 1.2)
//   swipe         "dir": left | right | up | down on the element (rows: {"row": "title"})
//   scroll        "dir": up | down (the whole screen), "times" (default 1)
//   type          "text" into the focused field (or the found field first); "submit": true presses return
//   wait          "seconds"
//   wait_for      wait until an element exists ("timeout", default 10); "gone": true waits for it to go away;
//                 "scroll": true also scrolls down the list to look for it
//   expect        like wait_for but a miss is recorded as a failure and the scenario goes on
//   screenshot    "name"
//   server        POST {base}api/action with {"op", "args"} straight to the server (another device editing)
//   expect_item   read the server state: item "id" field "field" (d, m, t ...) must equal "equals";
//                 "in_day": "today" | "tomorrow" | "trash" checks where it is
//   open_url      open any URL in the app
//   drag          press a row, then drag it onto "to" (a selector, e.g. {"row": "Lab report"}); "to_dy" = where on
//                 the target to drop (0 top ... 1 bottom, default 0.5), "hold" = press seconds before moving (default 1),
//                 "velocity" = points per second while moving (default: XCTest's default)
//   expect_order  server state: item "first" sits above item "then" in the same day
//   expect_count  server state: the list state["key"] (notes, proposals ...) has "equals" entries
//   server        also {"path": "api/propose", "body": {...}} to POST any other route
//   launch        "look": "default" leaves the look to the app's own switch (no -classicLook argument)
//
// Finding elements (any step that needs one):
//   "label": exact accessibility label     "contains": text the label contains
//   "row": a list row whose text contains this (cells first, then buttons)
//   "id": accessibility identifier         "type": button | text | cell | field | switch | any (default: any)
//   "placeholder": a text field whose placeholder contains this
//   "value": only matches whose value is this (a switch: "1" on, "0" off)
//   "index": which match (default 0, negative counts from the end)
//   "in": "navbar" | "toolbar" | "content" | {"row": "title"} narrows where to look
//   "scroll": false stops it scrolling down to look for the element
// tap also takes "dx" / "dy": where on the element to tap (0...1, default 0.5; a switch row needs dx ~0.9)
// Every step may set "optional": true (a miss is logged, not a failure) and "note".
//
// Environment (xcodebuild passes TEST_RUNNER_<NAME> as <NAME>):
//   SCENARIO_DIR  folder with the JSON files (default: the copies bundled in the test)
//   SCENARIOS     comma list of names, or "all" (default)
//   OUT_DIR       where screenshots, steps.jsonl and summary.json go (default: the test's tmp dir)
//   SERVER_BASE   e.g. http://127.0.0.1:8899/planner/testtoken/
//   SEED_PATH     state JSON that reset_server PUTs back
//   CLASSIC_LOOK  1 = run on the classic look (2.4+), anything else = the new look
final class ScenarioRunner: XCTestCase {
    var app: XCUIApplication!
    var outDir: URL!
    var scenarioDir: URL!
    var stepLog: FileHandle?
    var shot = 0
    var current = ""
    var failures: [String] = []
    var screenRect = CGRect.zero     // the app window, looked up once

    let env = ProcessInfo.processInfo.environment
    var serverBase: String { env["SERVER_BASE"] ?? "http://127.0.0.1:8899/planner/testtoken/" }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        let out = env["OUT_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? NSTemporaryDirectory() + "planner-uitest"
        outDir = URL(fileURLWithPath: out)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    }

    func testScenarios() throws {
        let names = try scenarioNames()
        var summary: [[String: Any]] = []
        for name in names {
            let started = Date()
            let ok = run(scenario: name)
            summary.append(["scenario": name, "ok": ok, "seconds": Int(Date().timeIntervalSince(started)),
                            "failures": failures.filter { $0.hasPrefix(name + ":") }])
            // written after every scenario, so a crash later still leaves the earlier results
            let data = try JSONSerialization.data(withJSONObject: ["scenarios": summary, "failures": failures],
                                                  options: [.prettyPrinted, .sortedKeys])
            try data.write(to: outDir.appendingPathComponent("summary.json"))
        }
        if !failures.isEmpty {
            XCTFail("\(failures.count) step(s) failed:\n" + failures.joined(separator: "\n"))
        }
    }

    // MARK: Scenarios

    func scenarioNames() throws -> [String] {
        if let dir = env["SCENARIO_DIR"], !dir.isEmpty {
            scenarioDir = URL(fileURLWithPath: dir)
        } else {
            scenarioDir = Bundle(for: Self.self).resourceURL!
        }
        let all = (try FileManager.default.contentsOfDirectory(atPath: scenarioDir.path))
            .filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(5)) }
            .sorted()
        let want = (env["SCENARIOS"] ?? "all").trimmingCharacters(in: .whitespaces)
        if want.isEmpty || want == "all" { return all }
        return want.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    func run(scenario name: String) -> Bool {
        current = name
        shot = 0
        let dir = outDir.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: dir.appendingPathComponent("steps.jsonl").path, contents: nil)
        stepLog = try? FileHandle(forWritingTo: dir.appendingPathComponent("steps.jsonl"))
        defer { try? stepLog?.close(); stepLog = nil }

        guard let data = try? Data(contentsOf: scenarioDir.appendingPathComponent(name + ".json")),
              let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let steps = doc["steps"] as? [[String: Any]] else {
            fail(0, ["do": "load"], "can't read \(name).json")
            return false
        }
        var ok = true
        _ = resetServer()
        for (n, step) in steps.enumerated() {
            let started = Date()
            var result = "ok"
            var detail = ""
            do {
                detail = try perform(step)
            } catch {
                result = (step["optional"] as? Bool == true) ? "skipped" : "FAILED"
                detail = "\(error)"
            }
            log(["n": n + 1, "do": step["do"] ?? "", "step": step, "result": result, "detail": detail,
                 "ms": Int(Date().timeIntervalSince(started) * 1000)])
            if result == "FAILED" {
                fail(n + 1, step, detail)
                ok = false
                if step["continue"] as? Bool != true { break }
            }
        }
        // one last look at how it ended
        capture("end")
        return ok
    }

    func fail(_ n: Int, _ step: [String: Any], _ why: String) {
        let what = step["do"] as? String ?? "?"
        failures.append("\(current): step \(n) (\(what)) \(why)")
        capture(String(format: "FAIL-step%02d", n))
        // the element tree at the moment it failed, to see what labels were really there
        let tree = app.debugDescription
        try? tree.write(to: outDir.appendingPathComponent(current).appendingPathComponent(String(format: "FAIL-step%02d-tree.txt", n)),
                        atomically: true, encoding: .utf8)
    }

    func log(_ entry: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return }
        stepLog?.write(data)
        stepLog?.write("\n".data(using: .utf8)!)
    }

    // MARK: Steps

    struct StepError: Error, CustomStringConvertible {
        let description: String
        init(_ text: String) { description = text }
    }

    func perform(_ step: [String: Any]) throws -> String {
        let kind = step["do"] as? String ?? ""
        dismissSystemAlerts()
        switch kind {
        case "launch":
            app.terminate()
            app.launchArguments = []
            if step["fresh"] as? Bool == true {
                // An empty value in the argument domain hides the saved server: first launch.
                app.launchArguments = ["-serverURL", ""]
            }
            // 2.4: CLASSIC_LOOK=1 runs the scenario on the classic (2.3) screens, else the new look.
            // "look": "default" skips the argument, so the in-app switch (which writes UserDefaults) can take effect.
            if step["look"] as? String != "default" {
                app.launchArguments += ["-classicLook", env["CLASSIC_LOOK"] == "1" ? "YES" : "NO"]
            }
            app.launch()
            dismissSystemAlerts()
            if step["setup"] as? Bool == true {
                return "launched, " + (try openSetupLink())
            }
            return "launched"
        case "open_setup":
            return try openSetupLink()
        case "open_url":
            guard let url = URL(string: step["url"] as? String ?? "") else { throw StepError("bad url") }
            app.open(url)
            return "opened \(url)"
        case "reset_server":
            return resetServer()
        case "tap":
            let el = try find(step)
            let name = describe(el)
            let count = step["count"] as? Int ?? 1
            let gap = step["interval"] as? Double ?? 0
            let spotX = step["dx"] as? Double ?? 0.5, spotY = step["dy"] as? Double ?? 0.5
            if count == 1 && el.elementType == .switch && step["dx"] == nil {
                // a SwiftUI Toggle row: the real switch is a child of the row's switch element
                let knob = el.switches.firstMatch
                if knob.exists { knob.tap() } else { el.tap() }
            } else if count == 1 {
                // tap where it is drawn (asking XCTest about hittability can fail hard on swipe
                // buttons and toasts, which stops the whole run)
                el.coordinate(withNormalizedOffset: CGVector(dx: spotX, dy: spotY)).tap()
            } else {
                // same spot each time, without looking the element up again (fast like a real thumb)
                let spot = el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                for k in 0..<count {
                    spot.tap()
                    if gap > 0 && k < count - 1 { Thread.sleep(forTimeInterval: gap) }
                }
            }
            return "tapped \(name) x\(count)"
        case "drag":
            let el = try find(step)
            let name = describe(el)
            guard let to = step["to"] as? [String: Any] else { throw StepError("drag needs \"to\"") }
            var toStep = to
            toStep["scroll"] = false
            let target = try find(toStep)
            let from = el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let dest = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: step["to_dy"] as? Double ?? 0.5))
            let speed = step["velocity"] as? Double
            from.press(forDuration: step["hold"] as? Double ?? 1.0, thenDragTo: dest,
                       withVelocity: speed.map { XCUIGestureVelocity(CGFloat($0)) } ?? .default, thenHoldForDuration: 0.6)
            return "dragged \(name) to \(describe(target))"
        case "expect_order":
            return try expectOrder(step)
        case "expect_count":
            return try expectCount(step)
        case "double_tap":
            let el = try find(step)
            let name = describe(el)
            el.doubleTap()
            return "double tapped \(name)"
        case "long_press":
            let el = try find(step)
            let name = describe(el)
            el.press(forDuration: step["seconds"] as? Double ?? 1.2)
            return "long pressed \(name)"
        case "swipe":
            let el = try find(step)
            let name = describe(el)
            switch step["dir"] as? String ?? "left" {
            case "right": el.swipeRight()
            case "up": el.swipeUp()
            case "down": el.swipeDown()
            default: el.swipeLeft()
            }
            return "swiped \(step["dir"] ?? "left") on \(name)"
        case "scroll":
            let times = step["times"] as? Int ?? 1
            for _ in 0..<times {
                if (step["dir"] as? String ?? "down") == "up" { scrollArea().swipeDown() } else { scrollArea().swipeUp() }
            }
            return "scrolled \(step["dir"] ?? "down") x\(times)"
        case "type":
            if step["label"] != nil || step["contains"] != nil || step["id"] != nil || step["placeholder"] != nil {
                let el = try find(step)
                el.tap()
                // wait for the keyboard (typing with no focused field fails the whole run, not just the step)
                if !app.keyboards.firstMatch.waitForExistence(timeout: 3) {
                    el.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
                    if !app.keyboards.firstMatch.waitForExistence(timeout: 3) {
                        throw StepError("no keyboard after tapping " + describe(el))
                    }
                }
            } else if !app.keyboards.firstMatch.exists {
                throw StepError("no field has focus")
            }
            var text = step["text"] as? String ?? ""
            if step["clear"] as? Bool == true {
                let field = app.textFields.element(boundBy: 0)
                if field.exists, let value = field.value as? String, !value.isEmpty {
                    text = String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count) + text
                }
            }
            if step["submit"] as? Bool == true { text += "\n" }
            app.typeText(text)
            return "typed \(text.count) chars"
        case "wait":
            Thread.sleep(forTimeInterval: step["seconds"] as? Double ?? 1)
            return "waited"
        case "wait_for", "expect":
            // "scroll": true looks further down the list too (rows below the fold aren't built until shown)
            if step["scroll"] as? Bool == true && step["gone"] as? Bool != true {
                do {
                    return "found " + describe(try find(step))
                } catch {
                    if kind == "expect" {
                        failures.append("\(current): expect not found: " + selector(step))
                        capture("FAIL-expect")
                        return "EXPECT FAILED not found: " + selector(step)
                    }
                    throw error
                }
            }
            let timeout = step["timeout"] as? Double ?? 10
            let index = step["index"] as? Int ?? 0
            let gone = step["gone"] as? Bool == true
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                let n = try candidates(step).count
                let there = index >= 0 ? n > index : n >= -index
                if there != gone { return gone ? "gone" : "found \(n)" }
                Thread.sleep(forTimeInterval: 0.3)
            }
            let msg = (gone ? "still there: " : "not found: ") + selector(step)
            if kind == "expect" {
                failures.append("\(current): expect \(msg)")
                capture("FAIL-expect")
                return "EXPECT FAILED " + msg
            }
            throw StepError(msg)
        case "screenshot":
            capture(step["name"] as? String ?? "shot")
            return "saved"
        case "server":
            if let path = step["path"] as? String {
                let (code, _) = http("POST", path, step["body"] ?? [String: Any]())
                if code != 200 { throw StepError("server answered \(code) to \(path)") }
                return "server \(path) -> \(code)"
            }
            let op = step["op"] as? String ?? "noop"
            let args = step["args"] as? [String: Any] ?? [:]
            let (code, _) = http("POST", "api/action", ["op": op, "args": args])
            if code != 200 { throw StepError("server answered \(code) to \(op)") }
            return "server \(op) -> \(code)"
        case "expect_item":
            return try expectItem(step)
        default:
            throw StepError("unknown step \(kind)")
        }
    }

    // MARK: Finding elements

    func selector(_ step: [String: Any]) -> String {
        ["label", "contains", "row", "id", "placeholder", "value", "type", "index", "in"].compactMap { k in step[k].map { "\(k)=\($0)" } }
            .joined(separator: " ")
    }

    func matches(_ step: [String: Any]) throws -> XCUIElementQuery {
        let base: XCUIElementQuery
        switch step["type"] as? String ?? "any" {
        case "button": base = app.buttons
        case "text": base = app.staticTexts
        case "cell": base = app.cells
        case "switch": base = app.switches
        case "field": base = app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@", [
            NSNumber(value: XCUIElement.ElementType.textField.rawValue),
            NSNumber(value: XCUIElement.ElementType.textView.rawValue)]))
        default: base = app.descendants(matching: .any)
        }
        if let id = step["id"] as? String {
            return base.matching(identifier: id)
        }
        if let label = step["label"] as? String {
            return base.matching(NSPredicate(format: "label == %@", label))
        }
        if let text = step["contains"] as? String {
            return base.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
        }
        if let text = step["placeholder"] as? String {
            return base.matching(NSPredicate(format: "placeholderValue CONTAINS[c] %@", text))
        }
        if let title = step["row"] as? String {
            // a planner row is one button whose label joins time, title and subtitle
            // (cards that only show the title as text don't count; off-screen rows turn up by scrolling)
            return app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", title))
        }
        throw StepError("no label / contains / row / id in step")
    }

    /// Matches for a step, narrowed by "in" and ordered with on-screen (hittable) ones first.
    func candidates(_ step: [String: Any]) throws -> [XCUIElement] {
        var els = try matches(step).allElementsBoundByIndex.filter { $0.exists }
        if let want = step["value"] {
            els = els.filter { "\($0.value ?? "")" == "\(want)" }
        }
        if let region = step["in"] {
            els = try narrow(els, to: region)
        }
        let shown = els.filter { onScreen($0) }
        return shown.isEmpty ? els : shown
    }

    /// "in": "navbar" (the top bar of the front screen), "toolbar" (bottom bar), "content" (neither bar),
    /// or {"row": "title"} (inside that list row, e.g. its swipe buttons).
    func narrow(_ els: [XCUIElement], to region: Any) throws -> [XCUIElement] {
        let bars = app.navigationBars.allElementsBoundByIndex.filter { $0.exists }.map { $0.frame }
        let tools = app.toolbars.allElementsBoundByIndex.filter { $0.exists }.map { $0.frame }
        func inside(_ f: CGRect, _ boxes: [CGRect]) -> Bool { boxes.contains { $0.contains(CGPoint(x: f.midX, y: f.midY)) } }
        if let name = region as? String {
            switch name {
            case "navbar": return els.filter { inside($0.frame, bars) }
            case "toolbar": return els.filter { inside($0.frame, tools) }
            case "content": return els.filter { !inside($0.frame, bars) && !inside($0.frame, tools) }
            default: throw StepError("unknown region \(name)")
            }
        }
        if let spec = region as? [String: Any], let title = spec["row"] as? String {
            let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", title)).firstMatch
            guard cell.exists else { throw StepError("row not found for in: \(title)") }
            let band = cell.frame
            return els.filter { $0.frame.midY >= band.minY && $0.frame.midY <= band.maxY }
        }
        throw StepError("bad in")
    }

    func find(_ step: [String: Any]) throws -> XCUIElement {
        let timeout = step["timeout"] as? Double ?? 6
        let index = step["index"] as? Int ?? 0
        let mayScroll = step["scroll"] as? Bool ?? true
        var scrolls = 0
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let found = try candidates(step)
            let n = found.count
            if n > 0 && (index >= 0 ? n > index : n >= -index) {
                let el = found[index >= 0 ? index : n + index]
                // list rows must sit clear of the top and bottom bars, or the tap lands on a bar
                if step["row"] != nil && onScreen(el) && mayScroll && scrolls < 8 {
                    let y = el.frame.midY, h = screenRect.height
                    if y > h * 0.82 { scrollArea().swipeUp(velocity: .slow); scrolls += 1; continue }
                    if y < h * 0.16 { scrollArea().swipeDown(velocity: .slow); scrolls += 1; continue }
                }
                if onScreen(el) { return el }
                // found but off screen: scroll toward it
                if mayScroll && scrolls < 8 {
                    scrollArea().swipeUp(velocity: .slow)
                    scrolls += 1
                    continue
                }
                return el
            }
            if Date() > deadline {
                if mayScroll && scrolls < 8 {
                    scrollArea().swipeUp(velocity: .slow)
                    scrolls += 1
                    continue
                }
                throw StepError("not found: " + selector(step))
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    /// The list on top: the sheet's when a sheet is open, else home.
    func scrollArea() -> XCUIElement {
        let lists = app.collectionViews.allElementsBoundByIndex.filter { $0.exists && onScreen($0) }
        return lists.last ?? app.windows.firstMatch
    }

    /// On screen with a usable size. Used instead of isHittable, which can record a hard failure.
    func onScreen(_ el: XCUIElement) -> Bool {
        guard el.exists else { return false }
        let f = el.frame
        guard !f.isEmpty, f.width > 1, f.height > 1 else { return false }
        if screenRect == .zero { screenRect = app.windows.firstMatch.frame }
        return screenRect.contains(CGPoint(x: f.midX, y: f.midY))
    }

    func describe(_ el: XCUIElement) -> String {
        let label = el.label
        return "\(el.elementType.rawValue):\(label.prefix(60))"
    }

    // MARK: Screenshots

    func capture(_ name: String) {
        shot += 1
        let safe = name.replacingOccurrences(of: "[^A-Za-z0-9_-]+", with: "-", options: .regularExpression)
        let file = String(format: "%02d-%@.png", shot, safe)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: outDir.appendingPathComponent(current).appendingPathComponent(file))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "\(current)/\(file)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Taps "Allow" on system permission alerts (notifications, Live Activities).
    func dismissSystemAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.exists else { return }
        for label in ["Allow", "Allow While Using App", "OK", "Open"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            log(["n": 0, "do": "system_alert", "result": "ok", "detail": "tapped \(label)"])
            return
        }
    }

    // MARK: Server

    @discardableResult
    func openSetupLink() throws -> String {
        var parts = URLComponents()
        parts.scheme = "wyattplanner"
        parts.host = "setup"
        parts.queryItems = [URLQueryItem(name: "u", value: serverBase)]
        // keep the inner URL fully percent-encoded, as the real setup links are
        parts.percentEncodedQuery = "u=" + serverBase.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        guard let url = parts.url else { throw StepError("bad setup link") }
        let setup = app.staticTexts["Open your setup link"]
        // 1. hand the link straight to the app
        app.open(url)
        if setup.waitForNonExistence(timeout: 6) { return "setup link (app.open)" }
        // 2. open it through the system, like tapping it in Messages ("Open in Planner?" asks first)
        XCUIDevice.shared.system.open(url)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Open"].waitForExistence(timeout: 4) {
            springboard.buttons["Open"].tap()
        }
        _ = app.wait(for: .runningForeground, timeout: 10)
        if setup.waitForNonExistence(timeout: 6) { return "setup link (system open)" }
        throw StepError("setup link did not get past the setup screen: \(url.absoluteString)")
    }

    @discardableResult
    func resetServer() -> String {
        guard let path = env["SEED_PATH"], let data = FileManager.default.contents(atPath: path),
              let state = try? JSONSerialization.jsonObject(with: data) else { return "no SEED_PATH" }
        let (code, _) = http("PUT", "api/state", ["state": state, "by": "uitest"])
        return "server reset -> \(code)"
    }

    func http(_ method: String, _ path: String, _ body: Any?) -> (Int, Any?) {
        guard let url = URL(string: serverBase + path) else { return (0, nil) }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = method
        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        var result: (Int, Any?) = (0, nil)
        let done = expectation(description: "http")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            result = (code, data.flatMap { try? JSONSerialization.jsonObject(with: $0) })
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 15)
        return result
    }

    func serverState() throws -> [String: Any] {
        let (code, body) = http("GET", "api/state", nil)
        guard code == 200, let doc = body as? [String: Any], let state = doc["state"] as? [String: Any] else {
            throw StepError("can't read server state (\(code))")
        }
        return state
    }

    /// Records a soft miss, or throws.
    func miss(_ step: [String: Any], _ kind: String, _ msg: String) throws -> String {
        if step["soft"] as? Bool == true {
            failures.append("\(current): \(kind) \(msg)")
            return "EXPECT FAILED " + msg
        }
        throw StepError(msg)
    }

    func expectOrder(_ step: [String: Any]) throws -> String {
        guard let first = step["first"] as? String, let then = step["then"] as? String else {
            throw StepError("expect_order needs first and then")
        }
        let state = try serverState()
        for g in state["groups"] as? [[String: Any]] ?? [] {
            let ids = (g["items"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            if let a = ids.firstIndex(of: first), let b = ids.firstIndex(of: then) {
                if a < b { return "\(first) above \(then) (\(ids.joined(separator: ",")))" }
                return try miss(step, "expect_order", "\(first) is below \(then): \(ids.joined(separator: ","))")
            }
        }
        return try miss(step, "expect_order", "\(first) and \(then) are not in the same day")
    }

    func expectCount(_ step: [String: Any]) throws -> String {
        guard let key = step["key"] as? String else { throw StepError("expect_count needs key") }
        let want = step["equals"] as? Int ?? 0
        let have = (try serverState()[key] as? [Any])?.count ?? 0
        if have == want { return "\(key): \(have)" }
        return try miss(step, "expect_count", "\(key) has \(have), wanted \(want)")
    }

    func expectItem(_ step: [String: Any]) throws -> String {
        guard let id = step["id"] as? String else { throw StepError("expect_item needs id") }
        let (code, body) = http("GET", "api/state", nil)
        guard code == 200, let doc = body as? [String: Any], let state = doc["state"] as? [String: Any] else {
            throw StepError("can't read server state (\(code))")
        }
        let groups = state["groups"] as? [[String: Any]] ?? []
        var where_ = "missing"
        var item: [String: Any]?
        for g in groups {
            for it in g["items"] as? [[String: Any]] ?? [] where it["id"] as? String == id {
                item = it
                where_ = g["day"] as? String ?? (g["g"] as? String ?? "?")
            }
        }
        for t in state["trash"] as? [[String: Any]] ?? [] where (t["it"] as? [String: Any])?["id"] as? String == id {
            item = t["it"] as? [String: Any]
            where_ = "trash"
        }
        var problems: [String] = []
        if let want = step["in_day"] as? String {
            let days = groups.compactMap { $0["day"] as? String }.sorted()
            let key: String
            switch want {
            case "today": key = days.first ?? "?"
            case "tomorrow": key = days.count > 1 ? days[1] : "?"
            default: key = want
            }
            if where_ != key { problems.append("\(id) is in \(where_), wanted \(want) (\(key))") }
        }
        if let field = step["field"] as? String, let wantSet = step["set"] as? Bool {
            let isSet = item?[field] != nil && !(item?[field] is NSNull)
            if isSet != wantSet { problems.append("\(id).\(field) is \(isSet ? "set" : "not set"), wanted \(wantSet ? "set" : "not set")") }
        } else if let field = step["field"] as? String {
            let have = item?[field].map { "\($0)" } ?? "nil"
            let want = step["equals"].map { "\($0)" } ?? "nil"
            if have != want { problems.append("\(id).\(field) = \(have), wanted \(want)") }
        }
        if problems.isEmpty { return "\(id) ok (in \(where_))" }
        let msg = problems.joined(separator: "; ")
        if step["soft"] as? Bool == true {
            failures.append("\(current): expect_item \(msg)")
            return "EXPECT FAILED " + msg
        }
        throw StepError(msg)
    }
}

extension XCUIElement {
    /// True once the element is gone (or was never there) within the timeout.
    func waitForNonExistence(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while exists {
            if Date() > deadline { return false }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return true
    }
}
