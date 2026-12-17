import Foundation
import SQLite3

enum KVFileKind: String {
    case plist
    case json
    case sqlite
    case mmkv
    case unknown
}

struct ScanHit: Identifiable {
    let id = UUID()
    let rel: String
    let displayName: String
    var key: String
    var value: String
    let kind: KeyKind
    let container: KVFileKind
    let patchable: Bool
    // sqlite 定位信息
    var table: String? = nil
    var rowID: Int64? = nil
    var valueColumn: String? = nil
    // plist / json 路径（嵌套）
    var path: [String] = []

    /// 核心业务键：排除 AppsFlyer 归因缓存与 Heimdallr 遥测快照（仍可手动勾选）
    var isCore: Bool {
        return !(rel.contains("appsflyer-v1/") || rel.contains("apm.Heimdallr."))
    }
}

struct ScanResult {
    var scannedFiles = 0
    var hits: [ScanHit] = []
    var notes: [String] = []
}

/// 只扫描 TikTok 容器里可能存 region / SIM / locale 画像的轻量文件：
/// plist、json、sqlite、mmkv。单文件上限 8MB，文件数上限 1500。
final class KVScanner {
    private let fs = Hotd0gFS.shared
    private let maxDepth = 5
    private let maxFileSize: UInt64 = 8 * 1024 * 1024
    private let maxFiles = 1500
    private let roots = ["Library/Preferences", "Library/Application Support", "Library/Caches", "Documents"]
    private let skipDirNames: Set<String> = ["Snapshots", "SplashBoard", "Saved Application State", "tmp", "com.apple.CacheDelete"]
    private let allowedExts: Set<String> = ["plist", "json", "mmkv", "sqlite", "sqlite3", "db", "sqlitedb"]

    private var fileCount = 0
    private var notes: [String] = []

    func scan(container: String) -> ScanResult {
        var result = ScanResult()
        fileCount = 0
        notes = []
        var seen = Set<String>()
        for root in roots {
            walk(container: container, rel: root, depth: 0, seen: &seen, result: &result)
        }
        result.notes = notes
        return result
    }

    private func walk(container: String, rel: String, depth: Int, seen: inout Set<String>, result: inout ScanResult) {
        if depth > maxDepth || fileCount >= maxFiles { return }
        let entries = fs.list(container + "/" + rel)
        if entries.isEmpty { return }
        for e in entries {
            if fileCount >= maxFiles { return }
            let childRel = rel + "/" + e.name
            if e.isDir {
                if skipDirNames.contains(e.name) { continue }
                if e.name.hasPrefix("com.apple.") { continue }
                walk(container: container, rel: childRel, depth: depth + 1, seen: &seen, result: &result)
                continue
            }
            if seen.contains(childRel) { continue }
            seen.insert(childRel)
            let ext = (e.name as NSString).pathExtension.lowercased()
            if !allowedExts.contains(ext) { continue }
            inspect(container: container, rel: childRel, result: &result)
        }
    }

    private func inspect(container: String, rel: String, result: inout ScanResult) {
        let full = container + "/" + rel
        let size = fs.size(full)
        if size == 0 || size > maxFileSize { return }
        fileCount += 1
        guard let data = fs.read(full) else {
            notes.append("读取失败: \(rel)")
            return
        }
        result.scannedFiles += 1
        let kind = Self.classify(name: rel, data: data)
        switch kind {
        case .plist:
            scanPlist(rel: rel, data: data, result: &result)
        case .json:
            scanJSON(rel: rel, data: data, result: &result)
        case .sqlite:
            scanSQLite(rel: rel, fullPath: full, result: &result)
        case .mmkv:
            scanMMKV(rel: rel, data: data, result: &result)
        case .unknown:
            break
        }
    }

    static func classify(name: String, data: Data) -> KVFileKind {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "plist" { return .plist }
        if data.starts(with: Array("bplist".utf8)) { return .plist }
        if ext == "json" { return .json }
        if ext == "mmkv" { return .mmkv }
        if ext == "sqlite" || ext == "sqlite3" || ext == "db" || ext == "sqlitedb" { return .sqlite }
        if data.starts(with: Array("SQLite format 3".utf8)) { return .sqlite }
        return .unknown
    }

    // MARK: - plist

    private func scanPlist(rel: String, data: Data, result: inout ScanResult) {
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = obj as? [String: Any] else { return }
        walkPlist(dict: root, prefix: [], rel: rel, result: &result)
    }

    private func walkPlist(dict: [String: Any], prefix: [String], rel: String, result: inout ScanResult) {
        for (k, v) in dict {
            if let sub = v as? [String: Any] {
                if prefix.count < 4 {
                    walkPlist(dict: sub, prefix: prefix + [k], rel: rel, result: &result)
                }
                continue
            }
            guard let kind = KeyMatcher.kind(forKey: k, currentValue: v) else { continue }
            guard v is String || v is NSNumber else { continue }
            let fullKey = (prefix + [k]).joined(separator: ".")
            result.hits.append(ScanHit(rel: rel,
                                       displayName: (rel as NSString).lastPathComponent,
                                       key: fullKey,
                                       value: String(describing: v),
                                       kind: kind,
                                       container: .plist,
                                       patchable: true,
                                       path: prefix + [k]))
        }
    }

