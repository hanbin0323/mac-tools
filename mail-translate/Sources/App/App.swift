import SwiftUI
import MailKit
import Translation

@main
struct MailTranslatorApp: App {
    var body: some Scene {
        WindowGroup("邮件翻译") {
            SettingsView()
                .frame(minWidth: 560, idealWidth: 600, minHeight: 620, idealHeight: 760)
        }
        .windowResizability(.contentMinSize)
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var cfg: Config {
        didSet {
            guard cfg != oldValue else { return }
            scheduleSave()
        }
    }
    @Published var extensionState = "检查中…"
    @Published var extensionEnabled = false
    @Published var packStatus = ""
    @Published var packReady = false
    @Published var testResult = ""
    @Published var testing = false
    @Published var cacheInfo = ""

    private var saveTask: Task<Void, Never>?

    init() {
        cfg = ConfigStore.load()
        Paths.ensure()
        if !FileManager.default.fileExists(atPath: Paths.config.path) { ConfigStore.save(cfg) }
        refreshExtensionState()
        refreshCacheInfo()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            ConfigStore.save(cfg)
            // 让 Mail 里正在看的邮件按新设置重新显示。
            MEExtensionManager.reloadVisibleMessages { _ in }
        }
    }

    /// 用 pluginkit 查扩展有没有在 Mail 里启用。
    func refreshExtensionState() {
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
            p.arguments = ["-m", "-i", Paths.appBundleID + ".Ext"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = Pipe()
            var out = ""
            if (try? p.run()) != nil {
                p.waitUntilExit()
                out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            }
            let line = out.split(separator: "\n").first.map(String.init) ?? ""
            let enabled = line.hasPrefix("+")
            let text: String
            if line.isEmpty { text = "系统还没登记这个扩展。把 App 放进“应用程序”文件夹后重新打开一次。" }
            else if enabled { text = "已在 Mail 里启用" }
            else { text = "还没启用：Mail → 设置 → 扩展，勾选“邮件翻译”" }
            await MainActor.run {
                self.extensionEnabled = enabled
                self.extensionState = text
            }
        }
    }

    func refreshCacheInfo() {
        let c = Engine.cacheSize()
        cacheInfo = c.files == 0 ? "没有缓存" : "\(c.files) 封邮件，\(ByteCountFormatter.string(fromByteCount: Int64(c.bytes), countStyle: .file))"
    }

    func refreshPackStatus(source: String) {
        let target = cfg.targetLanguage
        Task {
            let status = await LanguageAvailability().status(
                from: Locale.Language(identifier: source), to: Locale.Language(identifier: target))
            let pair = "\(LangNames.chinese(source)) → \(LangNames.chinese(target))"
            switch status {
            case .installed: packStatus = "「\(pair)」语言包已安装"; packReady = true
            case .supported: packStatus = "「\(pair)」语言包还没下载"; packReady = false
            case .unsupported: packStatus = "系统翻译不支持「\(pair)」"; packReady = false
            @unknown default: packStatus = ""; packReady = false
            }
        }
    }

    func runTest() {
        testing = true
        testResult = ""
        let cfg = cfg
        let sample = cfg.targetLanguage.hasPrefix("en")
            ? "您好，您的订单已发货，预计三天内送达。"
            : "Hello! Your order has shipped and should arrive within three days."
        Task {
            let box = ResultBox()
            let errors = await Translator.run(texts: [sample], cfg: cfg) { box.merge($0) }
            let translated = box.value[sample]
            if let translated, !translated.isEmpty {
                testResult = "✓ \(sample)\n→ \(translated)"
            } else {
                testResult = "✗ " + (errors.first ?? "没有拿到译文")
            }
            testing = false
        }
    }
}

final class ResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var dict: [String: String] = [:]
    func merge(_ d: [String: String]) { lock.lock(); dict.merge(d) { _, n in n }; lock.unlock() }
    var value: [String: String] { lock.lock(); defer { lock.unlock() }; return dict }
}

struct SettingsView: View {
    @StateObject private var model = SettingsModel()
    @State private var packSource = "en"
    @State private var downloadConfig: TranslationSession.Configuration?

