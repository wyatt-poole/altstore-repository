import Foundation

// Holds the planner server URL. It contains a secret path, so it only ever
// lives in UserDefaults on the device, never in the repo.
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

    /// Only http(s) URLs with a host count as a server.
    private static func validServer(_ text: String) -> URL? {
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil
        else { return nil }
        return url
    }
}
