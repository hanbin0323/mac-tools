import AppKit
import FinderSync

/// 访达扩展：往右键菜单和工具栏里加命令。
///
/// 访达会把菜单项拷贝一份再显示，只有标题、图标、tag 和 action 能保留下来，
/// 所以每个菜单项要带的信息都编码在 tag 里：
///   千位以下 = 序号；1000 新建文件 / 2000 用…打开 / 3000 拷贝路径 / 4000 图片；
///   加 10000 表示菜单是在选中的文件上点出来的（否则是在文件夹空白处）。
final class FinderSync: FIFinderSync {
    private static let onItems = 10000

    override init() {
        super.init()
        // 监视整个磁盘，这样任何文件夹里都有菜单。
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
        Paths.ensure()
        Log.write("extension started")
    }

    // MARK: 工具栏按钮

    override var toolbarItemName: String { "访达增强" }
    override var toolbarItemToolTip: String { "新建文件、打开终端、拷贝路径" }
    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "plus.rectangle.on.folder", accessibilityDescription: "访达增强") ?? NSImage()
    }

    // MARK: 菜单

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let cfg = ConfigStore.load()
        let forItems = menuKind == .contextualMenuForItems
        let base = forItems ? Self.onItems : 0
        let menu = NSMenu(title: "")

        func item(_ title: String, _ symbol: String, _ action: Selector, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.tag = base + tag
            i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return i
        }

        var needSeparator = false
        func addGroup(_ items: [NSMenuItem]) {
            guard !items.isEmpty else { return }
            if needSeparator { menu.addItem(.separator()) }
            for it in items { menu.addItem(it) }
            needSeparator = true
        }

        // 组 1：新建文件（只在文件夹空白处和工具栏里出现）
        var createGroup: [NSMenuItem] = []
        if cfg.showNewFile && !forItems {
            let templates = Actions.templates()
            if !templates.isEmpty {
                let parent = item("新建文件", "doc.badge.plus", #selector(noop(_:)))
                let sub = NSMenu(title: "")
                for (n, t) in templates.prefix(40).enumerated() {
                    let mi = item(t.lastPathComponent, "doc", #selector(newFile(_:)), tag: 1000 + n)
                    let icon = NSWorkspace.shared.icon(forFile: t.path)
                    icon.size = NSSize(width: 16, height: 16)
                    mi.image = icon
                    sub.addItem(mi)
                }
                parent.submenu = sub
                createGroup.append(parent)
            }
        }
        addGroup(createGroup)

        // 组 2：打开终端 / 用…打开
        var openGroup: [NSMenuItem] = []
        if cfg.showTerminal {
            openGroup.append(item("在这里打开终端", "terminal", #selector(openTerminal(_:))))
        }
        if cfg.showOpenWith {
            let apps = cfg.editors.filter { FileManager.default.fileExists(atPath: $0) }
            if !apps.isEmpty {
                let parent = item("用…打开", "arrow.up.forward.app", #selector(noop(_:)))
                let sub = NSMenu(title: "")
                for (n, path) in apps.prefix(20).enumerated() {
                    let name = FileManager.default.displayName(atPath: path)
                    let i = item(name, "app", #selector(openWith(_:)), tag: 2000 + n)
                    let icon = NSWorkspace.shared.icon(forFile: path)
                    icon.size = NSSize(width: 16, height: 16)
                    i.image = icon
                    sub.addItem(i)
                }
                parent.submenu = sub
                openGroup.append(parent)
            }
        }
        addGroup(openGroup)

        // 组 3：拷贝路径 / 剪切粘贴
        var fileOpsGroup: [NSMenuItem] = []
        if cfg.showCopyPath {
            let parent = item("拷贝路径", "doc.on.clipboard", #selector(noop(_:)))
            let sub = NSMenu(title: "")
            sub.addItem(item("完整路径", "folder", #selector(copyPath(_:)), tag: 3000 + Actions.PathStyle.full.rawValue))
            sub.addItem(item("以 ~ 开头的路径", "house", #selector(copyPath(_:)), tag: 3000 + Actions.PathStyle.tilde.rawValue))
            sub.addItem(item("名称", "textformat", #selector(copyPath(_:)), tag: 3000 + Actions.PathStyle.name.rawValue))
            sub.addItem(item("终端里可用的路径", "terminal", #selector(copyPath(_:)), tag: 3000 + Actions.PathStyle.shell.rawValue))
            parent.submenu = sub
            fileOpsGroup.append(parent)
        }
        if cfg.showCutPaste {
            if forItems {
                fileOpsGroup.append(item("剪切", "scissors", #selector(cut(_:))))
            } else {
                let count = Actions.cutItems().count
                if count > 0 {
                    fileOpsGroup.append(item("粘贴到这里（\(count) 项）", "arrow.down.doc", #selector(paste(_:))))
                }
            }
        }
        addGroup(fileOpsGroup)

        // 组 4：图片处理 / 发送到 Sooty（只在选中的文件上出现）
        var extraGroup: [NSMenuItem] = []
        let selection = forItems ? (FIFinderSyncController.default().selectedItemURLs() ?? []) : []
        if cfg.showImageTools && selection.contains(where: Images.isImage) {
            let parent = item("图片", "photo", #selector(noop(_:)))
            let sub = NSMenu(title: "")
            for f in Images.Format.allCases {
                sub.addItem(item("转为 \(f.name)", "arrow.triangle.2.circlepath", #selector(imageAction(_:)), tag: 4000 + f.rawValue))
            }
            sub.addItem(.separator())
            sub.addItem(item("缩小到 50%", "arrow.down.right.and.arrow.up.left", #selector(imageAction(_:)), tag: 4011))
            sub.addItem(item("缩小到 25%", "arrow.down.right.and.arrow.up.left", #selector(imageAction(_:)), tag: 4012))
            sub.addItem(item("长边缩到 2048", "arrow.down.right.and.arrow.up.left", #selector(imageAction(_:)), tag: 4013))
            sub.addItem(item("长边缩到 1024", "arrow.down.right.and.arrow.up.left", #selector(imageAction(_:)), tag: 4014))
            sub.addItem(item("长边缩到 512", "arrow.down.right.and.arrow.up.left", #selector(imageAction(_:)), tag: 4015))
            sub.addItem(.separator())
            sub.addItem(item("导出 @1x @2x @3x", "square.stack.3d.up", #selector(imageAction(_:)), tag: 4021))
            sub.addItem(item("生成 icns 图标", "app.dashed", #selector(imageAction(_:)), tag: 4022))
            sub.addItem(.separator())
            sub.addItem(item("拷贝尺寸", "ruler", #selector(imageAction(_:)), tag: 4031))
            sub.addItem(item("拷贝 Base64", "number", #selector(imageAction(_:)), tag: 4032))
            sub.addItem(item("拷贝 Data URI", "link", #selector(imageAction(_:)), tag: 4033))
            parent.submenu = sub
            extraGroup.append(parent)
        }
        if cfg.showSooty && forItems && Sooty.installed {
            extraGroup.append(item("发送到 Sooty", "tray.and.arrow.down", #selector(sendToSooty(_:))))
        }
        addGroup(extraGroup)
        return menu.items.isEmpty ? nil : menu
    }

    // MARK: 菜单是在什么上面点出来的

    private func tag(_ sender: AnyObject?) -> (onItems: Bool, value: Int) {
        let t = (sender as? NSMenuItem)?.tag ?? 0
        return (t >= Self.onItems, t % Self.onItems)
    }

    /// 当前窗口显示的文件夹。
    private var folder: URL? { FIFinderSyncController.default().targetedURL() }

    /// 命令作用的对象：点在选中的文件上就是这些文件，否则是当前文件夹。
    private func targets(_ onItems: Bool) -> [URL] {
        if onItems, let sel = FIFinderSyncController.default().selectedItemURLs(), !sel.isEmpty { return sel }
        return folder.map { [$0] } ?? []
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    // MARK: 命令

    @objc func noop(_ sender: AnyObject?) {}

    @objc func newFile(_ sender: AnyObject?) {
        let (_, value) = tag(sender)
        let templates = Actions.templates()
        let n = value - 1000
        guard let folder, n >= 0, n < templates.count else { return }
        do {
            let created = try Actions.newFile(from: templates[n], in: folder)
            Log.write("new file: \(created.lastPathComponent)")
            // 在访达里选中新文件，方便马上按回车改名。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSWorkspace.shared.activateFileViewerSelecting([created])
            }
        } catch {
            report(error)
        }
    }

    @objc func openTerminal(_ sender: AnyObject?) {
        let (onItems, _) = tag(sender)
        // 选中的是单个文件夹就进这个文件夹，否则进当前文件夹。
        var dir = folder
        let sel = targets(onItems)
        if onItems, sel.count == 1, isDirectory(sel[0]) { dir = sel[0] }
        else if onItems, let first = sel.first { dir = first.deletingLastPathComponent() }
        guard let dir else { return }
        open([dir], withApp: ConfigStore.load().terminal)
    }

    @objc func openWith(_ sender: AnyObject?) {
        let (onItems, value) = tag(sender)
        let apps = ConfigStore.load().editors.filter { FileManager.default.fileExists(atPath: $0) }
        let n = value - 2000
        guard n >= 0, n < apps.count else { return }
        open(targets(onItems), withApp: apps[n])
    }

    @objc func copyPath(_ sender: AnyObject?) {
        let (onItems, value) = tag(sender)
        guard let style = Actions.PathStyle(rawValue: value - 3000) else { return }
        let urls = targets(onItems)
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(Actions.pathText(urls, style: style), forType: .string)
    }

    @objc func cut(_ sender: AnyObject?) {
        let urls = targets(true)
        guard !urls.isEmpty else { return }
        Actions.setCut(urls)
        Log.write("cut \(urls.count) item(s)")
    }

    @objc func paste(_ sender: AnyObject?) {
        guard let folder else { return }
        do {
            let moved = try Actions.paste(into: folder)
            Log.write("pasted \(moved.count) item(s)")
        } catch {
            report(error)
        }
    }

    @objc func imageAction(_ sender: AnyObject?) {
        let code = tag(sender).value - 4000
        let images = targets(true).filter(Images.isImage)
        guard !images.isEmpty else { return }

        // 拷贝类的命令：直接放进剪贴板。
        if code >= 31 {
            do {
                let text: String
                switch code {
                case 31: text = Images.sizeText(images)
                case 32: text = try images.map { try Images.base64($0, dataURI: false) }.joined(separator: "\n")
                default: text = try images.map { try Images.base64($0, dataURI: true) }.joined(separator: "\n")
                }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
            } catch {
                report(error)
            }
            return
        }

        // 生成新文件的命令：放到后台做，大图不会卡住访达。
        DispatchQueue.global(qos: .userInitiated).async {
            var problems: [String] = []
            var made = 0
            for url in images {
                do {
                    switch code {
                    case 1...4:
                        if let f = Images.Format(rawValue: code) { try Images.convert(url, to: f); made += 1 }
                    case 11: try Images.resize(url, .percent(50)); made += 1
                    case 12: try Images.resize(url, .percent(25)); made += 1
                    case 13: try Images.resize(url, .maxSide(2048)); made += 1
                    case 14: try Images.resize(url, .maxSide(1024)); made += 1
                    case 15: try Images.resize(url, .maxSide(512)); made += 1
                    case 21: made += try Images.exportScales(url).count
                    case 22: try Images.makeICNS(url); made += 1
                    default: break
                    }
                } catch {
                    problems.append((error as? Actions.Failure)?.description ?? error.localizedDescription)
                }
            }
            Log.write("image action \(code): made \(made) file(s), \(problems.count) problem(s)")
            if !problems.isEmpty { self.report(Actions.Failure(description: problems.joined(separator: "\n"))) }
        }
    }

    @objc func sendToSooty(_ sender: AnyObject?) {
        let urls = targets(true)
        guard !urls.isEmpty else { return }
        Task {
            do {
                let outcome = try await Sooty.importFiles(urls)
                Log.write("sooty: \(outcome.summary)")
                // 全部成功就不打扰；有重复或失败才提示。
                if outcome.failed > 0 || outcome.added == 0 {
                    let detail = outcome.errors.prefix(5).joined(separator: "\n")
                    self.report(Actions.Failure(description: outcome.summary + (detail.isEmpty ? "" : "\n" + detail)))
                }
            } catch Sooty.Problem.notRunning {
                self.open([], launching: Sooty.appPath)
                self.report(Actions.Failure(description: "Sooty 没有在运行，已经帮你打开了，等它启动好再试一次。"))
            } catch Sooty.Problem.failed(let why) {
                self.report(Actions.Failure(description: "发送到 Sooty 失败：\(why)"))
            } catch {
                self.report(error)
            }
        }
    }

    // MARK: 辅助

    private func open(_ urls: [URL], launching appPath: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: appPath),
                                           configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Log.write("launch \(appPath) failed: \(error.localizedDescription)") }
        }
    }

    private func open(_ urls: [URL], withApp appPath: String) {
        guard !urls.isEmpty else { return }
        let app = URL(fileURLWithPath: appPath)
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Log.write("open with \(app.lastPathComponent) failed: \(error.localizedDescription)") }
        }
    }

    private func report(_ error: Error) {
        let text = (error as? Actions.Failure)?.description ?? error.localizedDescription
        Log.write("error: \(text)")
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "访达增强"
            alert.informativeText = text
            alert.runModal()
        }
    }
}
