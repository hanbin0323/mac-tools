import AppKit
import SwiftUI
import ServiceManagement
import os

let log = Logger(subsystem: "com.hanbin.ClipboardHistory", category: "app")

/// app 的全部状态：设置、历史、监听、快捷键。
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var prefs: Prefs {
        didSet {
            guard prefs != oldValue else { return }
            PrefsStore.save(prefs, to: Paths.dataDir)
            monitor.prefs = prefs
            store.maxItems = prefs.maxItems
            if prefs.hotKey != oldValue.hotKey, !recording { registerHotKey() }
        }
    }
    @Published var trusted = Paster.trusted
    @Published var hotKeyOK = true
    @Published var recording = false
    @Published var paused = false { didSet { monitor.paused = paused } }
    @Published var count = 0
    @Published var pinnedCount = 0
    @Published var loginItem = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?

    let store: HistoryStore
    let monitor: ClipboardMonitor
    private(set) var panel: PanelController!
    private var timer: Timer?
    private var keyMonitor: Any?
    private var ticks = 0

    private init() {
        Paths.ensure(Paths.dataDir)
        let p = PrefsStore.load(from: Paths.dataDir)
        prefs = p
        store = HistoryStore(dir: Paths.dataDir, maxItems: p.maxItems)
        monitor = ClipboardMonitor(pasteboard: .general, store: store, prefs: p)
    }

    func start() {
        panel = PanelController(store: store) { [weak self] item in self?.use(item) }
        store.onChange = { [weak self] in
            guard let self else { return }
            self.refreshCounts()
            self.panel.storeChanged()
        }
        refreshCounts()
        HotKey.shared.action = { [weak self] in self?.panel.toggle() }
        registerHotKey()
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        log.notice("已启动：历史 \(self.store.items.count, privacy: .public) 条，快捷键 \(self.prefs.hotKey.display, privacy: .public) 登记\(self.hotKeyOK ? "成功" : "失败", privacy: .public)，辅助功能权限 \(self.trusted ? "有" : "无", privacy: .public)，系统对读剪贴板的限制 \(NSPasteboard.general.accessBehavior.rawValue, privacy: .public)（0 默认 1 每次询问 2 允许 3 拒绝）")
    }

    private func refreshCounts() {
        count = store.items.count
        pinnedCount = store.items.filter(\.pinned).count
    }

    private func tick() {
        let front = NSWorkspace.shared.frontmostApplication
        let outcome = monitor.poll(app: front?.bundleIdentifier, appName: front?.localizedName)
        switch outcome {
        case .unchanged: break
        case .stored: log.notice("记录了一条新内容")   // 只记"发生了"，不记内容
        case .skipped(let why): log.notice("跳过一次拷贝：\(String(describing: why), privacy: .public)")
        }
        ticks += 1
        if ticks % 4 == 0 {
            let t = Paster.trusted
            if t != trusted { trusted = t }
        }
    }

    func registerHotKey() {
        hotKeyOK = HotKey.shared.register(prefs.hotKey)
    }

    /// 用一条历史：放回剪贴板，有权限就自动粘贴到刚才的 app，没有就提示手动按 ⌘V。
    func use(_ item: ClipItem) {
        guard Capture.write(item, store: store, to: .general) else {
            Toast.show("这条内容已经失效，无法使用")
            return
        }
        monitor.sync()
        store.touch(item.id)
        if Paster.trusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { Paster.sendPaste() }
            log.notice("已放回剪贴板并自动粘贴")
        } else {
            Toast.show("已拷贝，请按 ⌘V 粘贴")
            log.notice("已放回剪贴板（没有辅助功能权限，未自动粘贴）")
        }
    }

    // MARK: 设置窗口里用到的操作

    func startRecording() {
        guard !recording else { return }
        recording = true
        HotKey.shared.unregister()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode == 53 { self.stopRecording(); return nil }   // Esc 取消
            if let spec = HotKey.spec(from: e) {
                self.prefs.hotKey = spec
                self.stopRecording()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    func stopRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        recording = false
        registerHotKey()
    }

    func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "没设置成功：\(error.localizedDescription)"
        }
        loginItem = SMAppService.mainApp.status == .enabled
    }

    func addExcludedApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "不记录它"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, !prefs.isExcluded(id) else { continue }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            prefs.excluded.append(ExcludedApp(bundleID: id, name: name))
        }
    }

    func confirmClear(includePinned: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = includePinned ? "清空全部历史（包括固定的）？" : "清空历史？"
        a.informativeText = includePinned ? "所有记录都会被删除，无法恢复。" : "固定的条目会保留，其余记录都会被删除，无法恢复。"
        a.addButton(withTitle: "清空")
        a.addButton(withTitle: "取消")
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn { store.clear(includePinned: includePinned) }
    }
}

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let shared = AppDelegate()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private let model = AppModel.shared

    static func main() {
        let app = NSApplication.shared
        app.delegate = shared
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 已经有一个在跑就不重复启动（使用 CH_HOME 独立演示目录时允许并存）
        let customHome = !(ProcessInfo.processInfo.environment["CH_HOME"] ?? "").isEmpty
        if !customHome {
            let me = NSRunningApplication.current
            if let id = Bundle.main.bundleIdentifier,
               NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != me }) {
                NSApp.terminate(nil)
                return
            }
        }
        buildMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "剪贴板历史")
            ?? NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "剪贴板历史")
        image?.isTemplate = true
        statusItem.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        model.start()
        if !model.prefs.welcomed {
            model.prefs.welcomed = true
            showSettings()
        }
        if ProcessInfo.processInfo.environment["CH_SHOW_PANEL"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.model.panel.show()
            }
        }
    }

    /// app 已经在跑时再次打开它（比如在"应用程序"里双击）：显示设置窗口。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    /// 不显示在屏幕上，只为了让设置窗口里的 ⌘W、⌘Q、拷贝粘贴这些快捷键能用。
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出剪贴板历史", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        let winItem = NSMenuItem()
        let win = NSMenu(title: "窗口")
        win.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, state: NSControl.StateValue = .off) {
            let it = NSMenuItem(title: title, action: action, keyEquivalent: "")
            it.target = self
            it.state = state
            menu.addItem(it)
        }
        add("打开剪贴板历史　\(model.prefs.hotKey.display)", #selector(openPanel))
        if !model.hotKeyOK { add("⚠️ 快捷键被占用，请到设置里换一个", #selector(openSettings)) }
        if !model.trusted { add("⚠️ 自动粘贴未开启（点这里查看怎么开）", #selector(openSettings)) }
        menu.addItem(.separator())
        add("已记录 \(model.count) 条", nil)
        add("暂停记录", #selector(togglePause), state: model.paused ? .on : .off)
        add("清空历史…", #selector(clearHistory))
        menu.addItem(.separator())
        add("设置…", #selector(openSettings))
        add("退出", #selector(quit))
    }

    @objc private func openPanel() {
        // 等菜单收起来再显示，否则面板会立刻失去焦点
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.model.panel.show() }
    }
    @objc private func togglePause() { model.paused.toggle() }
    @objc private func clearHistory() { model.confirmClear(includePinned: false) }
    @objc private func openSettings() { showSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "剪贴板历史"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(model: model))
            w.contentMinSize = NSSize(width: 520, height: 500)
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
