#if DEBUG
import SwiftUI

// Made-up Wednesday Dec 9, "now" = 2:05 PM (the screenshot status bar time).

struct MTask: Identifiable {
    enum State { case done, now, next, free, bed }

    let id = UUID()
    var time: String
    var title: String          // short, smart title (never the full lecture string)
    var tag: String? = nil     // course + lecture
    var hw: String? = nil      // which homework it covers
    var length: String
    var state: State = .next
    var locked = false
    var late = false
}

enum MockData {
    static let done: [MTask] = [
        MTask(time: "9:10", title: "Meds + breakfast", length: "30 min", state: .done),
        MTask(time: "10:00", title: "Email Bleakney", tag: "EMGT", length: "15 min", state: .done),
        MTask(time: "10:25", title: "Second-order poles", tag: "ME4555 · L12", hw: "HW6 P3", length: "1 h 40 min", state: .done),
        MTask(time: "12:30", title: "Lunch", length: "40 min", state: .done),
    ]

    static let now = MTask(time: "2:05", title: "Second-order specs", tag: "ME4555 · L12", hw: "HW6 P4",
                           length: "25 min", state: .now)

    static let later: [MTask] = [
        MTask(time: "2:40", title: "Feedback + steady state", tag: "ME4555 · L13-14", hw: "HW7 first half", length: "1 h 30 min"),
        MTask(time: "4:20", title: "Heat transfer HW3", tag: "ME4570", length: "1 h", late: true),
        MTask(time: "5:30", title: "Pull day", tag: "Marino", length: "1 h 15 min", locked: true),
        MTask(time: "7:00", title: "Dinner", length: "30 min"),
        MTask(time: "7:40", title: "Bio flash cards", tag: "BIOL", length: "20 min"),
        MTask(time: "8:10", title: "Free time", length: "4 h 50 min", state: .free),
        MTask(time: "1:00", title: "Bed", length: "Lights out", state: .bed, locked: true),
    ]
}
#endif
