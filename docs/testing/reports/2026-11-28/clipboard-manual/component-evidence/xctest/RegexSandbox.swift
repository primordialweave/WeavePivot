import Foundation
import WeavePivot
let input = "SECRET-2026"
let plan = #"SECRET-\\d{4}"#
let canonical = #"SECRET-\d{4}"#
let builtins = SensitiveContentFilter(isEnabled: true)
var rows = [[String: Any]]()
for (name, sample) in [("private-key-header", "-----BEGIN RSA PRIVATE KEY-----"), ("plan-synthetic-token", "sk-test_1234567890abcdefghijklmnop"), ("ordinary", "普通测试文本")] {
    rows.append(["label": name, "blocked": builtins.match(in: sample) != nil])
}
for pattern in [plan, canonical] {
    let filter = SensitiveContentFilter(isEnabled: true, customPatterns: [pattern])
    rows.append(["backslashCount": pattern.filter { $0 == "\\" }.count, "testInput": input, "blocked": filter.match(in: input) != nil])
}
print(String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))

