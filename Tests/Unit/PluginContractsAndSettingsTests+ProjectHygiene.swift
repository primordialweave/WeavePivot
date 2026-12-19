import Foundation
import XCTest

extension PluginContractsAndSettingsTests {
    /// PRJ-03: Enforces domain-oriented Swift filenames and `XCTestCase` class names
    /// (forbidding milestone tokens such as `Phase2`/`Stage3`/`Sprint4`) and ensures
    /// `.gitignore` does not ignore tracked governance files (`AGENTS.md`, `CHANGELOG.md`, `Package.swift`).
    func checkNamingAndGitignoreHygiene(repoRoot: URL) throws -> [String] {
        let fm = FileManager.default
        let milestoneRegex = try NSRegularExpression(
            pattern: "(?:Phase|Stage|Sprint)\\d+",
            options: [.caseInsensitive]
        )
        let testClassRegex = try NSRegularExpression(
            pattern: #"\bclass\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*[^\{]*\bXCTestCase\b"#
        )
        let protectedGovernanceFiles: Set<String> = ["agents.md", "changelog.md", "package.swift"]

        var violations: [String] = []
        let repoPrefix = repoRoot.path + "/"

        for sub in ["WeavePivot", "Tests"] {
            let subURL = repoRoot.appendingPathComponent(sub, isDirectory: true)
            guard let enumerator = fm.enumerator(at: subURL, includingPropertiesForKeys: nil) else {
                continue
            }
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoPrefix, with: "")
                let stem = fileURL.deletingPathExtension().lastPathComponent
                let stemRange = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                if milestoneRegex.firstMatch(in: stem, range: stemRange) != nil {
                    violations.append("[PRJ-03] Milestone-named Swift file (rename by domain): \(relPath)")
                }

                if sub == "Tests", let raw = try? String(contentsOf: fileURL, encoding: .utf8) {
                    let lines = raw.components(separatedBy: .newlines)
                    for (idx, line) in lines.enumerated() {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") {
                            continue
                        }
                        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                        if let match = testClassRegex.firstMatch(in: line, range: nsRange),
                           let classRange = Range(match.range(at: 1), in: line) {
                            let className = String(line[classRange])
                            let classNSRange = NSRange(className.startIndex..<className.endIndex, in: className)
                            if milestoneRegex.firstMatch(in: className, range: classNSRange) != nil {
                                violations.append(
                                    "[PRJ-03] Milestone-named XCTestCase '\(className)': \(relPath):\(idx + 1)"
                                )
                            }
                        }
                    }
                }
            }
        }

        let gitignoreURL = repoRoot.appendingPathComponent(".gitignore")
        if let rawGitignore = try? String(contentsOf: gitignoreURL, encoding: .utf8) {
            let lines = rawGitignore.components(separatedBy: .newlines)
            for (idx, rawLine) in lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("!") {
                    continue
                }
                var normalized = trimmed
                while normalized.hasPrefix("./") {
                    normalized.removeFirst(2)
                }
                while normalized.hasPrefix("/") {
                    normalized.removeFirst()
                }
                while normalized.hasSuffix("/") {
                    normalized.removeLast()
                }
                let lower = normalized.lowercased()
                let basename = lower.split(separator: "/").last.map(String.init) ?? lower
                if protectedGovernanceFiles.contains(lower)
                    || (trimmed.hasPrefix("**/") && protectedGovernanceFiles.contains(basename))
                {
                    violations.append(
                        "[PRJ-03] .gitignore ignores tracked governance file '\(trimmed)': .gitignore:\(idx + 1)"
                    )
                }
            }
        }

        return violations
    }
}
