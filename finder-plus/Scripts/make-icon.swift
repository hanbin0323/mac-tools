import AppKit

// 画 App 图标：蓝色圆角方块（带投影与内高光）+ 立体白色文件夹 + 右下角暖金加号徽标。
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

let top = NSColor(srgbRed: 0.38, green: 0.69, blue: 1.00, alpha: 1)
let bottom = NSColor(srgbRed: 0.12, green: 0.39, blue: 0.86, alpha: 1)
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

// 文件夹后层页签
NSColor(white: 1, alpha: 0.78).setFill()
rr(236, 560, 250, 150, 40).fill()
rr(236, 520, 552, 130, 40).fill()

// 中间微露的浅白纸页
NSColor(white: 1, alpha: 0.90).setFill()
rr(268, 500, 488, 155, 28).fill()

// 文件夹前景主体（带柔和投影）
let front = rr(236, 314, 552, 302, 46)
NSGraphicsContext.saveGraphicsState()
shadow(-10, 22, 0.20).set()
NSColor.white.setFill()
front.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
front.addClip()
NSGradient(colors: [NSColor(white: 1.0, alpha: 1), NSColor(white: 0.96, alpha: 1)])!
    .draw(in: front, angle: -90)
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

// 深棕圆角加号
NSColor(srgbRed: 0.24, green: 0.17, blue: 0.02, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: badge.midX - 76 * s, y: badge.midY - 17 * s, width: 152 * s, height: 34 * s),
             xRadius: 17 * s, yRadius: 17 * s).fill()
NSBezierPath(roundedRect: NSRect(x: badge.midX - 17 * s, y: badge.midY - 76 * s, width: 34 * s, height: 152 * s),
             xRadius: 17 * s, yRadius: 17 * s).fill()

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
