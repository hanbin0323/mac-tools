import AppKit
import MailKit

/// 扩展入口。Info.plist 里的 NSExtensionPrincipalClass 指向这个类。
final class MailExtension: NSObject, MEExtension {
    func handlerForMessageSecurity() -> MEMessageSecurityHandler {
        SecurityHandler.shared
    }
}

/// Mail 把这类扩展当作“解密器”：显示每封邮件前，先把原文交给扩展，
/// 扩展可以返回一份“解码后”的邮件来代替显示。这里借这个接口把译文写进正文。
final class SecurityHandler: NSObject, MEMessageSecurityHandler {
    static let shared = SecurityHandler()

    private override init() {
        super.init()
        Engine.shared.reloadHook = {
            MEExtensionManager.reloadVisibleMessages { error in
                if let error { Log.write("reload visible messages failed: \(error.localizedDescription)") }
            }
        }
        Log.write("extension started")
    }

    // MARK: 解码（显示邮件时调用）

    nonisolated func decodedMessage(forMessageData data: Data) -> MEDecodedMessage? {
        // 系统翻译要用主线程。如果 Mail 是在主线程上调用的，就不能在这里等，
        // 先返回“正在翻译”，译完后由引擎让 Mail 刷新。
        let result = Engine.shared.process(data, wait: Thread.isMainThread ? 0 : nil)
        guard result.data != nil || result.banner != nil else { return nil }
        let info = MEMessageSecurityInformation(signers: [], isEncrypted: false, signingError: nil, encryptionError: nil)
        // 只做了深色处理、没有翻译的邮件不显示横幅。
        let banner = result.banner.map {
            MEDecodedMessageBanner(title: $0, primaryActionTitle: result.action, dismissable: true)
        }
        let context = try? JSONEncoder().encode(result.context)
        return MEDecodedMessage(data: result.data ?? data, securityInformation: info, context: context, banner: banner)
    }

    // MARK: 横幅按钮

    func primaryActionClicked(forMessageContext context: Data, completionHandler: @escaping (MEExtensionViewController?) -> Void) {
        let ctx = (try? JSONDecoder().decode([String: String].self, from: context)) ?? [:]
        let state = ctx["s"] ?? "done"
        Log.write("banner button clicked (state=\(state))")
        switch state {
        case "offer":
            if let h = ctx["h"] { Engine.shared.request(fingerprint: h) }
            Engine.shared.requestReload("user asked to translate")
            completionHandler(nil)
        case "error":
            if let k = ctx["k"] { Engine.shared.retry(key: k) }
            Engine.shared.requestReload("user asked to retry")
            completionHandler(nil)
        default:
            completionHandler(PanelViewController(key: ctx["k"]))
        }
    }

    func extensionViewController(signers messageSigners: [MEMessageSigner]) -> MEExtensionViewController? { nil }

    func extensionViewController(messageContext context: Data) -> MEExtensionViewController? { nil }

    // MARK: 编码（发信时调用）——这个扩展不签名也不加密，原样放行

    func getEncodingStatus(for message: MEMessage, composeContext: MEComposeContext,
                           completionHandler: @escaping (MEOutgoingMessageEncodingStatus) -> Void) {
        completionHandler(MEOutgoingMessageEncodingStatus(
            canSign: false, canEncrypt: false, securityError: nil, addressesFailingEncryption: []))
    }

    func encode(_ message: MEMessage, composeContext: MEComposeContext,
                completionHandler: @escaping (MEMessageEncodingResult) -> Void) {
        completionHandler(MEMessageEncodingResult(encodedMessage: nil, signingError: nil, encryptionError: nil))
    }
}

/// 点横幅上的“设置”弹出的小面板。
final class PanelViewController: MEExtensionViewController {
    private let key: String?
    private var cfg = ConfigStore.load()

    private let modeControl = NSSegmentedControl(labels: ["双语对照", "仅译文", "关闭"], trackingMode: .selectOne, target: nil, action: nil)
    private let styleControl = NSSegmentedControl(labels: ["色条", "浅底", "无装饰"], trackingMode: .selectOne, target: nil, action: nil)
    private let darkControl = NSSegmentedControl(labels: ["跟随系统", "始终", "关闭"], trackingMode: .selectOne, target: nil, action: nil)
    private static let modes = ["bilingual", "replace", "off"]
    private static let styles = ["sidebar", "highlight", "plain"]
    private static let darkModes = ["auto", "on", "off"]

    init(key: String?) {
        self.key = key
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        for ctrl in [modeControl, styleControl, darkControl] {
            ctrl.segmentDistribution = .fillEqually
            ctrl.target = self
            ctrl.action = #selector(changed)
            ctrl.translatesAutoresizingMaskIntoConstraints = false
            ctrl.widthAnchor.constraint(equalToConstant: 246).isActive = true
        }
        modeControl.selectedSegment = Self.modes.firstIndex(of: cfg.mode) ?? 0
        styleControl.selectedSegment = Self.styles.firstIndex(of: cfg.style) ?? 0
        darkControl.selectedSegment = Self.darkModes.firstIndex(of: cfg.darkMode) ?? 0
        styleControl.isEnabled = cfg.mode == "bilingual"

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false

        let retranslate = NSButton(title: "重新翻译这封邮件", target: self, action: #selector(retranslateTapped))
        let openApp = NSButton(title: "更多设置…", target: self, action: #selector(openAppTapped))
        let hint = NSTextField(wrappingLabelWithString: "关闭后，到“邮件翻译”App 里可以重新打开。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        func row(_ title: String, _ control: NSView) -> NSStackView {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(equalToConstant: 36).isActive = true
            let r = NSStackView(views: [label, control])
            r.alignment = .centerY
            r.spacing = 10
            return r
        }
        let buttons = NSStackView(views: [retranslate, openApp])
        buttons.spacing = 8

        let stack = NSStackView(views: [
            row("显示", modeControl),
            row("样式", styleControl),
            row("深色", darkControl),
            divider,
            buttons,
            hint,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 326, height: 226))
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 292),
        ])
        view = root
        preferredContentSize = NSSize(width: 326, height: 226)
    }

    @objc private func changed() {
        cfg = ConfigStore.load()
        cfg.mode = Self.modes[max(0, modeControl.selectedSegment)]
        cfg.style = Self.styles[max(0, styleControl.selectedSegment)]
        cfg.darkMode = Self.darkModes[max(0, darkControl.selectedSegment)]
        styleControl.isEnabled = cfg.mode == "bilingual"
        ConfigStore.save(cfg)
        Engine.shared.requestReload("settings changed in panel")
    }

    @objc private func retranslateTapped() {
        if let key { Engine.shared.forget(key: key) }
        Engine.shared.requestReload("user asked to retranslate")
    }

    @objc private func openAppTapped() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Paths.appBundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
