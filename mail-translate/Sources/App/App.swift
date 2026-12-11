import SwiftUI
import MailKit
import Translation

@main
struct MailTranslatorApp: App {
    var body: some Scene {
        WindowGroup("邮件翻译") {
            SettingsView()
                .frame(minWidth: 560, idealWidth: 580, minHeight: 660, idealHeight: 780)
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
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("邮件翻译")
                                .font(.title3.weight(.semibold))
                            StatusPill(text: model.extensionEnabled ? "已在 Mail 启用" : "待启用扩展",
                                       color: model.extensionEnabled ? .green : .orange)
                        }
                        Text("调用 macOS 本地翻译在邮件正文内双语对照，并支持 HTML 邮件深色模式。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("打开 Mail") { openMail() }
                        .controlSize(.small)
                }
                .padding(.vertical, 2)

                if !model.extensionEnabled {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(model.extensionState)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("重新检查") { model.refreshExtensionState() }
                            .controlSize(.small)
                    }
                }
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

            Section {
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
                LabeledContent("连通测试") {
                    Button(model.testing ? "测试中…" : "测试翻译") { model.runTest() }
                        .disabled(model.testing)
                }
                if !model.testResult.isEmpty {
                    Text(model.testResult)
                        .font(.callout)
                        .foregroundStyle(model.testResult.hasPrefix("✓") ? Color.primary : Color.orange)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("语言包")
            } footer: {
                Text("使用系统自带的本地翻译，全部在本机完成，邮件内容不会发到网上。每种来信语言只需下载一次语言包。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("邮件正文", selection: $model.cfg.darkMode) {
                    Text("跟随系统外观").tag("auto")
                    Text("始终深色").tag("on")
                    Text("关闭").tag("off")
                }
                if model.cfg.darkMode != "off" {
                    ColorPicker("深色底色", selection: darkBackgroundBinding, supportsOpacity: false)
                }
            } header: {
                Text("深色模式")
            } footer: {
                Text("把邮件里写死的白底黑字换成深色配色，图片保持原样；对所有 HTML 邮件生效，不仅限于翻译过的邮件。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("译文外观") {
                TranslationPreviewCard(cfg: model.cfg)
                    .padding(.vertical, 2)
                Picker("样式", selection: $model.cfg.style) {
                    Text("左侧色条").tag("sidebar")
                    Text("浅色底").tag("highlight")
                    Text("无装饰").tag("plain")
                }
                ColorPicker("强调色", selection: accentBinding, supportsOpacity: false)
                LabeledContent("译文字号") {
                    HStack(spacing: 8) {
                        Text("\(model.cfg.fontScale)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                        Stepper("", value: $model.cfg.fontScale, in: 70...150, step: 5)
                            .labelsHidden()
                    }
                }
                LabeledContent("不透明度") {
                    HStack(spacing: 8) {
                        Text("\(model.cfg.opacity)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                        Stepper("", value: $model.cfg.opacity, in: 40...100, step: 10)
                            .labelsHidden()
                    }
                }
            }

            Section {
                Toggle("翻译完成后自动刷新 Mail", isOn: $model.cfg.autoReload)
                LabeledContent("首屏等待") {
                    HStack(spacing: 10) {
                        Slider(value: $model.cfg.firstPaintSeconds, in: 0...8, step: 0.5)
                            .frame(width: 140)
                        Text(String(format: "%.1f 秒", model.cfg.firstPaintSeconds))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                LabeledContent("译文缓存") {
                    HStack(spacing: 8) {
                        Text(model.cacheInfo)
                            .foregroundStyle(.secondary)
                        Button("清空缓存") {
                            Engine.clearCache()
                            model.cfg.cacheEpoch += 1
                            model.refreshCacheInfo()
                        }
                        Button("查看日志") { NSWorkspace.shared.open(Paths.log) }
                    }
                }
            } header: {
                Text("其他")
            } footer: {
                Text("打开长邮件时最多等待“首屏等待”时长即先展示已译段落，剩余段落译完后自动刷新补齐。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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

/// 实时预览邮件正文的双语对照与深色底色效果。
private struct TranslationPreviewCard: View {
    let cfg: Config
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool {
        cfg.darkMode == "on" || (cfg.darkMode == "auto" && colorScheme == .dark)
    }
    private var accent: Color { Color(hex: cfg.accentColor) }
    private var cardBg: Color { isDark ? Color(hex: cfg.darkBackground) : Color.white }
    private var primaryText: Color { isDark ? Color(white: 0.88) : Color(white: 0.13) }
    private var secondaryText: Color { isDark ? Color(white: 0.58) : Color(white: 0.48) }
    private var borderColor: Color { isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Apple Developer")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(primaryText)
                Text("· 刚刚")
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryText)
                Spacer()
                Text(isDark ? "深色预览" : "实时预览")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(primaryText.opacity(0.08), in: Capsule())
            }

            if cfg.mode != "replace" {
                Text("Your order has shipped and should arrive within three days.")
                    .font(.system(size: 13))
                    .foregroundStyle(primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if cfg.mode != "off" {
                translationSample
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var translationSample: some View {
        let translated = Text("您的订单已发货，预计将在三天内送达。")
            .font(.system(size: 13 * CGFloat(cfg.fontScale) / 100))
            .foregroundStyle(primaryText)
            .opacity(Double(cfg.opacity) / 100)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)

        if cfg.mode == "replace" || cfg.style == "plain" {
            translated
        } else if cfg.style == "highlight" {
            translated
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(accent)
                    .frame(width: 3)
                translated
                    .padding(.vertical, 1)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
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
