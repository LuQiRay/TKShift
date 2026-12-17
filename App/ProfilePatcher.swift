import Foundation
import CryptoKit
import SQLite3

struct SnapshotFile: Codable {
    let rel: String
    let sha256: String
}

struct SnapshotManifest: Codable {
    let bundleID: String
    let createdAt: Double
    let profileID: String
    let files: [SnapshotFile]
}

struct PatchReport {
    var patchedFiles: [String] = []
    var patchedKeys: Int = 0
    var failures: [String] = []
    var log: [String] = []
}

struct RollbackReport {
    var restored: [String] = []
    var failed: [String] = []
    var log: [String] = []
}

/// 快照 -> 写回 -> 读回校验 -> 只读锁 / 回滚。
/// 快照保存在本 App 的 Documents/snapshots/<bundleID>/<timestamp>/files/ 下。
final class ProfilePatcher {
    private let fs = Hotd0gFS.shared
    private let fm = FileManager.default

    var docsURL: URL {
        return fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var snapshotsRoot: URL {
        return docsURL.appendingPathComponent("snapshots", isDirectory: true)
    }

    static func sha256Hex(_ data: Data) -> String {
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func snapshotDir(bundleID: String, ts: Double) -> URL {
        return snapshotsRoot
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent(String(format: "%.0f", ts), isDirectory: true)
    }

    func latestSnapshot(bundleID: String) -> (ts: Double, manifest: SnapshotManifest)? {
        let base = snapshotsRoot.appendingPathComponent(bundleID, isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: base.path) else { return nil }
        let sorted = names.compactMap { Double($0) }.sorted(by: >)
        for ts in sorted {
            let dir = snapshotDir(bundleID: bundleID, ts: ts)
            if let data = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
               let m = try? JSONDecoder().decode(SnapshotManifest.self, from: data) {
                return (ts, m)
            }
        }
        return nil
    }

    // MARK: - apply

    func apply(container: String, bundleID: String, profile: Profile, hits: [ScanHit]) -> PatchReport {
        var report = PatchReport()
        let ts = Date().timeIntervalSince1970
        let dir = snapshotDir(bundleID: bundleID, ts: ts)
        let filesDir = dir.appendingPathComponent("files", isDirectory: true)

        var byFile: [String: [ScanHit]] = [:]
        for h in hits where h.patchable && h.container != .mmkv {
            byFile[h.rel, default: []].append(h)
        }
        guard !byFile.isEmpty else {
            report.log.append("没有可自动 patch 的命中")
            return report
        }
        try? fm.createDirectory(at: filesDir, withIntermediateDirectories: true)

        var manifestFiles: [SnapshotFile] = []
        for (rel, fileHits) in byFile {
            let full = container + "/" + rel
            guard let original = fs.read(full) else {
                report.failures.append("读取失败: \(rel)")
                continue
            }
            let snapURL = filesDir.appendingPathComponent(rel)
            do {
                try fm.createDirectory(at: snapURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try original.write(to: snapURL, options: .atomic)
            } catch {
                report.failures.append("快照失败: \(rel) \(error.localizedDescription)")
                continue
            }
            manifestFiles.append(SnapshotFile(rel: rel, sha256: Self.sha256Hex(original)))
            fs.makeWritable(full)

            let kind = fileHits[0].container
            var bad: [String] = []
            switch kind {
            case .plist:
                if let newData = Self.patchPlist(data: original, profile: profile, hits: fileHits) {
                    if fs.write(full, data: newData), let check = fs.read(full) {
                        bad = Self.verifyPlist(data: check, hits: fileHits, profile: profile)
                    } else {
                        bad = ["write"]
                    }
                } else {
                    bad = ["build"]
                }
            case .json:
                if let newData = Self.patchJSON(data: original, profile: profile, hits: fileHits) {
                    if fs.write(full, data: newData), let check = fs.read(full) {
                        bad = Self.verifyJSON(data: check, hits: fileHits, profile: profile)
                    } else {
                        bad = ["write"]
                    }
                } else {
                    bad = ["build"]
                }
            case .sqlite:
                if Self.patchSQLite(fullPath: full, profile: profile, hits: fileHits) {
                    bad = Self.verifySQLite(fullPath: full, hits: fileHits, profile: profile)
                } else {
                    bad = ["sqlite"]
                }
            default:
                bad = ["unsupported"]
            }

            if bad.isEmpty {
                report.patchedFiles.append(rel)
                report.patchedKeys += fileHits.count
            } else {
                report.failures.append("\(rel): 校验失败 \(bad.joined(separator: ","))")
            }
        }

        let manifest = SnapshotManifest(bundleID: bundleID, createdAt: ts, profileID: profile.id, files: manifestFiles)
        if let data = try? JSONEncoder().encode(manifest) {
            try? data.write(to: dir.appendingPathComponent("manifest.json"), options: .atomic)
        }
        report.log.append("快照: \(dir.path)")
        return report
    }

    // MARK: - lock / unlock

    func lock(container: String, files: [String]) -> [String] {
        var out: [String] = []
        for rel in files where fs.makeReadOnly(container + "/" + rel) {
            out.append(rel)
        }
        return out
    }

    func unlock(container: String, files: [String]) -> [String] {
        var out: [String] = []
        for rel in files where fs.makeWritable(container + "/" + rel) {
            out.append(rel)
        }
        return out
    }

    // MARK: - rollback

    func rollback(container: String, bundleID: String) -> RollbackReport {
        var report = RollbackReport()
        guard let snap = latestSnapshot(bundleID: bundleID) else {
            report.log.append("没有可用的回滚快照")
            return report
        }
        let dir = snapshotDir(bundleID: bundleID, ts: snap.ts).appendingPathComponent("files", isDirectory: true)
        for f in snap.manifest.files {
            let full = container + "/" + f.rel
            let snapURL = dir.appendingPathComponent(f.rel)
            guard let data = try? Data(contentsOf: snapURL), Self.sha256Hex(data) == f.sha256 else {
                report.failed.append(f.rel)
                continue
            }
            fs.makeWritable(full)
            if fs.write(full, data: data), let check = fs.read(full), Self.sha256Hex(check) == f.sha256 {
                report.restored.append(f.rel)
            } else {
                report.failed.append(f.rel)
            }
        }
        report.log.append("回滚快照 \(String(format: "%.0f", snap.ts))：成功 \(report.restored.count)，失败 \(report.failed.count)")
        return report
    }

    // MARK: - value helpers

    static func value(in root: Any, path: [String]) -> Any? {
        var cur: Any = root
        for key in path {
            if let d = cur as? [String: Any], let next = d[key] {
                cur = next
            } else if let a = cur as? [Any], let idx = Int(key), idx >= 0, idx < a.count {
                cur = a[idx]
            } else {
                return nil
            }
        }
        return cur
    }

    static func actualString(_ v: Any?) -> String? {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }

    // MARK: - plist

    static func patchPlist(data: Data, profile: Profile, hits: [ScanHit]) -> Data? {
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              var root = obj as? [String: Any] else { return nil }
        for h in hits where h.container == .plist {
            let cur = value(in: root, path: h.path)
            let repl = KeyMatcher.replacement(for: h.kind, currentValue: h.value, profile: profile)
            let newVal: Any
            if cur is NSNumber, let n = Int64(repl) {
                newVal = NSNumber(value: n)
            } else {
                newVal = repl
            }
            guard setInDict(&root, path: h.path[...], value: newVal) else { return nil }
        }
        return try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
    }

    static func setInDict(_ dict: inout [String: Any], path: ArraySlice<String>, value: Any) -> Bool {
        guard let first = path.first else { return false }
        if path.count == 1 {
            guard dict[first] != nil else { return false }
            dict[first] = value
            return true
        }
        if var sub = dict[first] as? [String: Any] {
            if setInDict(&sub, path: path.dropFirst(), value: value) {
                dict[first] = sub
                return true
            }
        }
        return false
    }

    static func verifyPlist(data: Data, hits: [ScanHit], profile: Profile) -> [String] {
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else {
            return ["parse"]
        }
        var bad: [String] = []
        for h in hits where h.container == .plist {
            let actual = actualString(value(in: obj, path: h.path))
            let expected = KeyMatcher.replacement(for: h.kind, currentValue: h.value, profile: profile)
            if actual != expected { bad.append(h.key) }
        }
        return bad
    }

    // MARK: - json

    static func patchJSON(data: Data, profile: Profile, hits: [ScanHit]) -> Data? {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []),
              let root0 = obj as? [String: Any] else { return nil }
        var root: Any = root0
        for h in hits where h.container == .json {
            let cur = value(in: root, path: h.path)
            let repl = KeyMatcher.replacement(for: h.kind, currentValue: h.value, profile: profile)
            let newVal: Any
            if cur is NSNumber, let n = Int64(repl) {
                newVal = NSNumber(value: n)
            } else {
                newVal = repl
            }
            guard let updated = setJSON(root, path: h.path[...], value: newVal) else { return nil }
            root = updated
        }
        guard JSONSerialization.isValidJSONObject(root),
              let out = try? JSONSerialization.data(withJSONObject: root, options: []) else { return nil }
        return out
    }

    static func setJSON(_ node: Any, path: ArraySlice<String>, value: Any) -> Any? {
        guard let first = path.first else { return nil }
        if path.count == 1 {
            if var d = node as? [String: Any] {
                guard d[first] != nil else { return nil }
                d[first] = value
                return d
            }
            if var a = node as? [Any], let idx = Int(first), idx >= 0, idx < a.count {
                a[idx] = value
                return a
            }
            return nil
        }
        let rest = path.dropFirst()
        if var d = node as? [String: Any], let child = d[first] {
            if let newChild = setJSON(child, path: rest, value: value) {
                d[first] = newChild
                return d
            }
            return nil
        }
        if var a = node as? [Any], let idx = Int(first), idx >= 0, idx < a.count {
            if let newChild = setJSON(a[idx], path: rest, value: value) {
                a[idx] = newChild
                return a
            }
            return nil
        }
        return nil
    }

    static func verifyJSON(data: Data, hits: [ScanHit], profile: Profile) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []) else { return ["parse"] }
        var bad: [String] = []
        for h in hits where h.container == .json {
            let actual = actualString(value(in: obj, path: h.path))
            let expected = KeyMatcher.replacement(for: h.kind, currentValue: h.value, profile: profile)
            if actual != expected { bad.append(h.key) }
        }
        return bad
    }

