import AppKit

// 画 App 图标：紫色圆角方块（带柔和投影与内高光）+ 立体白色剪贴板 + 三行"历史记录"。
// 用法: make-icon 输出.png 边长

let out = CommandLine.arguments[1]
let size = CGFloat(Double(CommandLine.arguments[2])!)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let s = size / 1024

func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s), xRadius: r * s, yRadius: r * s)
}

func shadow(_ offsetY: CGFloat, _ blur: CGFloat, _ alpha: CGFloat) -> NSShadow {
    let sh = NSShadow()
    sh.shadowOffset = NSSize(width: 0, height: offsetY * s)
    sh.shadowBlurRadius = blur * s
    sh.shadowColor = NSColor(white: 0, alpha: alpha)
    return sh
}

let top = NSColor(srgbRed: 0.60, green: 0.49, blue: 1.00, alpha: 1)
let bottom = NSColor(srgbRed: 0.33, green: 0.22, blue: 0.83, alpha: 1)
let plateRect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
let plate = NSBezierPath(roundedRect: plateRect, xRadius: 186 * s, yRadius: 186 * s)

// 底板外投影
NSGraphicsContext.saveGraphicsState()
shadow(-18, 36, 0.24).set()
bottom.setFill()
plate.fill()
NSGraphicsContext.restoreGraphicsState()

// 底板渐变与内高光描边
NSGraphicsContext.saveGraphicsState()
plate.addClip()
NSGradient(colors: [top, bottom])!.draw(in: plate, angle: -90)
let rim = NSBezierPath(roundedRect: plateRect.insetBy(dx: 1.5 * s, dy: 1.5 * s),
                       xRadius: 184.5 * s, yRadius: 184.5 * s)
rim.lineWidth = 3 * s
NSColor(white: 1, alpha: 0.25).setStroke()
rim.stroke()
NSGraphicsContext.restoreGraphicsState()

// 剪贴板的板子（带微投影与柔和白灰渐变）
let board = rr(272, 206, 480, 584, 64)
NSGraphicsContext.saveGraphicsState()
shadow(-10, 22, 0.20).set()
NSColor.white.setFill()
board.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
board.addClip()
NSGradient(colors: [NSColor(white: 1.0, alpha: 1), NSColor(white: 0.965, alpha: 1)])!
    .draw(in: board, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// 顶部的夹子
NSGraphicsContext.saveGraphicsState()
shadow(-6, 14, 0.18).set()
NSColor(srgbRed: 0.28, green: 0.18, blue: 0.74, alpha: 1).setFill()
rr(392, 718, 240, 116, 42).fill()
NSGraphicsContext.restoreGraphicsState()

NSColor.white.setFill()
rr(420, 746, 184, 60, 28).fill()
NSColor(srgbRed: 0.33, green: 0.22, blue: 0.83, alpha: 1).setFill()
rr(470, 762, 84, 28, 14).fill()

// 三行记录，第一行暖金高亮
let firstRow = rr(332, 570, 360, 64, 24)
NSGradient(colors: [NSColor(srgbRed: 1.00, green: 0.79, blue: 0.26, alpha: 1),
                    NSColor(srgbRed: 0.98, green: 0.67, blue: 0.14, alpha: 1)])!
    .draw(in: firstRow, angle: -90)

NSColor(srgbRed: 0.82, green: 0.80, blue: 0.94, alpha: 1).setFill()
rr(332, 460, 360, 64, 24).fill()
rr(332, 350, 252, 64, 24).fill()

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
