import AppKit
import ImageIO

/// 历史面板的窗口：不激活本 app（原来的 app 保持在前台），但能接收键盘输入。
final class HistoryPanel: NSPanel {
    var onKeyEquivalent: ((NSEvent) -> Bool)?
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyEquivalent?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// 选中行始终用强调色（列表本身不抢输入焦点，否则会显示成灰色）。
final class EmphasizedRowView: NSTableRowView {
    override var isEmphasized: Bool { get { true } set {} }
}

final class RowCell: NSTableCellView {
    let icon = NSImageView()
    let title = NSTextField(labelWithString: "")
    let subtitle = NSTextField(labelWithString: "")
    let hint = NSTextField(labelWithString: "")
    let pin = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 4
        icon.layer?.masksToBounds = true
        title.font = .systemFont(ofSize: 13)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        subtitle.font = .systemFont(ofSize: 10.5)
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingMiddle
        hint.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        hint.textColor = .tertiaryLabelColor
        hint.alignment = .right
        pin.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "已固定")
        pin.contentTintColor = .systemOrange
        pin.symbolConfiguration = .init(pointSize: 9, weight: .regular)
        for v in [icon, title, subtitle, hint, pin] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hint.setContentHuggingPriority(.required, for: .horizontal)
        hint.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 32),
            icon.heightAnchor.constraint(equalToConstant: 32),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            title.trailingAnchor.constraint(lessThanOrEqualTo: pin.leadingAnchor, constant: -6),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: pin.leadingAnchor, constant: -6),
            hint.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            hint.centerYAnchor.constraint(equalTo: centerYAnchor),
            hint.widthAnchor.constraint(equalToConstant: 26),
            pin.trailingAnchor.constraint(equalTo: hint.leadingAnchor, constant: -4),
            pin.centerYAnchor.constraint(equalTo: centerYAnchor),
            pin.widthAnchor.constraint(equalToConstant: 12),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// 屏幕下方一闪而过的小提示。
enum Toast {
    private static var window: NSPanel?
    private static var token = 0

    static func show(_ text: String, seconds: Double = 2.2) {
        window?.orderOut(nil)
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 36, height: label.frame.height + 22)
        let w = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.level = .statusBar
        w.ignoresMouseEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let bg = NSView(frame: NSRect(origin: .zero, size: size))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.88).cgColor
        bg.layer?.cornerRadius = size.height / 2
        label.frame.origin = NSPoint(x: 18, y: 11)
        bg.addSubview(label)
        w.contentView = bg
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            w.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + 90))
        }
        w.orderFrontRegardless()
        window = w
        token += 1
        let mine = token
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if mine == token { window?.orderOut(nil); window = nil }
        }
    }
}

