import Foundation

// MARK: - Model

struct Option: Hashable {
    let letter: String
    var text: String
    var isCorrect: Bool
}

struct Question: Identifiable {
    let id: Int
    var stem: String
    var options: [Option] = []
    var correct: [Option] { options.filter { $0.isCorrect } }
    var formula: String? { Bank.formula(for: id) }
}

struct Topic: Identifiable {
    let name: String
    let ranges: [ClosedRange<Int>]   // empty = all
    var id: String { name }
    func contains(_ n: Int) -> Bool { ranges.isEmpty || ranges.contains { $0.contains(n) } }
}

struct WordChoice: Hashable {
    let term: String    // grouped form (stem)
    let label: String   // most common surface form
    let count: Int      // questions in the current set containing it
}

// MARK: - Bank

final class Bank {
    static let shared = Bank()

    static let topics: [Topic] = [   // A-Z, All last
        Topic(name: "Audit/Success", ranges: [167...227]),
        Topic(name: "Closure", ranges: [228...278, 281...281]),
        Topic(name: "Control", ranges: [127...166]),
        Topic(name: "Monitoring/EV", ranges: [92...126]),
        Topic(name: "Resources", ranges: [60...91]),
        Topic(name: "Scheduling", ranges: [1...59, 279...280]),
        Topic(name: "All", ranges: []),
    ]

    static func formula(for id: Int) -> String? {
        if (34...38).contains(id) { return "TE = (a + 4m + b) / 6" }
        if (43...45).contains(id) || id == 280 { return "Z = (D - μ) / √(σ²μ)" }
        return nil
    }

    let questions: [Question]
    let byId: [Int: Question]
    let loadError: String?
    private let terms: [Int: Set<String>]
    private let display: [String: String]

