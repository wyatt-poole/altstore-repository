// SideStoreBridgeApp.swift
// Opened by a universal link -> works out the sidestore:// URL -> opens SideStore.

import SwiftUI

@main
struct SideStoreBridgeApp: App {
    @StateObject private var model = BridgeModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                // Custom schemes (sidestorebridge://) and, on SwiftUI, universal links too.
                .onOpenURL { model.handle($0) }
                // Universal links can also arrive as a browsing activity. Both paths are
                // wired up; BridgeModel ignores the duplicate.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handle(url) }
                }
        }
    }
}

@MainActor
final class BridgeModel: ObservableObject {
    /// One line shown in the app so you can see what happened.
    @Published var status = "Waiting for a link."
    /// Set when the link didn't say install vs source; the UI asks.
    @Published var needsChoice: BridgeLink?
    /// Last few links handled (newest first).
    @Published var recent: [String] = []

    private var lastURL: URL?
    private var lastTime = Date.distantPast

    func handle(_ url: URL) {
        // onOpenURL and onContinueUserActivity can both fire for one tap.
        if url == lastURL, Date().timeIntervalSince(lastTime) < 2 { return }
        lastURL = url
        lastTime = Date()

        guard let link = BridgeLink.parse(url) else {
            status = "Not a link I can use: \(url.absoluteString)"
            return
        }
        guard let action = link.action else {
            needsChoice = link
            status = "Install app or add source?"
            return
        }
        send(link, as: action)
    }

    func send(_ link: BridgeLink, as action: BridgeAction) {
        needsChoice = nil
        Task {
            // A .json that isn't an AltSource goes back to Safari instead.
            if action == .source, link.target.pathExtension.lowercased() == "json",
               await BridgeLink.looksLikeAltSource(link.target) == false {
                status = "Not an AltSource, opened it in Safari."
                await UIApplication.shared.open(link.target)
                return
            }

            let out = link.sideStoreURL(action)
            let opened = await UIApplication.shared.open(out)
            status = opened
                ? (action == .install ? "Sent to SideStore: install" : "Sent to SideStore: add source")
                : "SideStore didn't open. Is it installed?"
            recent.insert("\(action.rawValue): \(link.target.absoluteString)", at: 0)
            if recent.count > 5 { recent.removeLast() }
        }
    }
}
