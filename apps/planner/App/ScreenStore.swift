import SwiftUI
import UIKit
import UserNotifications

// The one store behind the app. The server sends whole screens as JSON
// (see README for the contract); this fetches them, sends actions, runs
// hooks and keeps the last good screen on disk for offline starts.
@MainActor
final class ScreenStore: ObservableObject {
    let base: URL

    /// Last home Screen envelope: {"config", "screen", "hooks", "scripts"}.
    @Published private(set) var home: JSON?
    /// Last config seen (also cached, so colors survive a cold offline start).
    @Published private(set) var config: JSON?

    /// The server's "today" as a day key, read from home: when the day switcher's "Today"
    /// button is the selected (primary) one, the day shown is today, and its plan section is
    /// "day-<key>". Nil when another day is shown or the server doesn't say.
    var serverToday: String? {
        guard let blocks = home?["screen"]["blocks"].array else { return nil }
        let showingToday = blocks.contains { block in
            (block["children"].array ?? []).contains {
                $0["label"].string == "Today" && ["primary", "green"].contains($0["style"].string ?? "")
            }
        }
        guard showingToday else { return nil }
        for block in blocks {
            if let id = block["id"].string, id.hasPrefix("day-") { return String(id.dropFirst(4)) }
        }
        return nil
    }
    @Published var sheet: SheetState?
    @Published private(set) var online = true
    @Published var toast: ToastState?
    @Published var scrollTarget: String?
    @Published var showDebug = false
    /// An action waiting for the user to confirm (action.confirm).
    @Published var pendingConfirm: ConfirmState?

    // Tap guards against mashing: the same action twice within
    // config.tap_debounce_ms (600) is dropped, and every tap is dropped for
    // config.tap_lockout_ms (400) after the home or sheet content changes and
    // while an action is on its way (config.lock_while_sending, default true).
    private var lastTapKey: String?
    private var lastTapAt = Date.distantPast
    private var lockedUntil = Date.distantPast
    private var inFlight = 0

    // Shown in the debug panel.
    @Published private(set) var lastError: String?
    @Published private(set) var lastAction: String?
    @Published private(set) var debugLog: [String] = []

    var theme: Theme { Theme(config: config) }
    var killed: Bool { config["kill"].bool ?? false }

    /// config.flags.<name>, true unless the server says otherwise.
    func flag(_ name: String, _ fallback: Bool = true) -> Bool {
        config["flags"][name].bool ?? fallback
    }

    /// Called after every successful home refresh (widgets etc. hang off this).
    var afterRefresh: (@MainActor (ScreenStore) -> Void)?

    private(set) lazy var scripts = ScriptEngine(store: self)
    private var poller: Task<Void, Never>?
    private var lastPolledHooks: JSON?