    // MARK: - sqlite

    static func patchSQLite(fullPath: String, profile: Profile, hits: [ScanHit]) -> Bool {
        var db: OpaquePointer?
        guard sqlite3_open_v2(fullPath, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            if db != nil { sqlite3_close(db) }
            return false
        }
        defer { sqlite3_close(db) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        var allOK = true
        for h in hits where h.container == .sqlite {
            guard let table = h.table, let rowid = h.rowID, let col = h.valueColumn else {
                allOK = false
                continue
            }
            let repl = KeyMatcher.replacement(for: h.kind, currentValue: h.value, profile: profile)
            let sql = "UPDATE \"\(table)\" SET \"\(col)\" = ? WHERE rowid = ?"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                allOK = false
                continue
            }
            sqlite3_bind_text(stmt, 1, repl, -1, transient)
            sqlite3_bind_int64(stmt, 2, rowid)
            if sqlite3_step(stmt) != SQLITE_DONE { allOK = false }
            sqlite3_finalize(stmt)
        }
        return allOK
    }

    static func verifySQLite(fullPath: String, hits: [ScanHit], profile: Profile) -> [String] {
        var bad: [String] = []
        var db: OpaquePointer?
        guard sqlite3_open_v2(fullPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return ["open"] }
        defer { sqlite3_close(db) }
        for h in hits where h.container == .sqlite {
            guard let table = h.table, let rowid = h.rowID, let col = h.valueColumn else { continue }
            let sql = "SELECT \"\(col)\" FROM \"\(table)\" WHERE rowid = ?"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                bad.append(h.key)
                continue
            }
            sqlite3_bind_int64(stmt, 1, rowid)
            var current: String? = nil
            if sqlite3_step(stmt) == SQLITE_ROW, let c = sqlite3_column_text(stmt, 0) {
                current = String(cString: c)
            }
            sqlite3_finalize(stmt)
            let expected = KeyMatcher.replacement(for: h.kind, currentValue: h.value, profile: profile)
            if current != expected { bad.append(h.key) }
        }
        return bad
    }
}
