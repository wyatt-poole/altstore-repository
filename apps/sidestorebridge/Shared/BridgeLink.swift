// BridgeLink.swift
// Shared by the app and the share extension.
// Turns whatever link came in into the sidestore:// URL SideStore understands.

import Foundation

/// What SideStore should do with the target URL.
enum BridgeAction: String {
    case install   // sidestore://install?url=<.ipa>
    case source    // sidestore://source?url=<AltSource .json>
}

struct BridgeLink: Equatable {
    /// nil means we couldn't tell from the URL alone; the UI asks.
    var action: BridgeAction?
    /// The real .ipa or source URL.
    var target: URL

    /// GitHub Pages domain listed in the app's Associated Domains.
    static let bridgeHost = "wyatt-poole.github.io"

    // MARK: Parsing

    /// Accepts any of:
    ///   https://wyatt-poole.github.io/ssb/install/?url=...   (universal link)
    ///   https://wyatt-poole.github.io/ssb/source/?url=...
    ///   sidestorebridge://install?url=...  / source / open
    ///   altstore://install?url=...  altstore://source?url=...  (same for sidestore://)
    ///   a plain https link to an .ipa or .json
    static func parse(_ url: URL) -> BridgeLink? {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""

        // 1. Our universal link. The path says what to do: /ssb/<install|source|open>/
        if scheme == "https" || scheme == "http", host == bridgeHost, url.path.hasPrefix("/ssb") {
            guard let inner = innerURL(of: url) else { return nil }
            let parts = url.path.split(separator: "/").map(String.init)   // ["ssb", "install"]
            let hinted = parts.count > 1 ? BridgeAction(rawValue: parts[1].lowercased()) : nil
            return resolve(inner, hint: hinted)
        }

        // 2. Our own scheme, mostly for Shortcuts.
        if scheme == "sidestorebridge" {
            guard let inner = innerURL(of: url) else { return nil }
            return resolve(inner, hint: BridgeAction(rawValue: host))
        }

        // 3. Anything else (plain https, altstore://, sidestore://).
        return resolve(url, hint: nil)
    }

    /// Unwraps altstore:// / sidestore:// links and guesses the action from the file type.
    private static func resolve(_ url: URL, hint: BridgeAction?) -> BridgeLink? {
        let scheme = url.scheme?.lowercased() ?? ""

        if scheme == "altstore" || scheme == "sidestore" {
            // altstore://source?url=X  ->  action from the host, target X
            guard let inner = innerURL(of: url) else { return nil }
            let action = BridgeAction(rawValue: url.host?.lowercased() ?? "") ?? hint
            return BridgeLink(action: action ?? guess(inner), target: inner)
        }

        guard scheme == "https" || scheme == "http" else { return nil }
        return BridgeLink(action: hint ?? guess(url), target: url)
    }

    /// .ipa = install, .json = source, else unknown.
    static func guess(_ url: URL) -> BridgeAction? {
        switch url.pathExtension.lowercased() {
        case "ipa": return .install
        case "json": return .source
        default: break
        }
        // Links like download.php?file=App.ipa
        let whole = url.absoluteString.lowercased()
        if whole.contains(".ipa") { return .install }
        if whole.contains(".json") { return .source }
        return nil
    }

    /// Reads the url= query value (already percent-decoded by URLComponents).
    private static func innerURL(of url: URL) -> URL? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let raw = items.first(where: { $0.name.lowercased() == "url" })?.value,
              let inner = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return inner
    }

    // MARK: Output

    /// sidestore://install?url=<encoded>  or  sidestore://source?url=<encoded>
    func sideStoreURL(_ action: BridgeAction) -> URL {
        // Strict encoding so & = + ? # inside the target survive the trip.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encoded = target.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) ?? target.absoluteString
        return URL(string: "sidestore://\(action.rawValue)?url=\(encoded)")!
    }

    // MARK: AltSource check

    /// For .json links: is it really an AltSource (has an "apps" array)?
    /// true = yes, false = it's some other JSON, nil = couldn't tell in time (treat as a source).
    static func looksLikeAltSource(_ url: URL, timeout: TimeInterval = 3) async -> Bool? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            return obj["apps"] is [Any]
        } catch {
            return nil
        }
    }
}
