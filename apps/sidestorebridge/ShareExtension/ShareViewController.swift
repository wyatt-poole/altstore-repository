// ShareViewController.swift
// "Open in SideStore" share action. Takes the shared link (or the first link
// in shared text), builds the sidestore:// URL and opens SideStore directly.
//
// Extensions aren't normally allowed to open other apps, so openOutside() finds the
// UIApplication up the responder chain and calls its open method by selector.
// Fine for a sideloaded app (would not pass App Store review).

import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task { await run() }
    }

    // MARK: Flow

    private func run() async {
        guard let url = await sharedURL() else {
            return fail("No link found in what you shared.")
        }
        if url.isFileURL {
            // SideStore can't read our sandbox. Its own Files share entry handles files.
            return fail("That's a file. Use SideStore's own entry in the share sheet for files.")
        }
        guard let link = BridgeLink.parse(url) else {
            return fail("Not a link SideStore can use:\n\(url.absoluteString)")
        }
        if let action = link.action {
            await send(link, as: action)
        } else {
            ask(link)
        }
    }

    private func send(_ link: BridgeLink, as action: BridgeAction) async {
        if action == .source, link.target.pathExtension.lowercased() == "json",
           await BridgeLink.looksLikeAltSource(link.target) == false {
            return fail("That .json isn't an AltSource.")
        }
        guard openOutside(link.sideStoreURL(action)) else {
            return fail("Couldn't open SideStore from here.")
        }
        // Small delay so the open goes through before the sheet closes.
        try? await Task.sleep(nanoseconds: 300_000_000)
        done()
    }

    // MARK: Reading the shared item

    private func sharedURL() async -> URL? {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }

        // A real URL first...
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let item = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) {
                if let url = item as? URL { return url }
                if let s = item as? String, let url = URL(string: s) { return url }
                if let d = item as? Data, let s = String(data: d, encoding: .utf8), let url = URL(string: s) { return url }
            }
        }
        // ...then the first link inside shared text (Discord messages etc).
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String,
               let url = firstLink(in: text) {
                return url
            }
        }
        return nil
    }

    private func firstLink(in text: String) -> URL? {
        // altstore:// and sidestore:// aren't picked up by the data detector, check those by hand.
        for word in text.split(whereSeparator: { $0.isWhitespace }) {
            let w = String(word)
            if w.hasPrefix("altstore://") || w.hasPrefix("sidestore://"), let url = URL(string: w) { return url }
        }
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        return detector?.firstMatch(in: text, options: [], range: range)?.url
    }

    // MARK: Opening SideStore

    private func openOutside(_ url: URL) -> Bool {
        // UIApplication.open is marked unavailable in extensions, so call it by name:
        // walk up the responder chain to the UIApplication and invoke the
        // open(_:options:completionHandler:) selector directly.
        typealias OpenFn = @convention(c) (AnyObject, Selector, URL, [UIApplication.OpenExternalURLOptionsKey: Any], ((Bool) -> Void)?) -> Void
        let sel = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.responds(to: sel), let imp = r.method(for: sel) {
                unsafeBitCast(imp, to: OpenFn.self)(r, sel, url, [:], nil)
                return true
            }
            responder = r.next
        }
        return false
    }

    // MARK: UI bits

    private func ask(_ link: BridgeLink) {
        let sheet = UIAlertController(title: "What is this link?", message: link.target.absoluteString, preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: "Install app (.ipa)", style: .default) { _ in
            Task { await self.send(link, as: .install) }
        })
        sheet.addAction(UIAlertAction(title: "Add source", style: .default) { _ in
            Task { await self.send(link, as: .source) }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in self.done() })
        present(sheet, animated: true)
    }

    private func fail(_ message: String) {
        let alert = UIAlertController(title: "Open in SideStore", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in self.done() })
        present(alert, animated: true)
    }

    private func done() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
