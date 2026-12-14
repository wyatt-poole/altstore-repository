import Foundation

// CI check: parse bank.txt with the app's own parser.
let path = CommandLine.arguments[1]
let text = try! String(contentsOfFile: path, encoding: .utf8)
let qs = Bank.parse(text)
let noAnswer = qs.filter { $0.correct.isEmpty }.map { $0.id }
print("parsed \(qs.count) questions; without answer: \(noAnswer)")
if qs.count != 281 || !noAnswer.isEmpty { exit(1) }
