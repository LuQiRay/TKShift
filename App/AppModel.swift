import Foundation
import Combine

final class AppModel: ObservableObject {
    @Published var log: [String] = []
    @Published var connected = false
    @Published var bundleID = "com.zhiliaoapp.musically"
    @Published var containerPath = ""
    @Published var profileIndex = 0
    @Published var hits: [ScanHit] = []
    @Published var selectedIDs: Set<UUID> = []
    @Published var summary = "未扫描"
    @Published var busy = false
    @Published var locked = false
    @Published var exportedReport: URL? = nil
    @Published var exportError: String? = nil
    @Published var scannedFiles = 0
    @Published var scanNotes: [String] = []

    let profiles = Profile.all
    private let fs = Hotd0gFS.shared
    private let patcher = ProfilePatcher()
    private var lastHits: [ScanHit] = []
    private var patchedFiles: [String] = []

    var profile: Profile {
        let idx = min(max(profileIndex, 0), profiles.count - 1)
        return profiles[idx]
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func append(_ line: String) {
        let stamp = Self.stampFormatter.string(from: Date())
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.log.append("[\(stamp)] \(line)")
            if self.log.count > 400 {
                self.log.removeFirst(self.log.count - 400)
            }
        }
    }

    func connect() {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let ok = fs.connect { [weak self] line in self?.append(line) }
        connected = ok
        if ok {
            append("已连接 VoiceShortcuts.xpc")
        } else {
            append("连接失败：siriactionsd 拒绝连接，或系统已修复 Hotd0g")
        }
    }

    func findContainer() {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if !fs.isConnected() {
            connected = fs.connect { [weak self] line in self?.append(line) }
        }
        let appRoot = "/private/var/mobile/Containers/Data/Application"
        let grant = fs.reach(appRoot)
        append("reach \(appRoot): ok=\(grant.ok) token=\(grant.tokenClass) writable=\(grant.writable) \(grant.detail)")
        guard grant.ok else {
            append("未能取得容器根访问权")
            return
        }
        let dirs = fs.list(grant.path)
        append("Containers/Data/Application 下共 \(dirs.count) 个目录")
        let needle = "/Library/Preferences/\(bundleID).plist"
        var found: [String] = []
        for d in dirs where d.isDir {
            let candidate = grant.path + "/" + d.name
            if fs.exists(candidate + needle) {
                found.append(candidate)
            }
        }
        if let first = found.first {
            containerPath = first
            lastHits = []
            hits = []
            scannedFiles = 0
            scanNotes = []
            exportedReport = nil
            selectedIDs = []
            summary = "已定位容器"
            append("命中容器: \(first)")
            if found.count > 1 {
                append("另有 \(found.count - 1) 个候选，取第一个")
            }
        } else {
            append("未找到包含 \(needle) 的容器，可尝试其它 bundle id")
        }
    }

    func scan() {
        guard !busy else { return }
        guard !containerPath.isEmpty else {
            append("请先定位容器")
            return
        }
        busy = true
        defer { busy = false }
        let result = KVScanner().scan(container: containerPath)
        lastHits = result.hits
        scannedFiles = result.scannedFiles
        scanNotes = result.notes
        exportedReport = nil
        hits = result.hits.sorted { ($0.rel, $0.key) < ($1.rel, $1.key) }
        selectedIDs = Set(hits.filter { $0.patchable && $0.isCore }.map { $0.id })
        let patchable = hits.filter { $0.patchable }.count
        let core = hits.filter { $0.patchable && $0.isCore }.count
        summary = "扫描 \(result.scannedFiles) 个文件，命中 \(hits.count) 键（可改 \(patchable)，核心 \(core)，默认勾选核心）"
        append(summary)
        for n in result.notes.prefix(10) {
            append("note: \(n)")
        }
    }

    // MARK: - 单键勾选