    // Every request gets a ticket. A response older than what's already on
    // screen is dropped, so a slow poll can't undo a fresh action.
    private var nextTicket = 0
    private var shownTicket = -1

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["X-App-Version": AppInfo.header]
        return URLSession(configuration: config)
    }()

    init(base: URL) {
        self.base = base
        // Show the last good screen right away, even before the first fetch.
        if let data = try? Data(contentsOf: Self.cacheFile), let cached = JSON.parse(data) {
            home = cached
            config = cached["config"]
        }
    }

    // MARK: Polling

    /// Refreshes now, then every config.refresh_s seconds (15 by default).
    func startPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshHome(polled: true)
                let seconds = max(5, self.config["refresh_s"].double ?? 15)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
        }
    }

    func stopPolling() {
        poller?.cancel()
        poller = nil
    }

    // MARK: Fetching

    func refreshHome(polled: Bool = false) async {
        let ticket = takeTicket()
        do {
            let screen = try await fetchScreen(name: "home", args: nil)
            setHome(screen, ticket: ticket, polled: polled)
            afterRefresh?(self)
        } catch {
            if isCancellation(error) { return }
            online = false
            note(error: "home: \(error.localizedDescription)")
        }
    }

    /// Refetches the open sheet (pull to refresh inside a sheet).
    func refreshSheet() async {
        guard let current = sheet else { return }
        do {
            let screen = try await fetchScreen(name: current.name, args: current.args)
            if sheet?.id == current.id {
                if current.screen != nil && Self.isGone(screen) {
                    // Deleted somewhere else (another device) while this sheet was open.
                    sheet = nil
                    showToast(screen["screen"]["gone_message"].string ?? "That task was deleted on another device",
                              icon: "trash")
                    return
                }
                if current.screen?["screen"] != screen["screen"] { lockTaps() }
                sheet?.screen = screen
                absorb(screen)
                runHooks(screen["hooks"].array ?? [])
            }
        } catch {
            if isCancellation(error) { return }
            note(error: "sheet: \(error.localizedDescription)")
        }
    }

    func fetchScreen(name: String, args: JSON?) async throws -> JSON {
        var parts = URLComponents(url: endpoint("api/screen"), resolvingAgainstBaseURL: false)!
        var query = "name=" + Self.encode(name)
        if let args, !(args.object?.isEmpty ?? true) {
            query += "&args=" + Self.encode(args.text)
        }
        parts.percentEncodedQuery = query
        let (data, response) = try await session.data(from: parts.url!)
        guard status(response) == 200 else { throw PlannerError.http(status(response)) }
        guard let json = JSON.parse(data), json["screen"] != nil || json["config"] != nil else {
            throw PlannerError.badJSON
        }
        online = true
        return json
    }

    // MARK: Actions

    /// Runs a server Action: {"op","args"}, {"sheet","args"} or {"hook"}.
    /// Controls pass their new value, which is added to args as "value".
    func perform(_ action: JSON?, value: JSON? = nil) {
        guard let action, action.object != nil else { return }
        // {"confirm": {...}} asks first with a native dialog; the dialog calls back with confirmed: true.
        if let confirm = action["confirm"], confirm.object != nil {
            pendingConfirm = ConfirmState(action: action, value: value, confirm: confirm)
            return
        }
        run(action: action, value: value)
    }

    /// Runs an action without asking (after a confirm dialog said yes).
    func confirmed(_ state: ConfirmState) {
        pendingConfirm = nil
        run(action: state.action, value: state.value)
    }

    /// A user tap on something with an action: drops mashed or stale taps,
    /// plays the haptic, then performs it. Returns false when the tap was dropped.
    @discardableResult
    func tap(_ action: JSON?, fallback: String? = "light") -> Bool {
        guard let action, action.object != nil else { return false }
        guard acceptsTap(key: action.text) else {
            log("tap dropped (debounce or lockout)")
            return false
        }
        tapHaptic(action, fallback: fallback)
        perform(action)
        return true
    }

    /// True when content just changed or an action is still on its way.
    /// Steppers, toggles and pickers ignore changes while this is true.
    var tapsLocked: Bool {
        Date() < lockedUntil || (inFlight > 0 && (config["lock_while_sending"].bool ?? true))
    }

    private func acceptsTap(key: String) -> Bool {
        if tapsLocked { return false }
        let now = Date()
        let debounce = (config["tap_debounce_ms"].double ?? 600) / 1000
        if key == lastTapKey && now.timeIntervalSince(lastTapAt) < debounce { return false }
        lastTapKey = key
        lastTapAt = now
        return true
    }

    /// Starts the short lockout after the content on screen changed.
    func lockTaps() {
        let lockout = (config["tap_lockout_ms"].double ?? 400) / 1000
        lockedUntil = max(lockedUntil, Date().addingTimeInterval(lockout))
    }

    /// For text fields: runs an op action and says whether the server took it.
    func submit(_ action: JSON?, value: JSON) async -> Bool {
        guard let action, let op = action["op"].string else {
            perform(action, value: value)
            return false
        }
        var args = action["args"] ?? .object([:])
        args = args.merging(["value": value])
        return await send(op: op, args: args)
    }

    /// The sheet's item is gone: screen.gone = true, or (2.1 servers) the
    /// item sheet came back titled "Gone".
    static func isGone(_ envelope: JSON) -> Bool {
        let screen = envelope["screen"]
        if let gone = screen["gone"].bool { return gone }
        return envelope["name"].string == "item" && screen["title"].string == "Gone"
    }

    /// Plays action.haptic if the server set one, otherwise `fallback`.
    /// Pass nil as fallback to stay quiet when the server didn't ask.
    func tapHaptic(_ action: JSON?, fallback: String? = "light") {
        if let style = action["haptic"].string {
            if style != "none" { Haptics.play(style) }
        } else if let fallback, action != nil {
            Haptics.play(fallback)
        }
    }

    private func run(action: JSON, value: JSON?) {
        var args = action["args"] ?? .object([:])
        if let value { args = args.merging(["value": value]) }

        if let op = action["op"].string {
            Task { await send(op: op, args: args) }
        } else if let name = action["sheet"].string {
            openSheet(name: name, args: args)
        } else if let hook = action["hook"] {
            run(hook)
        }
    }

    /// Told about every op just before it is sent (the new look switches to Today on show_day).
    var willSend: (@MainActor (String) -> Void)?

    /// POST api/action {"op","args"} and applies whatever comes back.
    @discardableResult
    func send(op: String, args: JSON) async -> Bool {
        lastAction = "\(op) \(args.text)"
        willSend?(op)
        let ticket = takeTicket()
        inFlight += 1
        defer {
            inFlight -= 1
            if inFlight == 0 { lockTaps() }   // the answer just changed the screen
        }
        do {
            var request = URLRequest(url: endpoint("api/action"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = JSON.object(["op": .string(op), "args": args]).data
            let (data, response) = try await session.data(for: request)
            let code = status(response)
            if code == 409 {
                // The plan changed under us: just load the fresh one.
                await refreshHome()
                return false
            }
            guard (200..<300).contains(code) else { throw PlannerError.http(code) }
            online = true
            applyActionResponse(JSON.parse(data) ?? .object([:]), ticket: ticket)
            return true
        } catch {
            if isCancellation(error) { return false }
            note(error: "\(op): \(error.localizedDescription)")
            showToast("Couldn't do that. The planner didn't answer.", icon: "exclamationmark.triangle")
            Haptics.play("error")
            return false
        }
    }

    /// {"screen"?, "sheet"?, "close_sheet"?, "hooks"?}
    private func applyActionResponse(_ response: JSON, ticket: Int) {
        if let screen = response["screen"], !screen.isNull {
            setHome(screen, ticket: ticket, polled: false)
        }
        if let next = response["sheet"], !next.isNull, let current = sheet {
            // Only refresh the sheet that is open, and only with the same screen
            // and item. A different item never replaces it (the user didn't open
            // that one), and an answer never opens a sheet by itself (use the
            // open_sheet hook for that).
            let sameName = (next["name"].string ?? current.name) == current.name
            let sameItem = next["args"]["id"] == nil || next["args"]["id"] == current.args["id"]
            if sameName && sameItem {
                absorb(next)
                if Self.isGone(next) {
                    sheet = nil
                } else {
                    if current.screen?["screen"] != next["screen"] { lockTaps() }
                    sheet?.screen = next
                }
                runHooks(next["hooks"].array ?? [])
            } else {
                log("kept the open sheet (answer was for \(next["name"].string ?? "?") \(next["args"]["id"].string ?? ""))")
                Task { await refreshSheet() }
            }
        }
        if response["close_sheet"].bool == true {
            sheet = nil
        }
        runHooks(response["hooks"].array ?? [])
    }

    func openSheet(name: String, args: JSON?) {
        let args = args ?? .object([:])
        if sheet == nil {
            sheet = SheetState(name: name, args: args, screen: nil)
        } else {
            // Replace what the open sheet shows instead of stacking another.
            sheet?.name = name
            sheet?.args = args
            sheet?.screen = nil
        }
        Task { await refreshSheet() }
    }

    /// Drag to reorder: the full new id order of one drag group.
    func reorder(group: String, ids: [String]) {
        Haptics.play("light")
        Task { await send(op: "reorder", args: .object(["group": .string(group), "ids": .array(ids.map { .string($0) })])) }
    }

    // MARK: Hooks

    func runHooks(_ hooks: [JSON]) {
        for hook in hooks { run(hook) }
    }

    /// One hook from the server (or a script / action). Unknown types are logged and skipped.
    func run(_ hook: JSON) {
        let type = hook["type"].string ?? ""
        switch type {
        case "haptic":
            Haptics.play(hook["style"].string)
        case "toast":
            showToast(hook["text"].string ?? "", actionLabel: hook["action_label"].string, action: hook["action"],
                      icon: hook["icon"].string, seconds: hook["seconds"].double)
        case "open_url":
            if let text = hook["url"].string, let url = URL(string: text) {
                UIApplication.shared.open(url)
            }
        case "clipboard":
            UIPasteboard.general.string = hook["text"].string ?? ""
        case "badge":
            setBadge(Int(hook["count"].double ?? 0))
        case "open_sheet":
            openSheet(name: hook["name"].string ?? "sheet", args: hook["args"])
        case "close_sheet":
            sheet = nil
        case "scroll_to":
            scrollTarget = hook["id"].string
        case "reload":
            Task {
                await refreshHome()
                await refreshSheet()
            }
        case "script":
            guard config["flags"]["scripts"].bool ?? true else {
                log("scripts are switched off")
                return
            }
            scripts.run(name: hook["name"].string ?? "", args: hook["args"])
        default:
            if let extra = extraHook, extra(hook) { return }
            log("skipped hook \(type.isEmpty ? "(no type)" : type)")
        }
    }

    /// Lets later features handle more hook types. Returns true when handled.
    var extraHook: (@MainActor (JSON) -> Bool)?

    /// Sets the icon badge, but only if badges are already allowed. Never prompts here.
    func setBadge(_ count: Int) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.badgeSetting == .enabled else { return }
            center.setBadgeCount(max(0, count)) { _ in }
        }
    }

    // MARK: Toasts and debug

    func showToast(_ text: String, actionLabel: String? = nil, action: JSON? = nil,
                   icon: String? = nil, seconds: Double? = nil) {
        guard !text.isEmpty else { return }
        let new = ToastState(text: text, actionLabel: actionLabel, action: action, icon: icon)
        // toasts with Undo stay long enough to actually reach the button
        let wait = max(1.5, seconds ?? (actionLabel == nil ? 3 : 10))
        withAnimation { toast = new }
        UIAccessibility.post(notification: .announcement, argument: text)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard let self, self.toast?.id == new.id else { return }
            withAnimation { self.toast = nil }
        }
    }

    func log(_ line: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        debugLog.insert("\(stamp) \(line)", at: 0)
        if debugLog.count > 60 { debugLog.removeLast(debugLog.count - 60) }
    }

    func note(error: String) {
        lastError = error
        log("error: \(error)")
    }

    func clearCache() {
        Self.clearCache()
        log("cache cleared")
    }

    // MARK: Internals

    private func setHome(_ screen: JSON, ticket: Int, polled: Bool) {
        guard ticket > shownTicket else { return }
        shownTicket = ticket
        let changed = home?["screen"] != screen["screen"]
        if changed && home != nil { lockTaps() }
        // Changed by someone else (another device, the server): bring the open sheet up to date too.
        if changed && polled && sheet?.screen != nil {
            Task { await refreshSheet() }
        }
        withAnimation {
            home = screen
            if let newConfig = screen["config"], !newConfig.isNull { config = newConfig }
        }
        absorb(screen)
        try? screen.data.write(to: Self.cacheFile, options: .atomic)

        // A poll that returns the same hooks again doesn't replay them
        // (otherwise a toast would pop every 15 s). Action responses always run.
        let hooks = screen["hooks"] ?? .array([])
        if polled && hooks == lastPolledHooks { return }
        lastPolledHooks = hooks
        runHooks(hooks.array ?? [])
    }

    /// Picks up scripts a screen brings and refreshes native.screen for scripts.
    private func absorb(_ screen: JSON) {
        if let more = screen["scripts"].object { scripts.add(more) }
        if let home { scripts.setScreen(home) }
    }

    private func endpoint(_ path: String) -> URL {
        base.appendingPathComponent(path)
    }

    private func takeTicket() -> Int {
        nextTicket += 1
        return nextTicket
    }

    private func status(_ response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    private func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    /// Strict query encoding: everything but letters, digits and -._~ is escaped.
    private static func encode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    nonisolated private static var cacheFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("planner-screen.json")
    }

    nonisolated static func clearCache() {
        try? FileManager.default.removeItem(at: cacheFile)
    }
}

enum PlannerError: LocalizedError {
    case http(Int)
    case badJSON

    var errorDescription: String? {
        switch self {
        case .http(let code): return "server answered \(code)"
        case .badJSON: return "server sent something that isn't a screen"
        }
    }
}

struct SheetState: Identifiable {
    let id = UUID()
    var name: String
    var args: JSON
    var screen: JSON?
}

/// An action held back until the user answers its confirm dialog.
struct ConfirmState: Identifiable {
    let id = UUID()
    let action: JSON
    let value: JSON?
    let confirm: JSON

    var title: String { confirm["title"].string ?? "Are you sure?" }
    var message: String? { confirm["message"].string }
    var button: String { confirm["button"].string ?? "OK" }
    var destructive: Bool { confirm["destructive"].bool ?? false }
}

struct ToastState: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let actionLabel: String?
    let action: JSON?
    var icon: String? = nil
}
