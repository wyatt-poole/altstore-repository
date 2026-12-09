import Foundation

// Holds the planner server base URL. It contains a secret path, so it only
// ever lives in UserDefaults on the device, never in the repo.
final class AppSettings: ObservableObject {
    private static let key = "serverURL"

    @Published private(set) var serverURL: URL?

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.key) {
            serverURL = Self.validServer(saved)
        }
    }

    func save(_ url: URL) {
        UserDefaults.standard.set(url.absoluteString, forKey: Self.key)
        serverURL = url
    }

    func reset() {
        UserDefaults.standard.removeObject(forKey: Self.key)
        ScreenStore.clearCache()
        serverURL = nil
    }

    /// Pulls the server out of wyattplanner://setup?u=<percent-encoded URL>.
    /// URLComponents already undoes the percent-encoding of the query value.
    static func serverURL(fromSetupLink link: URL) -> URL? {
        guard link.scheme?.lowercased() == "wyattplanner",
              link.host?.lowercased() == "setup",
              let parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              let value = parts.queryItems?.first(where: { $0.name == "u" })?.value
        else { return nil }
        return validServer(value)
    }

    /// Clipboard fallback: accepts either a whole setup link or a bare server URL.
    static func serverURL(fromPastedText text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let link = URL(string: trimmed), link.scheme?.lowercased() == "wyattplanner" {
            return serverURL(fromSetupLink: link)
        }
        return validServer(trimmed)
    }

    /// Only http(s) URLs with a host count. The path always ends in "/" so
    /// "api/view" can be added on the end.
    private static func validServer(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text),
              let scheme = parts.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              parts.host != nil
        else { return nil }
        if !parts.path.hasSuffix("/") { parts.path += "/" }
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }
}

/// The installed app's version, shown plainly at the bottom of home ("Planner 2.3.0 (build 14)")
/// and sent to the server on every request as X-App-Version ("2.3.0 (14)").
enum AppInfo {
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }
    static var header: String { "\(version) (\(build))" }
    static var line: String { "Planner \(version) (build \(build))" }
}