    var body: some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: model.extensionEnabled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(model.extensionEnabled ? .green : .orange)
                    Text(model.extensionState)
                    Spacer()
                    Button("重新检查") { model.refreshExtensionState() }
                    Button("打开 Mail") { openMail() }
                }
            } header: {
                Text("Mail 扩展")
            }

            Section("翻译") {
                Picker("显示方式", selection: $model.cfg.mode) {
                    Text("双语对照").tag("bilingual")
                    Text("仅译文").tag("replace")
                    Text("关闭").tag("off")
                }
                Picker("什么时候翻译", selection: $model.cfg.trigger) {
                    Text("打开邮件自动翻译").tag("auto")
                    Text("点横幅上的“翻译”才翻译").tag("manual")
                }
                Picker("翻译成", selection: $model.cfg.targetLanguage) {
                    ForEach(LangNames.common, id: \.id) { Text($0.name).tag($0.id) }
                }
            }

            Section("语言包") {
                Picker("来信语言", selection: $packSource) {
                    ForEach(LangNames.common.filter { $0.id != model.cfg.targetLanguage }, id: \.id) {
                        Text($0.name).tag($0.id)
                    }
                }
                HStack {
                    Image(systemName: model.packReady ? "checkmark.circle.fill" : "arrow.down.circle")
                        .foregroundStyle(model.packReady ? .green : .secondary)
                    Text(model.packStatus)
                    Spacer()
                    if !model.packReady {
                        Button("下载语言包") { startDownload() }
                    }
                }
                Text("用的是系统自带的翻译，在本机完成，邮件内容不会发到网上。每种来信语言要先下载一次语言包。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(model.testing ? "测试中…" : "测试翻译") { model.runTest() }
                        .disabled(model.testing)
                    Spacer()
                }
                if !model.testResult.isEmpty {
                    Text(model.testResult).font(.callout).textSelection(.enabled)
                }
            }

            Section("深色模式") {
                Picker("邮件正文", selection: $model.cfg.darkMode) {
                    Text("跟随系统外观").tag("auto")
                    Text("始终深色").tag("on")
                    Text("关闭").tag("off")
                }
                if model.cfg.darkMode != "off" {
                    ColorPicker("底色", selection: darkBackgroundBinding, supportsOpacity: false)
                    Text("把邮件里写死的白底黑字换成深色配色，图片不变。对所有邮件生效，不只是翻译过的。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("译文外观") {
                Picker("样式", selection: $model.cfg.style) {
                    Text("左侧色条").tag("sidebar")
                    Text("浅色底").tag("highlight")
                    Text("无装饰").tag("plain")
                }
                ColorPicker("颜色", selection: accentBinding, supportsOpacity: false)
                Stepper("字号 \(model.cfg.fontScale)%", value: $model.cfg.fontScale, in: 70...150, step: 5)
                Stepper("不透明度 \(model.cfg.opacity)%", value: $model.cfg.opacity, in: 40...100, step: 10)
            }

            Section("其他") {
                Toggle("翻译完成后自动刷新 Mail", isOn: $model.cfg.autoReload)
                HStack {
                    Text("最多等")
                    Slider(value: $model.cfg.firstPaintSeconds, in: 0...8, step: 0.5)
                    Text(String(format: "%.1f 秒就先显示", model.cfg.firstPaintSeconds))
                        .monospacedDigit()
                }
                HStack {
                    Text("译文缓存：\(model.cacheInfo)")
                    Spacer()
                    Button("清空缓存") {
                        Engine.clearCache()
                        model.cfg.cacheEpoch += 1
                        model.refreshCacheInfo()
                    }
                    Button("查看日志") { NSWorkspace.shared.open(Paths.log) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshPackStatus(source: packSource) }
        .onChange(of: packSource) { model.refreshPackStatus(source: packSource) }
        .onChange(of: model.cfg.targetLanguage) {
            if packSource == model.cfg.targetLanguage {
                packSource = LangNames.common.first { $0.id != model.cfg.targetLanguage }?.id ?? "en"
            }
            model.refreshPackStatus(source: packSource)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshExtensionState()
            model.refreshCacheInfo()
        }
        // 系统自带的语言包下载对话框。
        .translationTask(downloadConfig) { session in
            do { try await session.prepareTranslation() } catch {}
            model.refreshPackStatus(source: packSource)
        }
    }

    private var accentBinding: Binding<Color> {
        Binding(
            get: { Color(hex: model.cfg.accentColor) },
            set: { model.cfg.accentColor = $0.hexString }
        )
    }

    private var darkBackgroundBinding: Binding<Color> {
        Binding(
            get: { Color(hex: model.cfg.darkBackground) },
            set: { model.cfg.darkBackground = $0.hexString }
        )
    }

    private func startDownload() {
        let cfg = TranslationSession.Configuration(
            source: Locale.Language(identifier: packSource),
            target: Locale.Language(identifier: model.cfg.targetLanguage))
        if downloadConfig == cfg { downloadConfig?.invalidate() } else { downloadConfig = cfg }
    }

    private func openMail() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let v = UInt32(s, radix: 16) ?? 0x34A77A
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .systemGreen
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}
