import AppIntents
import Foundation

// Siri and Shortcuts. These run inside the app's process and talk to the
// same server the app uses.

/// Where the app saved the server (see AppSettings).
private func serverBase() throws -> URL {
    guard let text = UserDefaults.standard.string(forKey: "serverURL"),
          let url = URL(string: text)
    else { throw IntentProblem.notSetUp }
    return url
}

/// POST api/action {"op","args"}.
private func sendAction(_ op: String, _ args: [String: Any]) async throws {
    var request = URLRequest(url: try serverBase().appendingPathComponent("api/action"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: ["op": op, "args": args])
    request.timeoutInterval = 12
    let (_, response) = try await URLSession.shared.data(for: request)
    guard let code = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(code) else {
        throw IntentProblem.offline
    }
}

enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case notSetUp
    case offline

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSetUp: return "Planner isn't set up yet. Open your setup link first."
        case .offline: return "The planner server didn't answer."
        }
    }
}

struct MarkDoneIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark current task done"
    static var description = IntentDescription("Ticks off whatever you're on right now.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await sendAction("tick_now", [:])
        return .result(dialog: "Done.")
    }
}

struct WhatsNextIntent: AppIntent {
    static var title: LocalizedStringResource = "What's next in Planner"
    static var description = IntentDescription("Says what you're on now and what's next.")

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let data: WidgetData
        do {
            data = try await SharedStore.fetchWidget(base: try serverBase())
        } catch IntentProblem.notSetUp {
            throw IntentProblem.notSetUp
        } catch {
            throw IntentProblem.offline
        }
        var parts: [String] = []
        if let now = data.nowTitle {
            parts.append("Now: \(now)" + (data.nowMeta.map { ", \($0)" } ?? "") + ".")
        }
        if let next = data.next { parts.append(next + ".") }
        if parts.isEmpty { parts.append(data.banner ?? "Nothing planned right now.") }
        let summary = parts.joined(separator: " ")
        return .result(value: summary, dialog: "\(summary)")
    }
}

struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a Planner task"
    static var description = IntentDescription("Adds a task to the plan.")

    @Parameter(title: "Task")
    var taskTitle: String

    @Parameter(title: "Minutes", default: 30)
    var minutes: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$taskTitle) for \(\.$minutes) minutes")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await sendAction("add", ["title": taskTitle, "m": minutes])
        return .result(dialog: "Added \(taskTitle).")
    }
}

struct OpenPlannerIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Planner"
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct PlannerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MarkDoneIntent(), phrases: [
            "Mark current task done in \(.applicationName)",
            "I'm done in \(.applicationName)",
        ], shortTitle: "Mark done", systemImageName: "checkmark.circle")
        AppShortcut(intent: WhatsNextIntent(), phrases: [
            "What's next in \(.applicationName)",
            "What's next on my \(.applicationName)",
        ], shortTitle: "What's next", systemImageName: "list.bullet")
        AppShortcut(intent: AddTaskIntent(), phrases: [
            "Add a task in \(.applicationName)",
            "Add a \(.applicationName) task",
        ], shortTitle: "Add task", systemImageName: "plus.circle")
        AppShortcut(intent: OpenPlannerIntent(), phrases: [
            "Open \(.applicationName)",
        ], shortTitle: "Open", systemImageName: "calendar")
    }
}
