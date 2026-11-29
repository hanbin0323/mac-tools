import SwiftUI
import FinderSync
import UniformTypeIdentifiers

@main
struct FinderPlusApp: App {
    var body: some Scene {
        WindowGroup("访达增强") {
            SettingsView()
                .frame(minWidth: 520, idealWidth: 560, minHeight: 560, idealHeight: 640)
        }
        .windowResizability(.contentMinSize)
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var cfg: Config {
        didSet { if cfg != oldValue { ConfigStore.save(cfg) } }
    }
    @Published var enabled = false
    @Published var templateNames: [String] = []

    init() {
        Paths.ensure()
        cfg = ConfigStore.load()
        if !FileManager.default.fileExists(atPath: Paths.config.path) { ConfigStore.save(cfg) }
        refresh()
    }

    func refresh() {
        enabled = FIFinderSyncController.isExtensionEnabled
        templateNames = Actions.templates().map(\.lastPathComponent)
    }

    /// 让用户选一个 app，返回它的路径。
    func pickApp() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

struct SettingsView: View {
    @StateObject private var model = SettingsModel()

    var body: some View {
        Form {
            Section("访达扩展") {
                HStack {
                    Image(systemName: model.enabled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(model.enabled ? .green : .orange)
                    Text(model.enabled ? "已启用" : "还没启用：在系统设置里打开“访达增强”")
                    Spacer()
                    Button("打开系统设置") { FIFinderSyncController.showExtensionManagementInterface() }
                }
                Text("启用后，在访达里右键文件或文件夹空白处就能看到下面这些命令。想在工具栏上也有一个按钮：访达 → 显示 → 自定工具栏，把“访达增强”拖上去。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("右键菜单里显示") {
                Toggle("新建文件", isOn: $model.cfg.showNewFile)
                Toggle("在这里打开终端", isOn: $model.cfg.showTerminal)
                Toggle("用…打开", isOn: $model.cfg.showOpenWith)
                Toggle("拷贝路径", isOn: $model.cfg.showCopyPath)
                Toggle("剪切 / 粘贴到这里", isOn: $model.cfg.showCutPaste)
                Toggle("图片（转格式、缩小、多倍图、icns、拷贝尺寸和 Base64）", isOn: $model.cfg.showImageTools)
                Toggle("发送到 Sooty", isOn: $model.cfg.showSooty)
            }

            Section("新建文件的模板") {
                if model.templateNames.isEmpty {
                    Text("模板文件夹是空的").foregroundStyle(.secondary)
                } else {
                    Text(model.templateNames.joined(separator: "、"))
                }
                HStack {
                    Text("往模板文件夹里放什么文件，菜单里就有什么。")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("打开模板文件夹") { NSWorkspace.shared.open(Paths.templates) }
                }
            }

            Section("终端") {
                HStack {
                    AppLabel(path: model.cfg.terminal)
                    Spacer()
                    Button("更换…") { if let p = model.pickApp() { model.cfg.terminal = p } }
                }
            }

            Section("“用…打开”里的 app") {
                ForEach(model.cfg.editors, id: \.self) { path in
                    HStack {
                        AppLabel(path: path)
                        Spacer()
                        Button {
                            model.cfg.editors.removeAll { $0 == path }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Button("添加 app…") {
                    if let p = model.pickApp(), !model.cfg.editors.contains(p) { model.cfg.editors.append(p) }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
    }
}

struct AppLabel: View {
    let path: String

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable().frame(width: 20, height: 20)
            Text(FileManager.default.displayName(atPath: path))
            if !FileManager.default.fileExists(atPath: path) {
                Text("（找不到）").foregroundStyle(.secondary)
            }
        }
    }
}
