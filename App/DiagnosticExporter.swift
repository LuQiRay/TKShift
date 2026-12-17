import Foundation

/// Exports metadata and matched key names only; never exports raw cached values,
/// authentication credentials, database contents or absolute sandbox paths.
enum DiagnosticExporter {
    struct Summary {
        let bundleID: String
        let scannedFiles: Int
        let hits: [ScanHit]
        let notes: [String]
        let containerFound: Bool
    }

    static func export(_ info: Summary) throws -> URL {
        let iso = ISO8601DateFormatter().string(from: Date())
        let name = "TKShift-diagnostic-\(iso.replacingOccurrences(of: ":", with: "-")).json"
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let records: [[String: Any]] = info.hits.map { hit in
            [
                "file": sanitizePath(hit.rel),
                "key": redactKey(hit.key),
                "kind": hit.kind.rawValue,
                "format": hit.container.rawValue,
                "patchableByScanner": hit.patchable,
                "value": "[REDACTED]",
                "table": hit.table.map(redactKey) ?? "",
                "valueColumn": hit.valueColumn.map(redactKey) ?? ""
            ]
        }
        let byFormat = Dictionary(grouping: info.hits, by: { $0.container.rawValue })
            .mapValues { $0.count }
        let byKind = Dictionary(grouping: info.hits, by: { $0.kind.rawValue })
            .mapValues { $0.count }
        let object: [String: Any] = [
            "schemaVersion": 1,
            "generatedAt": iso,
            "app": "TKShift",
            "bundleID": info.bundleID,
            "containerFound": info.containerFound,
            "scannedFiles": info.scannedFiles,
            "hitCount": info.hits.count,
            "hitCountByFormat": byFormat,
            "hitCountByKind": byKind,
            "hits": records,
            "notes": info.notes.map(redactNote),
            "privacy": "Values and absolute paths are omitted. Review before sharing.",
            "limitations": [
                "Scanner hits are heuristics, not proof of client or server region enforcement.",
                "Unmatched files, oversized files and unsupported formats are not represented.",
                "No cached file content, token, cookie, device identifier or credential is exported."
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: target, options: .atomic)
        return target
    }

    private static func sanitizePath(_ path: String) -> String {
        // Only allow relative paths below the four known scanner roots.
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        guard !normalized.hasPrefix("/"), !normalized.split(separator: "/").contains(".."),
              ["Library/Preferences/", "Library/Application Support/",
               "Library/Caches/", "Documents/"].contains(where: normalized.hasPrefix) else {
            return "[PATH REDACTED]"
        }
        return normalized.split(separator: "/").map { redactKey(String($0)) }.joined(separator: "/")
    }

    private static func redactKey(_ key: String) -> String {
        let lower = key.lowercased()
        let sensitive = ["token", "cookie", "session", "secret", "password", "passwd",
                         "auth", "deviceid", "device_id", "installid", "install_id",
                         "imsi", "iccid", "email", "phone", "user_id", "userid",
                         "accesskey", "apikey", "api_key", "refresh"]
        if sensitive.contains(where: lower.contains) { return "[SENSITIVE KEY]" }
        // Avoid exporting accidentally long user-derived key strings.
        return key.count <= 128 ? key : "[LONG KEY REDACTED]"
    }

    private static func redactNote(_ note: String) -> String {
        // Existing scanner notes contain relative names; notes are not required
        // for diagnosing sensitive content, so export only generic counters.
        if note.contains("失败") { return "File inspection failed (details omitted)" }
        return "Scanner note (details omitted)"
    }
}