    init() {
        var text = ""
        var err: String? = nil
        if let url = Bundle.main.url(forResource: "bank", withExtension: "txt") {
            if let t = try? String(contentsOf: url, encoding: .utf8) { text = t }
            else if let t = try? String(contentsOf: url, encoding: .windowsCP1252) { text = t }
            else { err = "Could not read bank.txt" }
        } else {
            err = "bank.txt is not in the app bundle"
        }
        let qs = Bank.parse(text)
        questions = qs
        byId = Dictionary(qs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        loadError = err

        var t: [Int: Set<String>] = [:]
        var surf: [String: [String: Int]] = [:]
        for q in qs {
            var set = Set<String>()
            let source = q.stem + " " + q.correct.map { $0.text }.joined(separator: " ")
            for w in Bank.tokens(source) {
                if Bank.stop.contains(w) { continue }
                let s = Bank.stemWord(w)
                if Bank.stop.contains(s) { continue }
                set.insert(s)
                surf[s, default: [:]][w, default: 0] += 1
            }
            t[q.id] = set
        }
        terms = t
        display = surf.mapValues { forms in
            forms.max { a, b in a.value < b.value || (a.value == b.value && a.key.count > b.key.count) }!.key
        }
    }

    func has(_ id: Int, _ term: String) -> Bool { terms[id]?.contains(term) ?? false }

    // MARK: Parsing

    private static let qRe = try! NSRegularExpression(pattern: #"^(\d{1,3})\.(?!\d)\s*(.*)$"#)
    private static let oRe = try! NSRegularExpression(pattern: #"^(\*?)\s*\(?([a-dA-D])[\).]\s*(.*)$"#)
    private static let junkRe = try! NSRegularExpression(
        pattern: #"^(page\s*)?\d+(\s*(of|/)\s*\d+)?$"#, options: [.caseInsensitive])
    private static let letters = ["a", "b", "c", "d"]

    static func match(_ re: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    static func parse(_ raw: String) -> [Question] {
        let lines = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var freq: [String: Int] = [:]
        for l in lines { freq[l, default: 0] += 1 }

        var out: [Question] = []
        var cur: Question? = nil

        for line in lines {
            if match(junkRe, line) != nil { continue }                     // page numbers
            let looksOption = match(oRe, line) != nil
            let looksQuestion = match(qRe, line) != nil
            if freq[line, default: 0] >= 4 && !looksOption && !looksQuestion { continue } // repeated header/footer

            if let m = match(qRe, line), let n = Int(m[1]) {
                let last = cur?.id ?? out.last?.id ?? 0
                if n > last && n <= last + 5 {
                    if let q = cur { out.append(q) }
                    cur = Question(id: n, stem: m[2])
                    continue
                }
            }
            guard var q = cur else { continue }                            // before first question

            var body = line
            var star = false
            if body.hasSuffix("*") {
                star = true
                body = String(body.dropLast()).trimmingCharacters(in: .whitespaces)
            }
            let idx = q.options.count
            if idx < 4, let m = match(oRe, body), m[2].lowercased() == letters[idx] {
                var text = m[3]
                if text.hasPrefix("*") {
                    star = true
                    text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
                }
                q.options.append(Option(letter: letters[idx], text: text, isCorrect: star || !m[1].isEmpty))
            } else if q.options.isEmpty {
                q.stem += (q.stem.isEmpty ? "" : " ") + body
            } else {
                q.options[idx - 1].text += " " + body
                if star { q.options[idx - 1].isCorrect = true }
            }
            cur = q
        }
        if let q = cur { out.append(q) }
        return out
    }

    // MARK: Words

    static let stop: Set<String> = [
        // filler requested
        "project", "following", "which", "author", "authors", "used", "use", "describes", "describe", "describ",
        // general
        "the", "and", "for", "are", "was", "were", "been", "being", "have", "has", "had", "having", "not",
        "but", "with", "without", "from", "into", "onto", "upon", "that", "this", "these", "those", "there",
        "their", "they", "them", "then", "than", "what", "when", "where", "who", "whom", "whose", "why", "how",
        "all", "any", "each", "every", "both", "either", "neither", "none", "some", "such", "other", "others",
        "another", "more", "most", "less", "least", "many", "much", "very", "can", "could", "should", "would",
        "will", "shall", "may", "might", "must", "does", "did", "doing", "done", "its", "his", "her", "our",
        "your", "you", "one", "two", "three", "four", "five", "also", "only", "just", "about", "above", "below",
        "after", "before", "between", "during", "over", "under", "again", "further", "once", "here", "out",
        "off", "own", "same", "too", "nor", "because", "while", "until", "against", "through", "per", "via",
        "true", "false", "statement", "statements", "best", "correct", "incorrect", "listed", "list", "called",
        "known", "term", "refer", "refers", "referred", "example", "include", "includes", "including",
        "typically", "usually", "generally", "often", "following:", "answer", "question", "like", "within",
        "among", "type", "types", "way", "ways", "well", "make", "makes", "made", "get", "gets", "given",
        "give", "based", "according", "regarding", "related", "relate", "important", "primary", "main",
        "stand", "matches", "match", "description", "describe", "contain", "contains", "considered", "consider",
        "even", "part", "possible", "purpose", "associated", "required", "require", "number", "amount", "common",
        "kind", "kinds", "item", "items", "thing", "things", "something", "means", "mean", "involve", "involves",
    ]

    static func tokens(_ s: String) -> [String] {
        s.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { $0.count >= 3 }
    }

    /// Light suffix stripping so word forms group (audit/audits/audited/auditing).
    static func stemWord(_ w: String) -> String {
        var s = w
        if s.hasSuffix("ies") && s.count > 4 { s = String(s.dropLast(3)) + "y" }
        else if s.hasSuffix("sses") { s = String(s.dropLast(2)) }
        else if s.hasSuffix("s") && !s.hasSuffix("ss") && !s.hasSuffix("us") && !s.hasSuffix("is") && s.count > 3 {
            s = String(s.dropLast())
        }
        var stripped = false
        if s.hasSuffix("ing") && s.count > 5 { s = String(s.dropLast(3)); stripped = true }
        else if s.hasSuffix("ed") && s.count > 4 { s = String(s.dropLast(2)); stripped = true }
        if stripped, s.count > 3, let l = s.last, l == s.dropLast().last, l != "s" { s = String(s.dropLast()) }
        if s.hasSuffix("e") && s.count > 4 { s = String(s.dropLast()) }
        return s
    }

    private struct Bits {
        var w: [UInt64]
        init(_ maxId: Int) { w = Array(repeating: 0, count: maxId / 64 + 1) }
        mutating func insert(_ i: Int) { w[i / 64] |= (UInt64(1) << UInt64(i % 64)) }
        func overlap(_ o: Bits) -> Int {
            var c = 0
            for k in 0..<min(w.count, o.w.count) { c += (w[k] & o.w[k]).nonzeroBitCount }
            return c
        }
        mutating func formUnion(_ o: Bits) { for k in 0..<min(w.count, o.w.count) { w[k] |= o.w[k] } }
        var count: Int { w.reduce(0) { $0 + $1.nonzeroBitCount } }
    }

    /// Words ordered in pages of 6. Each word is chosen to cover the most questions not yet
    /// covered by words already shown (so every question gets one of its words early),
    /// overlapping little with the other words on its page.
    func rankWords(_ ids: [Int], alphabetical: Bool = false) -> [WordChoice] {
        let n = ids.count
        guard n > 1, let maxId = ids.max() else { return [] }
        var post: [String: Bits] = [:]
        var cnt: [String: Int] = [:]
        for id in ids {
            for t in terms[id] ?? [] {
                post[t, default: Bits(maxId)].insert(id)
                cnt[t, default: 0] += 1
            }
        }
        let limit = max(Int(0.6 * Double(n)), 2)
        let cands = cnt.filter { $0.value < n && $0.value <= limit }.map { $0.key }.sorted()

        var result: [WordChoice] = []
        var used = Set<String>()
        var covered = Bits(maxId)
        var coveredCount = 0
        while result.count < 150 {
            var page: [String] = []
            while page.count < 6 {
                if coveredCount >= n { covered = Bits(maxId); coveredCount = 0 }   // everything covered: next round
                var best: String? = nil
                var bestNew = -1.0
                var bestBal = -1
                for c in cands where !used.contains(c) {
                    let a = cnt[c]!
                    var ov = 0.0
                    for p in page {
                        let i = post[c]!.overlap(post[p]!)
                        ov = max(ov, Double(i) / Double(min(a, cnt[p]!)))
                    }
                    if ov > 0.9 { continue }
                    let fresh = Double(a - post[c]!.overlap(covered)) * (1 - ov)
                    let bal = min(a, n - a)
                    if fresh > bestNew || (fresh == bestNew && bal > bestBal) {
                        bestNew = fresh; bestBal = bal; best = c
                    }
                }
                guard let b = best else { break }
                used.insert(b)
                page.append(b)
                covered.formUnion(post[b]!)
                coveredCount = covered.count
                result.append(WordChoice(term: b, label: display[b] ?? b, count: cnt[b]!))
            }
            if page.isEmpty { break }
        }
        // "All" has too many words to scan by rank: list them A-Z across pages instead.
        if alphabetical { result.sort { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending } }
        return result
    }

    // MARK: Previews

    private static let boilerplate: [NSRegularExpression] = [
        #"^listed below are[^.?:]*[.?:]\s*"#,
        #"^there are several conventions[^.?:]*[.?:]\s*"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static func norm(_ w: String) -> String { w.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Preview text per question with boilerplate shared with other listed questions removed.
    func previews(_ ids: [Int]) -> [Int: String] {
        var words: [Int: [String]] = [:]
        for id in ids {
            var s = byId[id]?.stem ?? ""
            for re in Bank.boilerplate {
                let ns = s as NSString
                s = re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
            words[id] = s.split(separator: " ").map(String.init)
        }
        let normed = words.mapValues { $0.map(Bank.norm) }
        let key: [Int: String] = Dictionary(uniqueKeysWithValues: ids.map { id in
            (id, (byId[id]?.correct ?? []).map { Bank.norm($0.text) }.joined(separator: "|"))
        })
        var out: [Int: String] = [:]
        for id in ids {
            let w = words[id]!, nw = normed[id]!
            // Mark every word inside a run of 4+ words that another listed question also contains.
            var mark = Array(repeating: false, count: nw.count)
            // Only distinguish from questions with a different answer (duplicates need no telling apart).
            for other in ids where other != id && key[other] != key[id] {
                let o = normed[other]!
                var prev = Array(repeating: 0, count: o.count + 1)
                for i in 0..<nw.count {
                    var row = Array(repeating: 0, count: o.count + 1)
                    for j in 0..<o.count where !nw[i].isEmpty && nw[i] == o[j] {
                        row[j + 1] = prev[j] + 1
                        if row[j + 1] >= 4 { for k in (i - row[j + 1] + 1)...i { mark[k] = true } }
                    }
                    prev = row
                }
            }
            var parts: [String] = []
            for (k, word) in w.enumerated() {
                if !mark[k] { parts.append(word) } else if parts.last != "…" { parts.append("…") }
            }
            var text = parts.joined(separator: " ")
            if !zip(w, mark).contains(where: { !$1 && $0.contains(where: { $0.isLetter || $0.isNumber }) }),
               let q = byId[id] {   // nothing distinct: show the whole question
                text = q.stem
            }
            out[id] = text
        }
        return out
    }
}
