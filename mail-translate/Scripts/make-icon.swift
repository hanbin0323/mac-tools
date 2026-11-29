import AppKit

// 画 App 图标：绿色圆角方块 + 白色信封 + 右下角“译”字徽标。
// 用法: swift make-icon.swift 输出.png 边长

let out = CommandLine.arguments[1]
let size = CGFloat(Double(CommandLine.arguments[2])!)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let s = size / 1024

// 底板（macOS 图标四周留白约 10%）
let plate = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
let platePath = NSBezierPath(roundedRect: plate, xRadius: 186 * s, yRadius: 186 * s)
NSGradient(colors: [NSColor(srgbRed: 0.31, green: 0.78, blue: 0.60, alpha: 1),
                    NSColor(srgbRed: 0.10, green: 0.52, blue: 0.44, alpha: 1)])!
    .draw(in: platePath, angle: -90)

// 信封
let env = NSRect(x: 232 * s, y: 330 * s, width: 560 * s, height: 390 * s)
let envPath = NSBezierPath(roundedRect: env, xRadius: 46 * s, yRadius: 46 * s)
NSColor.white.setFill()
envPath.fill()
let flap = NSBezierPath()
flap.move(to: NSPoint(x: env.minX + 40 * s, y: env.maxY - 44 * s))
flap.line(to: NSPoint(x: env.midX, y: env.midY - 20 * s))
flap.line(to: NSPoint(x: env.maxX - 40 * s, y: env.maxY - 44 * s))
flap.lineWidth = 34 * s
flap.lineCapStyle = .round
flap.lineJoinStyle = .round
NSColor(srgbRed: 0.16, green: 0.60, blue: 0.48, alpha: 1).setStroke()
flap.stroke()

// 徽标
let badge = NSRect(x: 596 * s, y: 196 * s, width: 264 * s, height: 264 * s)
NSColor(srgbRed: 0.10, green: 0.52, blue: 0.44, alpha: 1).setFill()
NSBezierPath(ovalIn: badge.insetBy(dx: -16 * s, dy: -16 * s)).fill()
NSColor(srgbRed: 1.0, green: 0.76, blue: 0.24, alpha: 1).setFill()
NSBezierPath(ovalIn: badge).fill()
let glyph = NSAttributedString(string: "译", attributes: [
    .font: NSFont.systemFont(ofSize: 168 * s, weight: .bold),
    .foregroundColor: NSColor(srgbRed: 0.24, green: 0.17, blue: 0.02, alpha: 1),
])
let g = glyph.size()
glyph.draw(at: NSPoint(x: badge.midX - g.width / 2, y: badge.midY - g.height / 2))

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
