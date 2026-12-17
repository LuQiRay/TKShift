import SwiftUI

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        NavigationStack {
            List {
                Section("1 · 连接") {
                    HStack {
                        Text(model.connected ? "VoiceShortcuts.xpc 已连接" : "未连接")
                            .foregroundStyle(model.connected ? Color.green : Color.secondary)
                        Spacer()
                        Button("连接") { model.connect() }
                            .disabled(model.busy)
                    }
                }

                Section("2 · 目标容器") {
                    TextField("Bundle ID", text: $model.bundleID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("定位 TikTok 容器") { model.findContainer() }
                        .disabled(model.busy)
                    if !model.containerPath.isEmpty {
                        Text(model.containerPath)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }

                Section("3 · Profile") {
                    Picker("伪装地区", selection: $model.profileIndex) {
                        ForEach(model.profiles.indices, id: \.self) { i in
                            Text("\(model.profiles[i].region) · \(model.profiles[i].sim.carrierName)").tag(i)
                        }
                    }
                    Text("MCC \(model.profile.sim.mobileCountryCode) / MNC \(model.profile.sim.mobileNetworkCode) / ISO \(model.profile.sim.isoCountryCode) / \(model.profile.locale) / \(model.profile.timeZone)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Section("4 · 操作") {
                    Button("扫描容器中的 region / SIM / locale 键") { model.scan() }
                        .disabled(model.busy || model.containerPath.isEmpty)
                    Button("应用 Patch（快照 + 写回 + 校验）") { model.applyPatch() }
                        .disabled(model.busy || model.containerPath.isEmpty)
                    Button(model.locked ? "解除只读锁定" : "锁定为只读（防 TikTok 覆盖）") { model.toggleLock() }
                        .disabled(model.busy || model.containerPath.isEmpty)
                    Button("回滚到最近快照", role: .destructive) { model.rollback() }
                        .disabled(model.busy || model.containerPath.isEmpty)
                    Button("生成脱敏 JSON 诊断报告") { model.exportDiagnostics() }
                        .disabled(model.busy || model.containerPath.isEmpty)
                    if let report = model.exportedReport {
                        ShareLink(item: report) {
                            Label("分享 / 存储诊断报告", systemImage: "square.and.arrow.up")
                        }
                    }
                    if let error = model.exportError {
                        Text("导出失败：\(error)").font(.caption).foregroundStyle(.red)
                    }
                    Text(model.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("命中键") {
                    if model.hits.isEmpty {
                        Text("暂无").foregroundStyle(.secondary)
                    } else {
                        ForEach(model.hits) { hit in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hit.key)
                                    .font(.system(.caption, design: .monospaced))
                                Text("\(hit.value)  →  \(hit.kind.rawValue)\(hit.patchable ? "" : "（仅提示）")")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(hit.rel)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                Section("日志") {
                    Text(model.log.suffix(120).joined(separator: "\n"))
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .navigationTitle("TKShift")
        }
    }
}
