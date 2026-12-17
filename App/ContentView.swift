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
                    Text("SIM 读取由系统 CoreTelephony 在运行时返回，容器 Patch 改不到；需用轨道 B（TKShiftHook.dylib，hideSim=true 返回空值）或拔掉 SIM 卡。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Section("4 · 操作") {
                    Button("扫描容器中的 region / SIM / locale 键") { model.scan() }
                        .disabled(model.busy || model.containerPath.isEmpty)
                    Button("应用所选 Patch（已选 \(model.selectedCount) 键）") { model.applyPatch() }
                        .disabled(model.busy || model.containerPath.isEmpty || model.selectedCount == 0)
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

                Section("命中键（逐键勾选，只改勾中的）") {
                    if model.hits.isEmpty {
                        Text("暂无").foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 12) {
                            Button("仅核心键") { model.selectCoreOnly() }
                            Button("全选") { model.selectAllPatchable() }
                            Button("清空") { model.clearSelection() }
                            Spacer()
                            Text("已选 \(model.selectedCount)/\(model.hits.filter { $0.patchable }.count)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        ForEach(model.hits) { hit in
                            Button {
                                model.toggle(hit)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: model.isSelected(hit) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(model.isSelected(hit) ? Color.accentColor : Color.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hit.key)
                                            .font(.system(.caption, design: .monospaced))
                                            .foregroundStyle(.primary)
                                        Text("\(hit.value)  →  \(hit.patchable ? model.previewValue(hit) : "仅提示")  [\(hit.kind.rawValue)]")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Text("\(hit.rel)  \(hit.isCore ? "核心" : "归因/遥测")")
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(hit.patchable == false)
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
