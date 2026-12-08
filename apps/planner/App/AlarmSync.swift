import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

// Keeps the phone's real alarms (AlarmKit, iOS 26) exactly in step with the
// server's list, GET api/alarms -> [{"id","at" (epoch ms),"title","kind","snooze_min"}].
// Runs on launch, on foreground and after every refresh. Each server id maps
// to a fixed UUID: new ids are scheduled, changed ones are moved, missing ones
// are cancelled. An alarm that is ringing or snoozing is never touched.
// After each sync it reports back (POST api/alarms/status) when anything
// changed, or once an hour. On iOS 17 to 25 it only reports "unsupported".
@MainActor
final class AlarmSync {
    static let shared = AlarmSync()

    private var running = false
    private var lastReport = ""
    private var lastReportAt = Date.distantPast
    private static let askedKey = "askedForAlarms"
    private static let fingerprintsKey = "alarmFingerprints"

    struct Item {
        let id: String
        let at: Date
        let title: String
        let kind: String
        let snoozeMin: Int
    }

    /// For the Stop intent: syncs against the saved server, if there is one.
    func syncSaved() async {
        guard let text = UserDefaults.standard.string(forKey: "serverURL"), let base = URL(string: text) else { return }
        await sync(base: base) { _ in }
    }

    func sync(base: URL, log: @escaping (String) -> Void) async {
        guard !running else { return }
        running = true
        defer { running = false }

        await AlarmDismissReporter.flush()

        let items: [Item]
        do {
            items = try await fetch(base: base)
        } catch {
            // Never cancel anything just because the server didn't answer.
            log("alarms: \(error.localizedDescription)")
            return
        }

        var authorized = "unsupported"
        var count = 0
        var problem: String?
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            (authorized, count, problem) = await apply(items, log: log)
        }
        #endif
        await report(base: base, authorized: authorized, count: count, error: problem, log: log)
    }

    // MARK: Server

    private func fetch(base: URL) async throws -> [Item] {
        var request = URLRequest(url: base.appendingPathComponent("api/alarms"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        guard let list = JSON.parse(data)?.array else { throw URLError(.cannotParseResponse) }
        return list.compactMap { entry in
            guard let id = entry["id"].string, let ms = entry["at"].double else { return nil }
            return Item(id: id, at: Date(timeIntervalSince1970: ms / 1000),
                        title: entry["title"].string ?? "Alarm",
                        kind: entry["kind"].string ?? "wake",
                        snoozeMin: Int(entry["snooze_min"].double ?? 9))
        }
    }

    private func report(base: URL, authorized: String, count: Int, error: String?, log: (String) -> Void) async {
        let key = "\(authorized)|\(count)|\(error ?? "")"
        guard key != lastReport || Date().timeIntervalSince(lastReportAt) > 3600 else { return }
        var body: [String: Any] = ["authorized": authorized, "scheduled_count": count]
        body["error"] = error ?? NSNull()
        var request = URLRequest(url: base.appendingPathComponent("api/alarms/status"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 12
        if let (_, response) = try? await URLSession.shared.data(for: request),
           (response as? HTTPURLResponse)?.statusCode == 200 {
            lastReport = key
            lastReportAt = Date()
        } else {
            log("alarms: status report failed")
        }
    }

    // MARK: AlarmKit

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private func apply(_ items: [Item], log: (String) -> Void) async -> (String, Int, String?) {
        let manager = AlarmManager.shared

        // Ask once, and only when there is something to schedule. The system
        // prompt shows NSAlarmKitUsageDescription from Info.plist.
        if manager.authorizationState == .notDetermined {
            if items.isEmpty || UserDefaults.standard.bool(forKey: Self.askedKey) {
                return ("not_determined", 0, nil)
            }
            UserDefaults.standard.set(true, forKey: Self.askedKey)
            _ = try? await manager.requestAuthorization()
        }
        switch manager.authorizationState {
        case .authorized: break
        case .denied: return ("denied", 0, nil)
        default: return ("not_determined", 0, nil)
        }

        var problem: String?
        let existing = (try? manager.alarms) ?? []
        var fingerprints = UserDefaults.standard.dictionary(forKey: Self.fingerprintsKey) as? [String: String] ?? [:]
        let now = Date()
        let wanted = Dictionary(items.filter { $0.at > now.addingTimeInterval(5) }.map { (PlannerAlarmIDs.uuid(for: $0.id), $0) },
                                uniquingKeysWith: { first, _ in first })

        // Cancel what the server no longer lists (only alarms still waiting).
        for alarm in existing where wanted[alarm.id] == nil && alarm.state == .scheduled {
            do {
                try manager.cancel(id: alarm.id)
                fingerprints[alarm.id.uuidString] = nil
                log("alarm cancelled \(alarm.id.uuidString.prefix(8))")
            } catch {
                problem = "cancel: \(error.localizedDescription)"
            }
        }

        // Schedule new ones; move changed ones (cancel, then schedule again).
        let byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (uuid, item) in wanted {
            let fingerprint = "\(Int(item.at.timeIntervalSince1970))|\(item.title)|\(item.snoozeMin)|\(item.kind)"
            if let current = byID[uuid] {
                if current.state != .scheduled { continue }          // ringing or snoozed: leave it
                if fingerprints[uuid.uuidString] == fingerprint { continue }
                try? manager.cancel(id: uuid)
            }
            do {
                _ = try await manager.schedule(id: uuid, configuration: configuration(for: item, uuid: uuid))
                fingerprints[uuid.uuidString] = fingerprint
                log("alarm set \(item.id) \(item.at.formatted(date: .abbreviated, time: .shortened))")
            } catch {
                problem = "schedule: \(error.localizedDescription)"
                log("alarm \(item.id) failed: \(error.localizedDescription)")
            }
        }

        let live = (try? manager.alarms) ?? []
        let ours = Set(live.map { $0.id.uuidString })
        fingerprints = fingerprints.filter { ours.contains($0.key) }
        UserDefaults.standard.set(fingerprints, forKey: Self.fingerprintsKey)
        let scheduled = live.filter { $0.state == .scheduled }.count
        return ("authorized", scheduled, problem)
    }

    @available(iOS 26.0, *)
    private func configuration(for item: Item, uuid: UUID) -> AlarmManager.AlarmConfiguration<PlannerAlarmMetadata> {
        let title = LocalizedStringResource(stringLiteral: item.title)
        let snooze = AlarmButton(text: "Snooze", textColor: .white, systemImageName: "zzz")
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title, secondaryButton: snooze, secondaryButtonBehavior: .countdown)
        } else {
            let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
            alert = AlarmPresentation.Alert(title: title, stopButton: stop, secondaryButton: snooze,
                                            secondaryButtonBehavior: .countdown)
        }
        let countdown = AlarmPresentation.Countdown(title: "Snoozing", pauseButton: nil)
        let presentation = AlarmPresentation(alert: alert, countdown: countdown, paused: nil)
        let attributes = AlarmAttributes<PlannerAlarmMetadata>(
            presentation: presentation,
            metadata: PlannerAlarmMetadata(kind: item.kind, title: item.title),
            tintColor: Color(red: 0.78, green: 0.22, blue: 0.12))
        return AlarmManager.AlarmConfiguration(
            countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: TimeInterval(max(1, item.snoozeMin) * 60)),
            schedule: .fixed(item.at),
            attributes: attributes,
            stopIntent: StopPlannerAlarmIntent(alarmID: uuid, serverID: item.id),
            secondaryIntent: nil,
            sound: .default)
    }
    #endif
}
