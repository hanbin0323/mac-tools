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

/// 自适应深浅色的毛玻璃背景，带 1pt 半透明细描边防止在纯白或深色背景上发虚。
final class PanelBackgroundView: NSVisualEffectView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .popover
        state = .active
        blendingMode = .behindWindow
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        updateBorder()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorder()
    }

    override func layout() {
        super.layout()
        updateBorder()
    }

    private func updateBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.borderColor = NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.15 : 0.10).cgColor
        }
    }
}

/// 选中行始终用强调色，并把选中状态同步给内部 RowCell 以确保高对比反白。
final class EmphasizedRowView: NSTableRowView {
    override var isEmphasized: Bool { get { true } set {} }
    override var isSelected: Bool {
        didSet {
            for sub in subviews { (sub as? RowCell)?.setSelected(isSelected) }
        }
    }
}

final class RowCell: NSTableCellView {
    enum IconStyle {
        case file
        case image
        case color(NSColor)
        case symbol(NSColor, plain: Bool)
    }

    let badgeBox = NSView()
    let icon = NSImageView()
    let title = NSTextField(labelWithString: "")
    let subtitle = NSTextField(labelWithString: "")
    let hintBox = NSView()
    let hint = NSTextField(labelWithString: "")
    let pin = NSImageView()

    private var iconWidth: NSLayoutConstraint!
    private var iconHeight: NSLayoutConstraint!
    private var iconStyle: IconStyle = .symbol(.secondaryLabelColor, plain: true)
    private var isRowSelected = false

    override init(frame: NSRect) {
        super.init(frame: frame)

        badgeBox.wantsLayer = true
        badgeBox.layer?.cornerRadius = 7
        badgeBox.layer?.masksToBounds = true

        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        badgeBox.addSubview(icon)

        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1

        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingMiddle
        subtitle.maximumNumberOfLines = 1

        hintBox.wantsLayer = true
        hintBox.layer?.cornerRadius = 4.5
        hintBox.layer?.masksToBounds = true

        hint.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        hint.alignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        hintBox.addSubview(hint)

        pin.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "已固定")
        pin.symbolConfiguration = .init(pointSize: 9.5, weight: .medium)

        for v in [badgeBox, title, subtitle, hintBox, pin] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        iconWidth = icon.widthAnchor.constraint(equalToConstant: 16)
        iconHeight = icon.heightAnchor.constraint(equalToConstant: 16)

