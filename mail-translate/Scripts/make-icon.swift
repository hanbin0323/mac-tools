import AppKit
import CoreText

// 画 App 图标：翠绿圆角方块（带投影与内高光）+ 立体白色信封 + 右下角暖金“译”字徽标（光学居中）。
// 用法: swift make-icon.swift 输出.png 边长

let out = CommandLine.arguments[1]
let size = CGFloat(Double(CommandLine.arguments[2])!)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let s = size / 1024

func shadow(_ offsetY: CGFloat, _ blur: CGFloat, _ alpha: CGFloat) -> NSShadow {
    let sh = NSShadow()
    sh.shadowOffset = NSSize(width: 0, height: offsetY * s)
    sh.shadowBlurRadius = blur * s
    sh.shadowColor = NSColor(white: 0, alpha: alpha)
    return sh
}

let top = NSColor(srgbRed: 0.30, green: 0.80, blue: 0.61, alpha: 1)
let bottom = NSColor(srgbRed: 0.09, green: 0.50, blue: 0.43, alpha: 1)
let plate = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
let platePath = NSBezierPath(roundedRect: plate, xRadius: 186 * s, yRadius: 186 * s)

// 底板外投影
NSGraphicsContext.saveGraphicsState()
shadow(-18, 36, 0.24).set()
bottom.setFill()
platePath.fill()
NSGraphicsContext.restoreGraphicsState()

// 底板渐变与内高光描边
NSGraphicsContext.saveGraphicsState()
platePath.addClip()
NSGradient(colors: [top, bottom])!.draw(in: platePath, angle: -90)
let rim = NSBezierPath(roundedRect: plate.insetBy(dx: 1.5 * s, dy: 1.5 * s),
                       xRadius: 184.5 * s, yRadius: 184.5 * s)
rim.lineWidth = 3 * s
NSColor(white: 1, alpha: 0.25).setStroke()
rim.stroke()
NSGraphicsContext.restoreGraphicsState()

// 立体白色信封
let env = NSRect(x: 228 * s, y: 326 * s, width: 568 * s, height: 394 * s)
let envPath = NSBezierPath(roundedRect: env, xRadius: 48 * s, yRadius: 48 * s)
NSGraphicsContext.saveGraphicsState()
shadow(-10, 22, 0.20).set()
NSColor.white.setFill()
envPath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
envPath.addClip()
NSGradient(colors: [NSColor(white: 1.0, alpha: 1), NSColor(white: 0.965, alpha: 1)])!
    .draw(in: envPath, angle: -90)

// 信封底角淡折线
let lowerFold = NSBezierPath()
lowerFold.move(to: NSPoint(x: env.minX + 36 * s, y: env.minY + 34 * s))
lowerFold.line(to: NSPoint(x: env.midX - 72 * s, y: env.midY - 12 * s))
lowerFold.move(to: NSPoint(x: env.maxX - 36 * s, y: env.minY + 34 * s))
lowerFold.line(to: NSPoint(x: env.midX + 72 * s, y: env.midY - 12 * s))
lowerFold.lineWidth = 20 * s
lowerFold.lineCapStyle = .round
NSColor(srgbRed: 0.14, green: 0.56, blue: 0.46, alpha: 0.14).setStroke()
lowerFold.stroke()

// 信封顶部封口折线
let flap = NSBezierPath()
flap.move(to: NSPoint(x: env.minX + 42 * s, y: env.maxY - 44 * s))
flap.line(to: NSPoint(x: env.midX, y: env.midY - 22 * s))
flap.line(to: NSPoint(x: env.maxX - 42 * s, y: env.maxY - 44 * s))
flap.lineWidth = 34 * s
flap.lineCapStyle = .round
flap.lineJoinStyle = .round
NSColor(srgbRed: 0.15, green: 0.59, blue: 0.48, alpha: 1).setStroke()
flap.stroke()
NSGraphicsContext.restoreGraphicsState()

// 右下角暖金徽标
let badge = NSRect(x: 592 * s, y: 192 * s, width: 268 * s, height: 268 * s)
bottom.setFill()
NSBezierPath(ovalIn: badge.insetBy(dx: -16 * s, dy: -16 * s)).fill()

let badgePath = NSBezierPath(ovalIn: badge)
NSGraphicsContext.saveGraphicsState()
shadow(-8, 18, 0.22).set()
NSColor(srgbRed: 1.00, green: 0.76, blue: 0.24, alpha: 1).setFill()
badgePath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
badgePath.addClip()
NSGradient(colors: [NSColor(srgbRed: 1.00, green: 0.80, blue: 0.28, alpha: 1),
                    NSColor(srgbRed: 0.97, green: 0.66, blue: 0.14, alpha: 1)])!
    .draw(in: badgePath, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// “译”字使用 CoreText 墨迹包围盒做光学居中
let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, 160 * s, nil)
let glyphColor = NSColor(srgbRed: 0.24, green: 0.17, blue: 0.02, alpha: 1).cgColor
let attr = NSAttributedString(string: "译", attributes: [
    kCTFontAttributeName as NSAttributedString.Key: font,
    kCTForegroundColorAttributeName as NSAttributedString.Key: glyphColor,
])
let line = CTLineCreateWithAttributedString(attr)
let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
if let cg = NSGraphicsContext.current?.cgContext {
    cg.saveGState()
    cg.textMatrix = .identity
    cg.textPosition = CGPoint(x: badge.midX - bounds.midX, y: badge.midY - bounds.midY)
    CTLineDraw(line, cg)
    cg.restoreGState()
}

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
