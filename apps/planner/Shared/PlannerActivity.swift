import ActivityKit
import Foundation

// Live Activity for the current task. The app starts and updates it; the
// widget extension draws it on the lock screen and in the Dynamic Island.
struct PlannerActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var meta: String?
        var endMs: Double?
        var next: String?

        var end: Date? {
            endMs.map { Date(timeIntervalSince1970: $0 / 1000) }
        }
    }
}