        NSLayoutConstraint.activate([
            badgeBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            badgeBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            badgeBox.widthAnchor.constraint(equalToConstant: 32),
            badgeBox.heightAnchor.constraint(equalToConstant: 32),

            icon.centerXAnchor.constraint(equalTo: badgeBox.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: badgeBox.centerYAnchor),
            iconWidth,
            iconHeight,

            title.leadingAnchor.constraint(equalTo: badgeBox.trailingAnchor, constant: 10),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            title.trailingAnchor.constraint(lessThanOrEqualTo: pin.leadingAnchor, constant: -6),

            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: pin.leadingAnchor, constant: -6),

            hintBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            hintBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            hintBox.widthAnchor.constraint(equalToConstant: 28),
            hintBox.heightAnchor.constraint(equalToConstant: 18),

            hint.centerXAnchor.constraint(equalTo: hintBox.centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: hintBox.centerYAnchor),

            pin.trailingAnchor.constraint(equalTo: hintBox.leadingAnchor, constant: -6),
            pin.centerYAnchor.constraint(equalTo: centerYAnchor),
            pin.widthAnchor.constraint(equalToConstant: 12),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configureIcon(style: IconStyle, image: NSImage?) {
        iconStyle = style
        icon.image = image
        switch style {
        case .image:
            icon.isHidden = false
            iconWidth.constant = 32
            iconHeight.constant = 32
        case .file:
            icon.isHidden = false
            iconWidth.constant = 28
            iconHeight.constant = 28
        case .color:
            icon.isHidden = true
            iconWidth.constant = 0
            iconHeight.constant = 0
        case .symbol:
            icon.isHidden = false
            iconWidth.constant = 16
            iconHeight.constant = 16
        }
        applyColors()
    }

    func setSelected(_ selected: Bool) {
        isRowSelected = selected
        applyColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            isRowSelected = (backgroundStyle == .emphasized)
            applyColors()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isRowSelected {
                title.textColor = .white
                subtitle.textColor = NSColor(white: 1, alpha: 0.78)
                hint.textColor = NSColor(white: 1, alpha: 0.92)
                hintBox.layer?.backgroundColor = NSColor(white: 1, alpha: 0.18).cgColor
                pin.contentTintColor = NSColor(srgbRed: 1, green: 0.86, blue: 0.38, alpha: 1)
            } else {
                title.textColor = .labelColor
                subtitle.textColor = .secondaryLabelColor
                hint.textColor = .tertiaryLabelColor
                hintBox.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.35).cgColor
                pin.contentTintColor = .systemOrange
            }

            switch iconStyle {
            case .file:
                badgeBox.layer?.backgroundColor = NSColor.clear.cgColor
                badgeBox.layer?.borderWidth = 0
                icon.contentTintColor = nil
            case .image:
                badgeBox.layer?.backgroundColor = NSColor.clear.cgColor
                badgeBox.layer?.borderWidth = 0.5
                badgeBox.layer?.borderColor = (isRowSelected
                    ? NSColor(white: 1, alpha: 0.35)
                    : NSColor.separatorColor).cgColor
                icon.contentTintColor = nil
            case .color(let swatch):
                badgeBox.layer?.backgroundColor = swatch.cgColor
                badgeBox.layer?.borderWidth = 1
                badgeBox.layer?.borderColor = (isRowSelected
                    ? NSColor(white: 1, alpha: 0.6)
                    : NSColor(white: 0, alpha: 0.14)).cgColor
                icon.contentTintColor = nil
            case .symbol(let tint, let plain):
                badgeBox.layer?.borderWidth = 0
                if isRowSelected {
                    badgeBox.layer?.backgroundColor = NSColor(white: 1, alpha: 0.20).cgColor
                    icon.contentTintColor = .white
                } else {
                    badgeBox.layer?.backgroundColor = (plain
                        ? NSColor.quaternaryLabelColor.withAlphaComponent(0.45)
                        : tint.withAlphaComponent(0.13)).cgColor
                    icon.contentTintColor = tint
                }
            }
        }
    }
}

/// 底栏小键帽视图（如 ↩、⌘P、esc），自适应深浅色。
final class KeycapView: NSView {
    private let label = NSTextField(labelWithString: "")

    init(_ key: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.borderWidth = 0.5
        label.stringValue = key
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4.5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4.5),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1.5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
        ])
        updateAppearance()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.42).cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor
        }
    }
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