    func isSelected(_ hit: ScanHit) -> Bool {
        return hit.patchable && selectedIDs.contains(hit.id)
    }

    func toggle(_ hit: ScanHit) {
        guard hit.patchable else { return }
        if selectedIDs.contains(hit.id) {
            selectedIDs.remove(hit.id)
        } else {
            selectedIDs.insert(hit.id)
        }
    }

    func selectCoreOnly() {
        selectedIDs = Set(hits.filter { $0.patchable && $0.isCore }.map { $0.id })
        append("已勾选核心业务键 \(selectedIDs.count) 个")
    }

    func selectAllPatchable() {
        selectedIDs = Set(hits.filter { $0.patchable }.map { $0.id })
        append("已勾选全部可改键 \(selectedIDs.count) 个")
    }

    func clearSelection() {
        selectedIDs = []
        append("已清空勾选")
    }

    var selectedCount: Int {
        return hits.filter { $0.patchable && selectedIDs.contains($0.id) }.count
    }

    func previewValue(_ hit: ScanHit) -> String {
        return KeyMatcher.replacement(for: hit.kind, currentValue: hit.value, profile: profile)
    }

    func applyPatch() {
        guard !busy else { return }
        guard !containerPath.isEmpty else {
            append("请先定位容器")
            return
        }
        guard !hits.isEmpty else {
            append("请先扫描")
            return
        }
        let target = hits.filter { $0.patchable && selectedIDs.contains($0.id) }
        guard !target.isEmpty else {
            append("未勾选任何可改键（在“命中键”里点左侧圆圈单独勾选）")
            return
        }
        busy = true
        defer { busy = false }
        let report = patcher.apply(container: containerPath, bundleID: bundleID, profile: profile, hits: target)
        patchedFiles = report.patchedFiles
        for l in report.log { append(l) }
        append("patch 完成 [\(profile.region)]：所选 \(target.count) 键，文件 \(report.patchedFiles.count)，成功键 \(report.patchedKeys)，失败 \(report.failures.count)")
        for f in report.failures.prefix(10) {
            append("失败: \(f)")
        }
        locked = false
    }

    func toggleLock() {
        guard !busy else { return }
        guard !containerPath.isEmpty, !patchedFiles.isEmpty else {
            append("没有已 patch 的文件")
            return
        }
        busy = true
        defer { busy = false }
        if locked {
            let done = patcher.unlock(container: containerPath, files: patchedFiles)
            append("解锁 \(done.count)/\(patchedFiles.count)")
            locked = false
        } else {
            let done = patcher.lock(container: containerPath, files: patchedFiles)
            append("只读锁定 \(done.count)/\(patchedFiles.count)")
            locked = true
        }
    }

    func rollback() {
        guard !busy else { return }
        guard !containerPath.isEmpty else {
            append("请先定位容器")
            return
        }
        busy = true
        defer { busy = false }
        let r = patcher.rollback(container: containerPath, bundleID: bundleID)
        for l in r.log { append(l) }
        for f in r.failed.prefix(10) {
            append("回滚失败: \(f)")
        }
        if !r.restored.isEmpty {
            append("已回滚 \(r.restored.count) 个文件")
            locked = false
            patchedFiles = []
        }
    }
    /// Only export diagnostic metadata collected during the last scan.
    func exportDiagnostics() {
        guard !busy else { return }
        guard !containerPath.isEmpty else {
            append("请先定位并扫描容器")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let info = DiagnosticExporter.Summary(
                bundleID: bundleID,
                scannedFiles: scannedFiles,
                hits: hits,
                notes: scanNotes,
                containerFound: !containerPath.isEmpty
            )
            exportedReport = try DiagnosticExporter.export(info)
            exportError = nil
            append("诊断报告已生成（只包含脱敏元数据）：\(exportedReport?.lastPathComponent ?? "")")
        } catch {
            exportError = error.localizedDescription
            append("导出失败：\(error.localizedDescription)")
        }
    }

}