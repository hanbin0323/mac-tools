import AppKit
import Carbon.HIToolbox

/// 全局快捷键（用系统自带的 Carbon 热键接口，不需要任何权限）。
final class HotKey {
    static let shared = HotKey()
    var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var installed = false

    /// 登记快捷键。返回 false 表示这个组合被系统或别的 app 占用了。
    @discardableResult
    func register(_ spec: HotKeySpec) -> Bool {
        unregister()
        if !installed {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotKey.shared.action?() }
                return noErr
            }, 1, &type, nil, nil)
            installed = true
        }
        var r: EventHotKeyRef?
        let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, EventHotKeyID(signature: 0x4348_4B59, id: 1),
                                         GetApplicationEventTarget(), 0, &r)
        ref = r
        return status == noErr && r != nil
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    /// 把一次按键变成快捷键设置；没带 ⌘/⌃/⌥ 的普通按键不接受（功能键除外）。
    static func spec(from e: NSEvent) -> HotKeySpec? {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: UInt32 = 0
        var text = ""
        if f.contains(.control) { mods |= HotKeySpec.control; text += "⌃" }
        if f.contains(.option) { mods |= HotKeySpec.option; text += "⌥" }
        if f.contains(.shift) { mods |= HotKeySpec.shift; text += "⇧" }
        if f.contains(.command) { mods |= HotKeySpec.cmd; text += "⌘" }
        let special: [UInt16: String] = [
            49: "空格", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        let isFunctionKey = special[e.keyCode]?.hasPrefix("F") == true
        guard mods & (HotKeySpec.cmd | HotKeySpec.control | HotKeySpec.option) != 0 || isFunctionKey else { return nil }
        guard let key = special[e.keyCode] ?? e.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else { return nil }
        return HotKeySpec(keyCode: UInt32(e.keyCode), modifiers: mods, display: text + key)
    }
}

/// 把内容"粘贴到刚才的 app"：模拟按一次 ⌘V。需要"辅助功能"权限。
enum Paster {
    static var trusted: Bool { AXIsProcessTrusted() }

    static func sendPaste() {
        let src = CGEventSource(stateID: .combinedSessionState)
        src?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents],
                                                        state: .eventSuppressionStateSuppressionInterval)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgSessionEventTap)
        up?.post(tap: .cgSessionEventTap)
    }

    /// 让系统弹出"是否允许辅助功能"的提示，并打开对应的设置页。只在用户点按钮时调用。
    static func requestAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(u)
        }
    }

    /// 当前输入光标在屏幕上的位置（拿不到就返回 nil）。只在已有辅助功能权限时可用。
    static func caretRect() -> NSRect? {
        guard trusted else { return nil }
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.15)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let el = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(el, 0.15)
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         range, &bounds) == .success,
              let bounds, CFGetTypeID(bounds) == AXValueGetTypeID() else { return nil }
        var r = CGRect.zero
        guard AXValueGetValue(bounds as! AXValue, .cgRect, &r) else { return nil }
        // 很多 app 会返回全零或离谱的值，这种就不用
        guard r.height > 1, r.height < 200, r.origin != .zero, let primary = NSScreen.screens.first else { return nil }
        let flipped = NSRect(x: r.minX, y: primary.frame.height - r.maxY, width: r.width, height: r.height)
        guard NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: flipped.minX, y: flipped.midY)) }) else { return nil }
        return flipped
    }
}
