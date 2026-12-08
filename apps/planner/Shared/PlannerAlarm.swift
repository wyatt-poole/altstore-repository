import AppIntents
import Foundation
#if canImport(AlarmKit)
import AlarmKit
#endif

// Real alarms (iOS 26 AlarmKit). Compiled into the app and the widget: the
// app schedules them, the widget draws their snooze countdown, and the Stop
// intent runs in the app's process when he taps Stop.

#if canImport(AlarmKit)
/// Extra data carried by each alarm (shown in the countdown Live Activity).
@available(iOS 26.0, *)
struct PlannerAlarmMetadata: AlarmMetadata {
    var kind: String
    var title: String
}
#endif

enum PlannerAlarmIDs {
    /// The same server id always gives the same UUID, so a changed time
    /// updates the alarm instead of adding a second one.
    static func uuid(for serverID: String) -> UUID {
        // FNV-1a, twice with different seeds, folded into 16 bytes.
        func fnv(_ seed: UInt64) -> UInt64 {
            var hash: UInt64 = seed
            for byte in serverID.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100000001b3
            }
            return hash
        }
        let a = fnv(0xcbf29ce484222325), b = fnv(0x84222325cbf29ce4)
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            bytes[i] = UInt8((a >> (UInt64(i) * 8)) & 0xff)
            bytes[8 + i] = UInt8((b >> (UInt64(i) * 8)) & 0xff)
        }
        bytes[6] = (bytes[6] & 0x0f) | 0x50   // version 5 style
        bytes[8] = (bytes[8] & 0x3f) | 0x80   // RFC 4122 variant
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// Tells the server he turned an alarm off: POST api/action {"op":"alarm_dismiss","args":{"id"}}.
/// If the server can't be reached the id waits in UserDefaults and the next sync sends it.
enum AlarmDismissReporter {
    private static let pendingKey = "pendingAlarmDismissals"

    /// Set by the app at launch: re-syncs the alarm list after a Stop (the
    /// server may add a re-ring alarm or drop the rest). Nil in the widget.
    static var afterStop: (() async -> Void)?

    /// "Still up?" answered from the push's I'm up button (wyattplanner://checkin).
    static func checkin() async {
        _ = try? await post(op: "alarm_checkin", args: [:])
    }

    static var base: URL? {
        if let text = UserDefaults.standard.string(forKey: "serverURL"), let url = URL(string: text) { return url }
        return SharedStore.baseURL
    }

    static func report(_ serverID: String) async {
        if await (try? send(serverID)) != true {
            var pending = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
            if !pending.contains(serverID) { pending.append(serverID) }
            UserDefaults.standard.set(Array(pending.suffix(20)), forKey: pendingKey)
        }
    }

    /// Sends any dismissals that couldn't be sent before.
    static func flush() async {
        let pending = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
        guard !pending.isEmpty else { return }
        var left: [String] = []
        for id in pending where await (try? send(id)) != true {
            left.append(id)
        }
        UserDefaults.standard.set(left, forKey: pendingKey)
    }

    private static func send(_ serverID: String) async throws -> Bool {
        try await post(op: "alarm_dismiss", args: ["id": serverID])
    }

    private static func post(op: String, args: [String: String]) async throws -> Bool {
        guard let base else { return false }
        var request = URLRequest(url: base.appendingPathComponent("api/action"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["op": op, "args": args])
        request.timeoutInterval = 12
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let code = (response as? HTTPURLResponse)?.statusCode else { return false }
        return (200..<300).contains(code)
    }
}

#if canImport(AlarmKit)
/// The alarm's Stop button: stops it and tells the server.
@available(iOS 26.0, *)
struct StopPlannerAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop alarm"
    static let isDiscoverable = false

    @Parameter(title: "Alarm")
    var alarmID: String

    @Parameter(title: "Planner id")
    var serverID: String

    init() {}

    init(alarmID: UUID, serverID: String) {
        self.alarmID = alarmID.uuidString
        self.serverID = serverID
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try? AlarmManager.shared.stop(id: id)
        }
        await AlarmDismissReporter.report(serverID)
        await AlarmDismissReporter.afterStop?()
        return .result()
    }
}
#endif
