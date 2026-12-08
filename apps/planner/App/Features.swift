import ActivityKit
import Foundation
import UserNotifications
import WidgetKit

// Everything that runs after a home refresh: widget data, the Live Activity
// and scheduled notifications. Each can be switched off from the server with
// config.flags (widgets, live_activity, notifications).
@MainActor
final class Features {
    static let shared = Features()

    private var lastNotifications: Data?
    private var lastActivityState: PlannerActivityAttributes.ContentState?

    func attach(_ store: ScreenStore) {
        SharedStore.baseURL = store.base
        store.afterRefresh = { [weak self] store in
            Task { await self?.afterRefresh(store) }
        }
        store.extraHook = { [weak self] hook in
            self?.handle(hook) ?? false
        }
        askForNotificationsOnce()
    }

    private func flag(_ store: ScreenStore, _ name: String) -> Bool {
        store.config["flags"][name].bool ?? true
    }

    private func afterRefresh(_ store: ScreenStore) async {
        let widgets = flag(store, "widgets")
        let live = flag(store, "live_activity")

        if widgets || live {
            do {
                let data = try await SharedStore.fetchWidget(base: store.base)
                if widgets && data != SharedStore.widget {
                    SharedStore.widget = data
                    WidgetCenter.shared.reloadAllTimelines()
                }
                if live {
                    await updateActivity(from: data)
                } else {
                    await endActivities()
                }
            } catch {
                store.log("widget: \(error.localizedDescription)")
            }
        } else {
            await endActivities()
        }

        if flag(store, "notifications") {
            await syncNotifications(store)
        }

        // Real alarms (2.3): config.flags.alarms, on by default.
        if flag(store, "alarms") {
            await AlarmSync.shared.sync(base: store.base) { line in store.log(line) }
        }
    }

    // MARK: Hooks

    /// {"type":"live_activity", "action":"start"|"update"|"end", "title", "meta", "end_ms", "next"}
    private func handle(_ hook: JSON) -> Bool {
        guard hook["type"].string == "live_activity" else { return false }
        if hook["action"].string == "end" || hook["title"].string == nil {
            Task { await endActivities() }
        } else {
            let state = PlannerActivityAttributes.ContentState(
                title: hook["title"].string ?? "",
                meta: hook["meta"].string,
                endMs: hook["end_ms"].double,
                next: hook["next"].string)
            Task { await show(state) }
        }
        return true
    }

    // MARK: Live Activity

    private func updateActivity(from data: WidgetData) async {
        guard let title = data.nowTitle, !title.isEmpty else {
            await endActivities()
            return
        }
        await show(PlannerActivityAttributes.ContentState(
            title: title, meta: data.nowMeta, endMs: data.nowEndMs, next: data.next))
    }

    /// Starts the activity, or updates the running one if anything changed.
    private func show(_ state: PlannerActivityAttributes.ContentState) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: state, staleDate: state.end?.addingTimeInterval(60))
        if let running = Activity<PlannerActivityAttributes>.activities.first {
            guard state != lastActivityState else { return }
            await running.update(content)
        } else {
            _ = try? Activity<PlannerActivityAttributes>.request(attributes: PlannerActivityAttributes(), content: content, pushType: nil)
        }
        lastActivityState = state
    }

    private func endActivities() async {
        for activity in Activity<PlannerActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        lastActivityState = nil
    }

    // MARK: Notifications

    /// Asked once, the first time 2.1 or later runs.
    private func askForNotificationsOnce() {
        let key = "askedForNotifications"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// GET api/notifications -> [{"id","at_ms","title","body"}]; replaces all
    /// pending local notifications when the list changes.
    private func syncNotifications(_ store: ScreenStore) async {
        do {
            var request = URLRequest(url: store.base.appendingPathComponent("api/notifications"))
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            guard data != lastNotifications, let list = JSON.parse(data)?.array else { return }

            let center = UNUserNotificationCenter.current()
            center.removeAllPendingNotificationRequests()
            let now = Date().timeIntervalSince1970 * 1000
            // iOS keeps at most 64 pending; take the soonest.
            let upcoming = list
                .filter { ($0["at_ms"].double ?? 0) > now }
                .sorted { ($0["at_ms"].double ?? 0) < ($1["at_ms"].double ?? 0) }
                .prefix(60)
            for (index, item) in upcoming.enumerated() {
                let content = UNMutableNotificationContent()
                content.title = item["title"].string ?? "Planner"
                content.body = item["body"].string ?? ""
                content.sound = .default
                let seconds = max(1, ((item["at_ms"].double ?? now) - now) / 1000)
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
                let id = item["id"].string ?? "planner-\(index)"
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
            lastNotifications = data
        } catch {
            store.log("notifications: \(error.localizedDescription)")
        }
    }
}
