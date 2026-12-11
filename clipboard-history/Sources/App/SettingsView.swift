import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var model: AppModel

    private var statusBadge: (text: String, color: Color) {
        if model.paused { return ("已暂停", .orange) }
        if !model.hotKeyOK { return ("快捷键冲突", .orange) }
        return ("监听中 · \(model.prefs.hotKey.display)", .green)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("剪贴板历史")
                                .font(.title3.weight(.semibold))
                            StatusPill(text: statusBadge.text, color: statusBadge.color)
                        }
                        Text("常驻菜单栏，随时呼出拷贝过的文字、图片和文件，本地保存不联网。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("打开面板") { model.panel.show() }
                        .controlSize(.small)
                }
                .padding(.vertical, 2)
            } footer: {
                Text("面板内支持直接打字搜索、↑↓ 选择、回车粘贴、⌘1–⌘9 直达、⌘P 固定、⌘⌫ 删除、Esc 关闭。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("打开历史面板") {
                    HStack(spacing: 8) {
                        Button(model.recording ? "请按下新的快捷键…（Esc 取消）" : model.prefs.hotKey.display) {
                            model.recording ? model.stopRecording() : model.startRecording()
                        }
                        .font(.body.monospaced())
                        if model.prefs.hotKey != .default && !model.recording {
                            Button("恢复默认") { model.prefs.hotKey = .default }
                        }
                    }
                }
                if !model.hotKeyOK && !model.recording {
                    Label("这个快捷键被系统或别的 app 占用了，请换一个。", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("快捷键")
            } footer: {
                Text("点一下按钮后按下组合键（需带 ⌘、⌃ 或 ⌥）。默认的 ⌥⌘C 若与浏览器或访达里的快捷键冲突，可在上方随时更换。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                if model.trusted {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("已开启：选中一条后会直接粘贴到你刚才在用的 app 里。")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                            Text("未开启：选中一条会放进剪贴板，需要再按一次 ⌘V。")
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("1. 点下方按钮打开“隐私与安全性 → 辅助功能”。")
                            Text("2. 找到“剪贴板历史”并打开开关（列表里没有时点“+”从“应用程序”选择）。")
                            Text("3. 回到这里，状态会自动变为“已开启”。")
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        Button("打开系统设置…") { Paster.requestAccess() }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("自动粘贴")
            } footer: {
                Text("这个权限只用来替你按一下 ⌘V，以及把历史面板放到输入光标旁边。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("最多保留", selection: $model.prefs.maxItems) {
                    ForEach(Array(Set([50, 100, 200, 500, 1000, model.prefs.maxItems])).sorted(), id: \.self) { n in
                        Text("\(n) 条").tag(n)
                    }
                }
                LabeledContent("当前已记录") {
                    Text("\(model.count) 条（其中固定 \(model.pinnedCount) 条）")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Toggle("暂停记录", isOn: $model.paused)
                LabeledContent("清理数据") {
                    HStack(spacing: 8) {
                        Button("清空历史…") { model.confirmClear(includePinned: false) }
                        Button("连固定的一起清空…") { model.confirmClear(includePinned: true) }
                    }
                }
            } header: {
                Text("历史")
            } footer: {
                Text("固定的条目不占名额，也不会被自动清掉；超出上限时最旧的记录会被删除。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                if model.prefs.excluded.isEmpty {
                    Text("尚未添加排除的 App")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.prefs.excluded) { app in
                    HStack(spacing: 10) {
                        ExcludedAppIcon(bundleID: app.bundleID)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                            Text(app.bundleID)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            model.prefs.excluded.removeAll { $0.bundleID == app.bundleID }
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("重新开始记录这个 app")
                    }
                }
                HStack {
                    Spacer()
                    Button("添加 App…") { model.addExcludedApp() }
                }
            } header: {
                Text("不记录这些 App 里拷贝的内容")
            } footer: {
                Text("判断依据是拷贝时哪个 app 位于最前面。另外，密码管理器标记为“隐藏”或“临时”的内容无论来自哪个 app 都不会记录。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("登录时自动启动", isOn: Binding(get: { model.loginItem }, set: { model.setLoginItem($0) }))
                if let e = model.loginError {
                    Text(e).font(.footnote).foregroundStyle(.orange)
                }
                LabeledContent("数据位置") {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([Paths.dataDir]) }
                }
            } header: {
                Text("通用")
            } footer: {
                Text("所有记录只保存在这台电脑的本地目录，不联网，权限仅限本人可读。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
    }
}

private struct ExcludedAppIcon: View {
    let bundleID: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
    }
}