/// 历史面板：搜索框 + 列表。
final class PanelController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    private let store: HistoryStore
    private let onChoose: (ClipItem) -> Void
    private let panel: HistoryPanel
    private let field = NSTextField()
    private let table = NSTableView()
    private let empty = NSTextField(labelWithString: "")
    private var rows: [ClipItem] = []
    private let thumbs = NSCache<NSString, NSImage>()
    private let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.unitsStyle = .short
        return f
    }()

    var isVisible: Bool { panel.isVisible }

    init(store: HistoryStore, onChoose: @escaping (ClipItem) -> Void) {
        self.store = store
        self.onChoose = onChoose
        panel = HistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 480),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        buildUI()
    }

    private func buildUI() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }
        panel.onKeyEquivalent = { [weak self] e in self?.handleCommandKey(e) ?? false }

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 12
        bg.layer?.masksToBounds = true
        panel.contentView = bg

        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        glass.contentTintColor = .secondaryLabelColor
        glass.symbolConfiguration = .init(pointSize: 15, weight: .regular)

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17)
        field.placeholderString = "搜索剪贴板历史…"
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false

        let line = NSBox()
        line.boxType = .separator

        let col = NSTableColumn(identifier: .init("c"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 44
        table.style = .inset
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        let menu = NSMenu()
        menu.addItem(withTitle: "粘贴", action: #selector(menuPaste), keyEquivalent: "").target = self
        menu.addItem(withTitle: "固定 / 取消固定", action: #selector(menuPin), keyEquivalent: "").target = self
        menu.addItem(withTitle: "删除", action: #selector(menuDelete), keyEquivalent: "").target = self
        table.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false

        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        empty.font = .systemFont(ofSize: 13)

        let footer = NSTextField(labelWithString: "↩ 粘贴   ⌘1–9 直接粘贴   ⌘P 固定   ⌘⌫ 删除   esc 关闭")
        footer.font = .systemFont(ofSize: 10.5)
        footer.textColor = .tertiaryLabelColor
        footer.alignment = .center
        footer.lineBreakMode = .byTruncatingTail

        for v in [glass, field, line, scroll, empty, footer] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bg.addSubview(v)
        }
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            glass.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            glass.widthAnchor.constraint(equalToConstant: 20),
            field.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),
            field.topAnchor.constraint(equalTo: bg.topAnchor, constant: 14),
            line.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12),
            line.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -6),
            footer.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 12),
            footer.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -12),
            footer.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -8),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -40),
        ])
    }

    // MARK: 显示 / 隐藏

    func toggle() { isVisible ? hide() : show() }

    func show() {
        field.stringValue = ""
        reload(select: 0)
        place()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(field)
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { hide() }

    /// 放在输入光标下方；拿不到光标位置就放在鼠标旁边。始终留在屏幕内。
    private func place() {
        let size = panel.frame.size
        var topLeft: NSPoint
        if let caret = Paster.caretRect() {
            topLeft = NSPoint(x: caret.minX, y: caret.minY - 6)
        } else {
            let m = NSEvent.mouseLocation
            topLeft = NSPoint(x: m.x + 8, y: m.y - 8)
        }
        let screen = NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(topLeft) } ?? NSScreen.main
        var origin = NSPoint(x: topLeft.x, y: topLeft.y - size.height)
        if let vf = screen?.visibleFrame {
            if origin.y < vf.minY + 8 { origin.y = min(topLeft.y + 30, vf.maxY - size.height - 8) }  // 下面放不下就放上面
            origin.x = max(vf.minX + 8, min(origin.x, vf.maxX - size.width - 8))
            origin.y = max(vf.minY + 8, min(origin.y, vf.maxY - size.height - 8))
        }
        panel.setFrameOrigin(origin)
    }

    // MARK: 数据

    func storeChanged() {
        guard isVisible else { return }
        let keep = table.selectedRow >= 0 && table.selectedRow < rows.count ? rows[table.selectedRow].id : nil
        reload(select: 0, preferID: keep)
    }

    private func reload(select: Int, preferID: String? = nil) {
        rows = store.search(field.stringValue)
        table.reloadData()
        if rows.isEmpty {
            empty.stringValue = store.items.isEmpty ? "还没有记录\n拷贝点什么试试" : "没有找到匹配的记录"
            empty.isHidden = false
            return
        }
        empty.isHidden = true
        let i = preferID.flatMap { id in rows.firstIndex { $0.id == id } } ?? min(max(select, 0), rows.count - 1)
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    private var selected: ClipItem? {
        table.selectedRow >= 0 && table.selectedRow < rows.count ? rows[table.selectedRow] : nil
    }

    private func move(_ delta: Int) {
        guard !rows.isEmpty else { return }
        let i = min(max(table.selectedRow + delta, 0), rows.count - 1)
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    private func choose(_ item: ClipItem?) {
        guard let item else { return }
        hide()
        onChoose(item)
    }

    private func deleteSelected(row: Int? = nil) {
        let r = row ?? table.selectedRow
        guard r >= 0, r < rows.count else { return }
        store.delete(rows[r].id)
        reload(select: r)
    }

    private func pinSelected(row: Int? = nil) {
        let r = row ?? table.selectedRow
        guard r >= 0, r < rows.count else { return }
        let id = rows[r].id
        store.togglePin(id)
        reload(select: 0, preferID: id)
    }

    // MARK: 键盘

    /// 带 ⌘ 的按键。
    private func handleCommandKey(_ e: NSEvent) -> Bool {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard f.contains(.command), !f.contains(.control), !f.contains(.option) else { return false }
        // ⌘1–⌘9（主键盘的数字键）
        let digits: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        if !f.contains(.shift), let n = digits[e.keyCode] {
            if n <= rows.count { choose(rows[n - 1]) }
            return true
        }
        switch e.keyCode {
        case 51: deleteSelected(); return true                         // ⌘⌫
        case 35: pinSelected(); return true                            // ⌘P
        case 9: return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)       // ⌘V 粘贴到搜索框
        case 0: return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self)   // ⌘A
        case 13: hide(); return true                                   // ⌘W
        default: return false
        }
    }

    /// 搜索框里的上下、回车、Esc（输入法正在选字时这些键归输入法，不会走到这里）。
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): move(-1); return true
        case #selector(NSResponder.moveDown(_:)): move(1); return true
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): move(-8); return true
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): move(8); return true
        case #selector(NSResponder.insertNewline(_:)): choose(selected); return true
        case #selector(NSResponder.cancelOperation(_:)): hide(); return true
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): return true
        default: return false
        }
    }

    func controlTextDidChange(_ obj: Notification) { reload(select: 0) }

    // MARK: 鼠标

    @objc private func rowClicked() {
        let r = table.clickedRow
        if r >= 0, r < rows.count { choose(rows[r]) }
    }
    @objc private func menuPaste() { rowClicked() }
    @objc private func menuPin() { pinSelected(row: table.clickedRow) }
    @objc private func menuDelete() { deleteSelected(row: table.clickedRow) }

    // MARK: 列表

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { EmphasizedRowView() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("row")
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? RowCell) ?? {
            let c = RowCell(frame: .zero)
            c.identifier = id
            return c
        }()
        let it = rows[row]
        cell.title.stringValue = it.title
        cell.subtitle.stringValue = subtitle(for: it)
        cell.hint.stringValue = row < 9 ? "⌘\(row + 1)" : ""
        cell.pin.isHidden = !it.pinned
        cell.icon.image = icon(for: it)
        cell.icon.contentTintColor = it.kind == .text ? .secondaryLabelColor : nil
        return cell
    }

    private func subtitle(for it: ClipItem) -> String {
        var parts: [String] = []
        if let n = it.appName, !n.isEmpty { parts.append(n) }
        let age = Date().timeIntervalSince(it.date)
        parts.append(age < 60 ? "刚刚" : relative.localizedString(for: it.date, relativeTo: Date()))
        switch it.kind {
        case .text:
            let n = it.text?.count ?? 0
            if n > 80 { parts.append("\(n) 字") }
        case .files:
            if let first = it.files?.first {
                parts.append(((first as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
            }
        case .image: break
        }
        return parts.joined(separator: " · ")
    }

    private func icon(for it: ClipItem) -> NSImage? {
        switch it.kind {
        case .text:
            return NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: "文字")
        case .files:
            guard let first = it.files?.first else { return nil }
            return NSWorkspace.shared.icon(forFile: first)
        case .image:
            if let cached = thumbs.object(forKey: it.id as NSString) { return cached }
            guard let url = store.imageURL(for: it), let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 96,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) else {
                return NSImage(systemSymbolName: "photo", accessibilityDescription: "图片")
            }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
            thumbs.setObject(img, forKey: it.id as NSString)
            return img
        }
    }
}