/// 历史面板：搜索框 + 列表 + 键帽底栏。
final class PanelController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    private let store: HistoryStore
    private let onChoose: (ClipItem) -> Void
    private let panel: HistoryPanel
    private let field = NSTextField()
    private let countLabel = NSTextField(labelWithString: "")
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
        panel = HistoryPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 500),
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

        let bg = PanelBackgroundView()
        panel.contentView = bg

        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        glass.contentTintColor = .secondaryLabelColor
        glass.symbolConfiguration = .init(pointSize: 15, weight: .medium)

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 16.5)
        field.placeholderString = "搜索剪贴板历史…"
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        countLabel.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        countLabel.textColor = .tertiaryLabelColor
        countLabel.alignment = .right
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let line = NSBox()
        line.boxType = .separator

        let col = NSTableColumn(identifier: .init("c"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 48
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

        let footerLine = NSBox()
        footerLine.boxType = .separator

        let footer = makeFooterBar()

        for v in [glass, field, countLabel, line, scroll, empty, footerLine, footer] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bg.addSubview(v)
        }
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            glass.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            glass.widthAnchor.constraint(equalToConstant: 20),

            field.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor, constant: -10),
            field.topAnchor.constraint(equalTo: bg.topAnchor, constant: 14),

            countLabel.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),
            countLabel.centerYAnchor.constraint(equalTo: field.centerYAnchor),

            line.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 12),
            line.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: bg.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footerLine.topAnchor, constant: -4),

            footerLine.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            footerLine.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            footerLine.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -7),

            footer.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
            footer.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -8),

            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -40),
        ])
    }

    private func makeFooterBar() -> NSView {
        func pair(_ key: String, _ action: String) -> NSView {
            let cap = KeycapView(key)
            let lbl = NSTextField(labelWithString: action)
            lbl.font = .systemFont(ofSize: 10.5)
            lbl.textColor = .tertiaryLabelColor
            let s = NSStackView(views: [cap, lbl])
            s.orientation = .horizontal
            s.alignment = .centerY
            s.spacing = 4
            return s
        }
        let bar = NSStackView(views: [
            pair("↩", "粘贴"),
            pair("⌘1–9", "直达"),
            pair("⌘P", "固定"),
            pair("⌘⌫", "删除"),
            pair("esc", "关闭"),
        ])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 12
        return bar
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
        let query = field.stringValue
        rows = store.search(query)
        let total = store.items.count
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            countLabel.stringValue = total == 0 ? "" : "\(total) 条"
        } else {
            countLabel.stringValue = "\(rows.count) / \(total)"
        }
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
        if row < 9 {
            cell.hint.stringValue = "⌘\(row + 1)"
            cell.hintBox.isHidden = false
        } else {
            cell.hint.stringValue = ""
            cell.hintBox.isHidden = true
        }
        cell.pin.isHidden = !it.pinned
        let (style, img) = iconAppearance(for: it)
        cell.configureIcon(style: style, image: img)
        cell.setSelected(tableView.selectedRow == row)
        return cell
    }

    private func subtitle(for it: ClipItem) -> String {
        var parts: [String] = []
        if let n = it.appName, !n.isEmpty { parts.append(n) }
        let age = Date().timeIntervalSince(it.date)
        parts.append(age < 60 ? "刚刚" : relative.localizedString(for: it.date, relativeTo: Date()))
        switch it.kind {
        case .text:
            switch it.textBadge {
            case .color: parts.append("色值")
            case .link: parts.append("链接")
            case .code: parts.append("代码")
            case .path: parts.append("路径")
            case .plain:
                let n = it.text?.count ?? 0
                if n > 80 { parts.append("\(n) 字") }
            }
        case .files:
            if let first = it.files?.first {
                parts.append(((first as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
            }
        case .image: break
        }
        return parts.joined(separator: " · ")
    }

    private func iconAppearance(for it: ClipItem) -> (RowCell.IconStyle, NSImage?) {
        switch it.kind {
        case .text:
            let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
            switch it.textBadge {
            case .color(let hex):
                return (.color(nsColor(hex: hex)), nil)
            case .link:
                return (.symbol(.systemBlue, plain: false),
                        NSImage(systemSymbolName: "link", accessibilityDescription: "链接")?.withSymbolConfiguration(cfg))
            case .code:
                return (.symbol(.systemPurple, plain: false),
                        NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: "代码")?.withSymbolConfiguration(cfg))
            case .path:
                return (.symbol(.systemTeal, plain: false),
                        NSImage(systemSymbolName: "folder", accessibilityDescription: "路径")?.withSymbolConfiguration(cfg))
            case .plain:
                return (.symbol(.secondaryLabelColor, plain: true),
                        NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: "文字")?.withSymbolConfiguration(cfg))
            }
        case .files:
            guard let first = it.files?.first else { return (.file, nil) }
            return (.file, NSWorkspace.shared.icon(forFile: first))
        case .image:
            if let cached = thumbs.object(forKey: it.id as NSString) { return (.image, cached) }
            guard let url = store.imageURL(for: it), let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 160,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary) else {
                let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
                return (.symbol(.secondaryLabelColor, plain: true),
                        NSImage(systemSymbolName: "photo", accessibilityDescription: "图片")?.withSymbolConfiguration(cfg))
            }
            let side = min(cg.width, cg.height)
            let crop = CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)
            let square = cg.cropping(to: crop) ?? cg
            let img = NSImage(cgImage: square, size: NSSize(width: 32, height: 32))
            thumbs.setObject(img, forKey: it.id as NSString)
            return (.image, img)
        }
    }

    private func nsColor(hex: String) -> NSColor {
        let v = UInt32(hex, radix: 16) ?? 0x34A77A
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255,
                       alpha: 1)
    }
}
