import Foundation

/// Shared test helper that merges all native Xcode String Catalogs under
/// `WeavePivot/Resources/*.xcstrings` (`Localizable`, `Settings`, `Plugins`, `Toolbox`, `Gallery`).
enum TestResourceCatalogLoader {
    static func loadAllStrings(repoRoot: URL) throws -> (merged: [String: [String: Any]], duplicates: [(key: String, firstFile: String, secondFile: String)]) {
        let resDir = repoRoot.appendingPathComponent("WeavePivot/Resources", isDirectory: true)
        let urls = try FileManager.default
            .contentsOfDirectory(at: resDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "xcstrings" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        var merged: [String: [String: Any]] = [:]
        var owners: [String: String] = [:]
        var duplicates: [(String, String, String)] = []

        for url in urls {
            let data = try Data(contentsOf: url)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let strings = root["strings"] as? [String: [String: Any]] else {
                continue
            }
            for (key, entry) in strings {
                if let existing = owners[key] {
                    duplicates.append((key, existing, url.lastPathComponent))
                } else {
                    owners[key] = url.lastPathComponent
                    merged[key] = entry
                }
            }
        }
        return (merged, duplicates)
    }

    static func loadLanguageTable(_ language: String = "zh-Hans", repoRoot: URL) throws -> [String: String] {
        let (merged, _) = try loadAllStrings(repoRoot: repoRoot)
        var table: [String: String] = [:]
        table.reserveCapacity(merged.count)
        for (key, entry) in merged {
            if let locs = entry["localizations"] as? [String: Any],
               let lang = locs[language] as? [String: Any],
               let unit = lang["stringUnit"] as? [String: Any],
               let value = unit["value"] as? String {
                table[key] = value
            }
        }
        return table
    }
}
