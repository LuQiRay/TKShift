import Foundation
import Darwin

struct HDEntry {
    let name: String
    let isDir: Bool
}

struct HDGrant {
    let ok: Bool
    let path: String
    let tokenClass: String
    let writable: Bool
    let detail: String
}

/// Thin Swift wrapper over Hotd0gShim (GPL-3.0, lostfnm/hotd0g).
/// After hd_photos_grant() succeeds the sandbox extension is consumed process-wide,
/// so standard POSIX open/read/write works on the resolved subtree.
final class Hotd0gFS {
    static let shared = Hotd0gFS()

    private var connected = false
    private let lock = NSLock()
    private let chunkSize: UInt64 = 4 * 1024 * 1024

    private init() {}

    @discardableResult
    func connect(logger: @escaping (String) -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if connected { return true }
        hd_set_logger { line in logger(line ?? "") }
        let r = dict(hd_connect())
        let ok = bool(r["ok"])
        connected = ok
        return ok
    }

    func isConnected() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return connected
    }

    private func dict(_ v: Any?) -> [AnyHashable: Any] {
        return (v as? [AnyHashable: Any]) ?? [:]
    }

    private func bool(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        return false
    }

    private func string(_ v: Any?) -> String {
        return (v as? String) ?? ""
    }

    /// PhotosFileProvider traversal grant, path must be under
    /// /private/var/mobile/Containers or /private/var/mobile/Media
    func reach(_ path: String) -> HDGrant {
        if !isConnected() { _ = connect { _ in } }
        let r = dict(hd_photos_grant(path))
        let resolved = string(r["url"])
        let finalPath = resolved.isEmpty ? path : resolved
        let writable = bool(status(finalPath)["writable"])
        let detail = string(r["error"]).isEmpty ? string(r["state"]) : string(r["error"])
        return HDGrant(ok: bool(r["ok"]),
                       path: finalPath,
                       tokenClass: string(r["tokenClass"]).isEmpty ? "none" : string(r["tokenClass"]),
                       writable: writable,
                       detail: detail)
    }

    func status(_ path: String) -> [AnyHashable: Any] {
        return dict(hd_status(path))
    }

    func exists(_ path: String) -> Bool {
        return bool(status(path)["exists"])
    }

    func isDirectory(_ path: String) -> Bool {
        return bool(status(path)["isDir"])
    }

    func size(_ path: String) -> UInt64 {
        if let n = status(path)["size"] as? NSNumber { return n.uint64Value }
        return 0
    }

    func list(_ path: String) -> [HDEntry] {
        let r = dict(hd_list(path))
        let arr = (r["entries"] as? [[AnyHashable: Any]]) ?? []
        var out: [HDEntry] = []
        out.reserveCapacity(arr.count)
        for e in arr {
            let name = string(e["name"])
            if name.isEmpty { continue }
            out.append(HDEntry(name: name, isDir: bool(e["isDir"])))
        }
        return out
    }

    func read(_ path: String) -> Data? {
        var out = Data()
        var offset: UInt64 = 0
        var guardCount = 0
        while guardCount < 256 {
            guardCount += 1
            let r = dict(hd_read(path, offset, chunkSize))
            if !bool(r["ok"]) { break }
            guard let part = r["data"] as? Data else { break }
            out.append(part)
            offset += UInt64(part.count)
            if UInt64(part.count) < chunkSize { break }
        }
        return out.isEmpty ? nil : out
    }

    func write(_ path: String, data: Data) -> Bool {
        let url = URL(fileURLWithPath: path)
        if (try? data.write(to: url, options: .atomic)) != nil { return true }
        let fd = Darwin.open(path, O_WRONLY | O_TRUNC)
        if fd < 0 { return false }
        defer { Darwin.close(fd) }
        let ok = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.baseAddress else { return data.isEmpty }
            var written = 0
            while written < data.count {
                let n = Darwin.write(fd, base.advanced(by: written), data.count - written)
                if n <= 0 { return false }
                written += n
            }
            return true
        }
        return ok
    }

    @discardableResult
    func makeWritable(_ path: String) -> Bool {
        _ = chflags(path, 0)
        return chmod(path, 0o644) == 0
    }

    @discardableResult
    func makeReadOnly(_ path: String) -> Bool {
        let ok = chmod(path, 0o444) == 0
        _ = chflags(path, 0x00000002) // UF_IMMUTABLE, best effort
        return ok
    }
}
