import SwiftUI

// The JSON the server sends from GET api/view (and POST api/action).
// Everything is optional so a missing field never breaks decoding; the
// decoder turns snake_case keys into camelCase (now_card -> nowCard).

struct PlannerView: Codable {
    var version: Double?
    var now: Double?
    var title: String?
    var banner: Banner?
    var progress: Double?
    var nowCard: NowCard?
    var days: [PlannerDay]?
    var trash: [TrashItem]?
}

struct Banner: Codable {
    var text: String?
    var sub: String?
    var tone: String?   // "late", "early" or ""
}

struct NowCard: Codable {
    var id: String
    var label: String?
    var title: String?
    var meta: String?
    var progress: Double?
    var canMore: Bool?
    var next: String?
}

struct PlannerDay: Codable, Identifiable {
    var key: String
    var title: String?
    var range: String?
    var doneCount: Int?
    var items: [PlannerItem]?

    var id: String { key }
    var list: [PlannerItem] { items ?? [] }
}

struct PlannerItem: Codable, Identifiable {
    var id: String
    var title: String?
    var time: String?
    var sub: String?
    var hint: String?
    var color: ItemColor?
    var done: Bool?
    var locked: Bool?
    var merged: Bool?
    var due: Bool?
    var now: Bool?
    var kind: String?      // "task", "free" or "bed"
    var minutes: Double?
    var m0: Double?
    var lockTime: String?  // "18:00"
    var canDrag: Bool?
    var canMergeUp: Bool?
    var canMergeDown: Bool?
    var start: String?
    var end: String?

    var isDone: Bool { done ?? false }
    var isLocked: Bool { locked ?? false }
    var isMerged: Bool { merged ?? false }
    /// Free time and bed rows are shown quietly, without a tick circle.
    var isTask: Bool { (kind ?? "task") == "task" }
    var wholeMinutes: Int { Int((minutes ?? 0).rounded()) }
}

struct ItemColor: Codable {
    var light: String?
    var dark: String?

    var color: Color {
        Palette.dynamic(light ?? dark ?? "#141210", dark ?? light ?? "#f1ede8")
    }
}

struct TrashItem: Codable, Identifiable {
    var index: Int
    var title: String?
    var from: String?
    var when: String?

    var id: Int { index }
}
