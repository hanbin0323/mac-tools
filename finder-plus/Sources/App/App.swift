import SwiftUI
import FinderSync
import UniformTypeIdentifiers

@main
struct FinderPlusApp: App {
    @AppStorage("showSootyInSettings") private var showSootyInSettings = false

    var body: some Scene {
        WindowGroup("访达增强") {
            SettingsView()
                .frame(minWidth: 540, idealWidth: 560, minHeight: 600, idealHeight: 680)
        }
        .windowResizability(.contentMinSize)
        .commands {
            if Sooty.installed {
                CommandGroup(after: .toolbar) {
                    Toggle("显示 Sooty 联动项", isOn: $showSootyInSettings)
                        .keyboardShortcut("s", modifiers: [.command, .shift])
                }
            }
        }
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var cfg: Config {
        didSet { if cfg != oldValue { ConfigStore.save(cfg) } }
    }
    @Published var enabled = false
    @Published var templates: [URL] = []

    init() {
        Paths.ensure()
        cfg = ConfigStore.load()
        if !FileManager.default.fileExists(atPath: Paths.config.path) { ConfigStore.save(cfg) }
        refresh()
    }

    func refresh() {
        enabled = FIFinderSyncController.isExtensionEnabled
        templates = Actions.templates()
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
    @AppStorage("showSootyInSettings") private var showSootyInSettings = false

    private var shouldShowSooty: Bool {
        Sooty.installed && (showSootyInSettings || ProcessInfo.processInfo.environment["FP_SHOW_SOOTY"] == "1")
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
                            Text("访达增强")
                                .font(.title3.weight(.semibold))
                            StatusPill(text: model.enabled ? "扩展已启用" : "待启用扩展",
                                       color: model.enabled ? .green : .orange)
                        }
                        Text("为访达右键菜单与工具栏补齐新建文件、打开终端、路径拷贝与图片处理。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button(model.enabled ? "扩展设置…" : "去启用…") {
                        FIFinderSyncController.showExtensionManagementInterface()
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            } footer: {
                Text("启用后，在访达里右键文件或文件夹空白处即可使用下方命令。也可通过「访达 → 显示 → 自定工具栏」把“访达增强”拖到工具栏。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("右键菜单里显示") {
                FeatureToggleRow(icon: "doc.badge.plus", color: .blue,
                                 title: "新建文件", subtitle: "在文件夹空白处按模板快速创建文件并自动选中",
                                 isOn: $model.cfg.showNewFile)
                FeatureToggleRow(icon: "terminal", color: .gray,
                                 title: "在这里打开终端", subtitle: "在当前目录或选中的文件夹打开指定终端",
                                 isOn: $model.cfg.showTerminal)
                FeatureToggleRow(icon: "arrow.up.forward.app", color: .indigo,
                                 title: "用…打开", subtitle: "用下方常用的编辑器或应用快速打开文件与目录",
                                 isOn: $model.cfg.showOpenWith)
                FeatureToggleRow(icon: "doc.on.clipboard", color: .purple,
                                 title: "拷贝路径", subtitle: "支持完整路径、~ 简写路径、文件名与终端转义路径",
                                 isOn: $model.cfg.showCopyPath)
                FeatureToggleRow(icon: "scissors", color: .orange,
                                 title: "剪切 / 粘贴到这里", subtitle: "跨文件夹移动文件，遇到重名自动编号不覆盖",
                                 isOn: $model.cfg.showCutPaste)
                FeatureToggleRow(icon: "photo", color: .teal,
                                 title: "图片处理", subtitle: "转 PNG/JPG/HEIC/AVIF、缩放、导出 @1x/@2x/@3x、生成 icns、拷贝尺寸与 Base64",
                                 isOn: $model.cfg.showImageTools)
                if shouldShowSooty {
                    FeatureToggleRow(icon: "tray.and.arrow.down", color: .mint,
                                     title: "发送到 Sooty", subtitle: "将选中的文件一键导入本地 Sooty 素材库",
                                     isOn: $model.cfg.showSooty)
                }
            }

            Section {
                if model.templates.isEmpty {
                    Text("模板文件夹是空的")
                        .foregroundStyle(.secondary)
                } else {
                    FlowLayout(spacing: 8) {
                        ForEach(model.templates, id: \.self) { url in
                            HStack(spacing: 6) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                Text(url.lastPathComponent)
                                    .font(.callout)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.quaternary.opacity(0.45), in: Capsule())
                        }
                    }
                    .padding(.vertical, 2)
                }
                HStack {
                    Spacer()
                    Button("打开模板文件夹…") { NSWorkspace.shared.open(Paths.templates) }
                }
            } header: {
                Text("新建文件的模板")
            } footer: {
                Text("往模板文件夹里放什么文件，右键「新建文件」菜单里就有什么。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("终端") {
                HStack {
                    AppLabel(path: model.cfg.terminal)
                    Spacer()
                    Button("更换…") { if let p = model.pickApp() { model.cfg.terminal = p } }
                }
            }

            Section("“用…打开”里的 App") {
                if model.cfg.editors.isEmpty {
                    Text("尚未添加常用应用")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.cfg.editors, id: \.self) { path in
                    HStack {
                        AppLabel(path: path)
                        Spacer()
                        Button {
                            model.cfg.editors.removeAll { $0 == path }
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Spacer()
                    Button("添加 App…") {
                        if let p = model.pickApp(), !model.cfg.editors.contains(p) { model.cfg.editors.append(p) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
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

private struct FeatureToggleRow: View {
    let icon: String
    let color: Color
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Toggle("", isOn: $isOn)
                .labelsHidden()
        }
        .padding(.vertical, 1)
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            usedWidth = max(usedWidth, x + size.width)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}

struct AppLabel: View {
    let path: String

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable().frame(width: 22, height: 22)
            Text(FileManager.default.displayName(atPath: path))
            if !FileManager.default.fileExists(atPath: path) {
                Text("（找不到）").foregroundStyle(.secondary)
            }
        }
    }
}