    // MARK: - json

    private func scanJSON(rel: String, data: Data, result: inout ScanResult) {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []) else { return }
        walkJSON(node: obj, prefix: [], rel: rel, result: &result)
    }

    private func walkJSON(node: Any, prefix: [String], rel: String, result: inout ScanResult) {
        if let d = node as? [String: Any] {
            for (k, v) in d {
                if v is [String: Any] || v is [Any] {
                    if prefix.count < 4 {
                        walkJSON(node: v, prefix: prefix + [k], rel: rel, result: &result)
                    }
                    continue
                }
                guard let kind = KeyMatcher.kind(forKey: k, currentValue: v) else { continue }
                guard v is String || v is NSNumber else { continue }
                let fullKey = (prefix + [k]).joined(separator: ".")
                result.hits.append(ScanHit(rel: rel,
                                           displayName: (rel as NSString).lastPathComponent,
                                           key: fullKey,
                                           value: String(describing: v),
                                           kind: kind,
                                           container: .json,
                                           patchable: true,
                                           path: prefix + [k]))
            }
        } else if let a = node as? [Any] {
            if prefix.count >= 4 { return }
            for (i, v) in a.enumerated() {
                walkJSON(node: v, prefix: prefix + [String(i)], rel: rel, result: &result)
            }
        }
    }

    // MARK: - mmkv (report only)

    private func scanMMKV(rel: String, data: Data, result: inout ScanResult) {
        // MMKV 是变长二进制格式，这里只提示候选键，不自动改写。
        guard let s = String(data: data, encoding: .isoLatin1) else { return }
        let tokens = s.components(separatedBy: CharacterSet.alphanumerics.inverted)
        var seen = Set<String>()
        for t in tokens where t.count >= 4 && t.count <= 64 {
            if seen.contains(t) { continue }
            seen.insert(t)
            guard let kind = KeyMatcher.kind(forKey: t, currentValue: nil) else { continue }
            if kind == .region || kind == .locale || kind == .language || kind == .timeZone { continue }
            result.hits.append(ScanHit(rel: rel,
                                       displayName: (rel as NSString).lastPathComponent,
                                       key: t,
                                       value: "(mmkv)",
                                       kind: kind,
                                       container: .mmkv,
                                       patchable: false))
        }
    }

    // MARK: - sqlite

    private func scanSQLite(rel: String, fullPath: String, result: inout ScanResult) {
        var db: OpaquePointer?
        if sqlite3_open_v2(fullPath, &db, SQLITE_OPEN_READONLY, nil) != SQLITE_OK {
            if db != nil { sqlite3_close(db) }
            notes.append("sqlite 打开失败: \(rel)")
            return
        }
        defer { sqlite3_close(db) }

        let tables = queryStrings(db: db, sql: "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")
        for table in tables {
            let cols = tableColumns(db: db, table: table)
            if cols.count < 2 { continue }
            let names = cols.map { $0.name }
            let lowered = names.map { $0.lowercased() }
            var keyIdx = lowered.firstIndex(where: { $0.contains("key") || $0 == "k" || $0.contains("name") })
            var valIdx = lowered.firstIndex(where: { $0.contains("value") || $0 == "val" || $0 == "v" })
            if keyIdx == nil { keyIdx = 0 }
            if valIdx == nil || valIdx == keyIdx { valIdx = (keyIdx == 0) ? 1 : 0 }
            guard let ki = keyIdx, let vi = valIdx else { continue }

            let sql = "SELECT rowid, \"\(names[ki])\", \"\(names[vi])\" FROM \"\(table)\" LIMIT 5000"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != SQLITE_OK { continue }
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let key = text(stmt, 1), let val = text(stmt, 2) else { continue }
                guard let kind = KeyMatcher.kind(forKey: key, currentValue: val) else { continue }
                let rowid = sqlite3_column_int64(stmt, 0)
                result.hits.append(ScanHit(rel: rel,
                                           displayName: (rel as NSString).lastPathComponent,
                                           key: key,
                                           value: val,
                                           kind: kind,
                                           container: .sqlite,
                                           patchable: true,
                                           table: table,
                                           rowID: rowid,
                                           valueColumn: names[vi]))
            }
            sqlite3_finalize(stmt)
        }
    }

    private func queryStrings(db: OpaquePointer?, sql: String) -> [String] {
        var out: [String] = []
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return out }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let s = text(stmt, 0) { out.append(s) }
        }
        sqlite3_finalize(stmt)
        return out
    }

    private func tableColumns(db: OpaquePointer?, table: String) -> [(name: String, type: String)] {
        var out: [(name: String, type: String)] = []
        var stmt: OpaquePointer?
        let sql = "PRAGMA table_info(\"\(table)\")"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return out }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let n = text(stmt, 1) {
                out.append((name: n, type: text(stmt, 2) ?? ""))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    private func text(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: c)
    }
}
