import Foundation

// Data shared between the app and the widget extension through an App Group.
//
// SideStore (like AltStore) re-signs the app with the team ID added to the
// ids: com.wyattpoole.planner becomes com.wyattpoole.planner.<TEAM>, and the
// group group.com.wyattpoole.planner becomes group.com.wyattpoole.planner.<TEAM>.
// So the group id is worked out at runtime from the real bundle id, and the
// plain one is tried as a fallback. If neither is available everything here
// quietly returns nil and the widget shows "Open Planner".
enum SharedStore {
    static let plainGroup = "group.com.wyattpoole.planner"

    /// The first App Group this build can actually open.
    static let groupID: String? = {
        var bundle = Bundle.main.bundleIdentifier ?? ""
        // Extensions are <app id>.widget; the group follows the app id.
        if bundle.hasSuffix(".widget") { bundle = String(bundle.dropLast(".widget".count)) }
        let candidates = ["group." + bundle, plainGroup]
        return candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }()

    static var defaults: UserDefaults? {
        groupID.flatMap { UserDefaults(suiteName: $0) }
    }

    /// Server base URL (ends in "/"). Written by the app, read by the widget.
    static var baseURL: URL? {
        get { defaults?.string(forKey: "serverURL").flatMap(URL.init(string:)) }
        set { defaults?.set(newValue?.absoluteString, forKey: "serverURL") }
    }

    /// Last widget data, so the widget has something to show offline.
    static var widget: WidgetData? {
        get {
            guard let data = defaults?.data(forKey: "widgetJSON") else { return nil }
            return try? JSONDecoder().decode(WidgetData.self, from: data)
        }
        set {
            defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "widgetJSON")
        }
    }

    /// GET {base}api/widget
    static func fetchWidget(base: URL) async throws -> WidgetData {
        var request = URLRequest(url: base.appendingPathComponent("api/widget"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(WidgetData.self, from: data)
    }
}

/// GET api/widget: {"title","now_title","now_meta","now_end_ms","next","banner","progress","updated_ms"}
struct WidgetData: Codable, Equatable {
    var title: String?
    var nowTitle: String?
    var nowMeta: String?
    var nowEndMs: Double?
    var next: String?
    var banner: String?
    var progress: Double?
    var updatedMs: Double?

    var nowEnd: Date? {
        nowEndMs.map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    static let sample = WidgetData(title: "Monday", nowTitle: "Gym, Marino", nowMeta: "42 min left",
                                   nowEndMs: Date().addingTimeInterval(42 * 60).timeIntervalSince1970 * 1000,
                                   next: "Then 4:05 Lunch", banner: "8 left, on track", progress: 0.45,
                                   updatedMs: nil)
}
