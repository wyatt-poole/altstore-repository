import SwiftUI

// The one store the whole UI reads from. All planner logic lives on the
// server: this just fetches the computed view, sends actions and keeps the
// last good view on screen when the server is unreachable.
@MainActor
final class PlannerStore: ObservableObject {
    /// Chat the "Ask" button opens after the question is handed to the server.
    static let chatURL = URL(string: "https://claude.ai/code/session_019nY9S4FnrQna93FgGrtMdT")!

    let base: URL

    @Published private(set) var view: PlannerView?
    @Published private(set) var online = true
    @Published private(set) var lastSync: Date?
    @Published var toast: Toast?

    private var poller: Task<Void, Never>?

    // Every request gets a ticket number. A response older than the one
    // already shown is dropped, so a slow poll can't undo a fresh action.
    private var nextTicket = 0
    private var shownTicket = -1

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    init(base: URL) {
        self.base = base
        // Show the last view right away, even before the first fetch.
        if let data = try? Data(contentsOf: Self.cacheFile),
           let cached = try? decoder.decode(PlannerView.self, from: data) {
            view = cached
        }
    }

    // MARK: Polling

    /// Refetches every 15 s while the app is open. That also keeps the
    /// "now" bits (current task, times) fresh.
    func startPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    func stopPolling() {
        poller?.cancel()
        poller = nil
    }

    // MARK: Requests

    func refresh() async {
        let ticket = takeTicket()
        do {
            let (data, response) = try await session.data(from: endpoint("api/view"))
            guard status(response) == 200 else { throw URLError(.badServerResponse) }
            try show(data, ticket: ticket)
        } catch {
            if isCancellation(error) { return }
            online = false
        }
    }

    /// Sends {"op": op, ...fields} and shows the view the server answers with.
    /// Returns false if it didn't go through.
    @discardableResult
    func act(_ op: String, _ fields: [String: Any] = [:]) async -> Bool {
        var body = fields
        body["op"] = op
        let ticket = takeTicket()
        do {
            let (data, response) = try await post("api/action", body)
            let code = status(response)
            if code == 409 {
                // Someone else changed the plan first: just load the fresh one.
                await refresh()
                return false
            }
            guard (200..<300).contains(code) else { throw URLError(.badServerResponse) }
            try show(data, ticket: ticket)
            return true
        } catch {
            if isCancellation(error) { return false }
            online = false
            showToast("Couldn't reach the planner. Nothing was changed.")
            return false
        }
    }

    /// Hands a question to the server. True when it answered ok.
    func ask(_ text: String) async -> Bool {
        do {
            let (data, response) = try await post("api/ask", ["text": text])
            guard (200..<300).contains(status(response)) else { throw URLError(.badServerResponse) }
            let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return reply?["ok"] as? Bool ?? true
        } catch {
            showToast("Couldn't send that. Try again.")
            return false
        }
    }

    // MARK: Local tweaks

    /// Applies a new order right away so a dragged row doesn't jump back
    /// while the server answers.
    func reorderLocally(dayKey: String, ids: [String]) {
        guard var current = view,
              var days = current.days,
              let index = days.firstIndex(where: { $0.key == dayKey })
        else { return }
        var byID: [String: PlannerItem] = [:]
        for item in days[index].list where byID[item.id] == nil {
            byID[item.id] = item
        }
        days[index].items = ids.compactMap { byID[$0] }
        current.days = days
        view = current
    }

    /// Finds an item and the day it's in.
    func find(_ id: String) -> (item: PlannerItem, day: PlannerDay)? {
        for day in view?.days ?? [] {
            if let item = day.list.first(where: { $0.id == id }) {
                return (item, day)
            }
        }
        return nil
    }

    // MARK: Toasts

    func showToast(_ text: String, undo: Bool = false) {
        let new = Toast(text: text, undo: undo)
        withAnimation(.snappy) { toast = new }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, self.toast?.id == new.id else { return }
            withAnimation(.snappy) { self.toast = nil }
        }
    }

    // MARK: Helpers

    private func endpoint(_ path: String) -> URL {
        base.appendingPathComponent(path)
    }

    private func post(_ path: String, _ body: [String: Any]) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: endpoint(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await session.data(for: request)
    }

    private func takeTicket() -> Int {
        nextTicket += 1
        return nextTicket
    }

    private func status(_ response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    private func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    /// Decodes a view and puts it on screen, unless a newer one already is.
    private func show(_ data: Data, ticket: Int) throws {
        let fresh = try decoder.decode(PlannerView.self, from: data)
        online = true
        lastSync = Date()
        guard ticket > shownTicket else { return }
        shownTicket = ticket
        withAnimation(.snappy) { view = fresh }
        try? data.write(to: Self.cacheFile, options: .atomic)
    }

    nonisolated private static var cacheFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("planner-view.json")
    }

    nonisolated static func clearCache() {
        try? FileManager.default.removeItem(at: cacheFile)
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let undo: Bool
}
