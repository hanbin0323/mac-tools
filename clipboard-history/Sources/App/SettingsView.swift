import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("按 \(model.prefs.hotKey.display) 打开历史面板").font(.headline)
                    Text("打字搜索，↑↓ 选择，回车粘贴，⌘1–⌘9 直接粘贴第几条，⌘P 固定，⌘⌫ 删除，Esc 关闭。菜单栏右上角的剪贴板图标里也能打开。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("快捷键") {
                LabeledContent("打开历史面板") {
                    HStack {
                        Button(model.recording ? "请按下新的快捷键…（Esc 取消）" : model.prefs.hotKey.display) {
                            model.recording ? model.stopRecording() : model.startRecording()
                        }
                        if model.prefs.hotKey != .default && !model.recording {
                            Button("恢复默认") { model.prefs.hotKey = .default }
                        }
                    }
                }
                if !model.hotKeyOK && !model.recording {
                    Label("这个快捷键被系统或别的 app 占用了，请换一个。", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                Text("点一下按钮，然后按下想用的组合键（要带 ⌘、⌃ 或 ⌥）。注意：默认的 ⇧⌘V 在一些 app 里原本是“粘贴并匹配样式”，会被这里接管；介意的话换一个。")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Section("自动粘贴") {
                if model.trusted {
                    Label("已开启：选中一条后会直接粘贴到你刚才在用的 app 里。", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("未开启：现在选中一条只会把它放进剪贴板，你需要自己再按一次 ⌘V。", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("想要选中后直接粘贴，需要你亲自在系统里允许一次：")
                        Text("1. 点下面的按钮，系统会打开“隐私与安全性 → 辅助功能”。")
                        Text("2. 在列表里找到“剪贴板历史”，把开关打开（可能要输密码或按指纹）。")
                        Text("3. 回到这里，状态会自动变成“已开启”。列表里没有的话，点列表下方的“+”，从“应用程序”里选“ClipboardHistory”。")
                    }
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Button("打开系统设置…") { Paster.requestAccess() }
                }
                Text("这个权限只用来替你按一下 ⌘V，以及把面板放到输入光标旁边。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("历史") {
                Picker("最多保留", selection: $model.prefs.maxItems) {
                    ForEach(Array(Set([50, 100, 200, 500, 1000, model.prefs.maxItems])).sorted(), id: \.self) { n in
                        Text("\(n) 条").tag(n)
                    }
                }
                LabeledContent("现在已记录", value: "\(model.count) 条（其中固定 \(model.pinnedCount) 条）")
                Toggle("暂停记录", isOn: $model.paused)
                HStack {
                    Button("清空历史…") { model.confirmClear(includePinned: false) }
                    Button("连固定的一起清空…") { model.confirmClear(includePinned: true) }
                }
                Text("固定的条目不占名额，也不会被自动清掉。超出上限时最旧的会被删除。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section("不记录这些 App 里拷贝的内容") {
                if model.prefs.excluded.isEmpty {
                    Text("（没有）").foregroundStyle(.secondary)
                }
                ForEach(model.prefs.excluded) { app in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(app.name)
                            Text(app.bundleID).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            model.prefs.excluded.removeAll { $0.bundleID == app.bundleID }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("重新开始记录这个 app")
                    }
                }
                Button("添加 App…") { model.addExcludedApp() }
                Text("判断依据是“拷贝时哪个 app 在最前面”。另外，密码管理器标记为“隐藏”或“临时”的内容，不管来自哪个 app 都不会记录。")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Section("通用") {
                Toggle("登录时自动启动", isOn: Binding(get: { model.loginItem }, set: { model.setLoginItem($0) }))
                if let e = model.loginError { Text(e).font(.footnote).foregroundStyle(.orange) }
                LabeledContent("数据位置") {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([Paths.dataDir]) }
                }
                Text("所有记录只保存在这台电脑上，不联网。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
