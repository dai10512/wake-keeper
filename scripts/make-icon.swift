// ロゴを描き、assets/ に PNG（1024）と AppIcon.icns を作る。
//   swift scripts/make-icon.swift
// 図柄：朝焼けの色の角丸の中に、ソーサーに載ったコーヒー（メニューバーの「入」のアイコンと同じ題材）。
// SF Symbols は、そのままでも似せた絵でもアプリのアイコンに使えない決まりなので、カップは自分で描く。
import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let assets = root.appendingPathComponent("assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

func draw(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s / 1024, y: s / 1024)

    // 角丸の土台（macOS のアイコンの枠：824×824、余白100）
    let base = CGRect(x: 100, y: 100, width: 824, height: 824)
    let rounded = CGPath(roundedRect: base, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    ctx.addPath(rounded)
    ctx.setFillColor(NSColor(red: 0.93, green: 0.5, blue: 0.34, alpha: 1).cgColor) // 黒だと角のふちに黒い線が出る
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(rounded)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        NSColor(red: 0.99, green: 0.72, blue: 0.26, alpha: 1).cgColor, // 上：山吹
        NSColor(red: 0.86, green: 0.27, blue: 0.42, alpha: 1).cgColor, // 下：赤紫
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    let white = NSColor.white.cgColor
    let shade = NSColor(red: 0.97, green: 0.89, blue: 0.84, alpha: 1).cgColor
    let coffee = NSColor(red: 0.36, green: 0.19, blue: 0.13, alpha: 1).cgColor
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setStrokeColor(white)

    func fillEllipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: CGColor) {
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    // 小さいサイズは、つぶれないように湯気を省いてカップを大きくする
    let small = size <= 32
    let scale: CGFloat = small ? 1.14 : 1
    ctx.translateBy(x: 512 - scale * 512, y: small ? 512 - scale * 440 : -22)
    ctx.scaleBy(x: scale, y: scale)

    // 受け皿（ふち・面・カップの影）
    fillEllipse(512, 284, 292, 60, shade)
    ctx.fill(CGRect(x: 220, y: 284, width: 584, height: 16))
    fillEllipse(512, 300, 292, 60, white)
    fillEllipse(490, 304, 150, 28, shade)

    // 取っ手
    ctx.setLineWidth(small ? 52 : 42)
    ctx.move(to: CGPoint(x: 668, y: 548))
    ctx.addCurve(to: CGPoint(x: 622, y: 404), control1: CGPoint(x: 812, y: 580), control2: CGPoint(x: 800, y: 392))
    ctx.strokePath()

    // カップ（胴・口・コーヒー）
    ctx.setFillColor(white)
    ctx.move(to: CGPoint(x: 278, y: 590))
    ctx.addCurve(to: CGPoint(x: 420, y: 306), control1: CGPoint(x: 284, y: 430), control2: CGPoint(x: 340, y: 306))
    ctx.addLine(to: CGPoint(x: 560, y: 306))
    ctx.addCurve(to: CGPoint(x: 702, y: 590), control1: CGPoint(x: 640, y: 306), control2: CGPoint(x: 696, y: 430))
    ctx.closePath()
    ctx.fillPath()
    fillEllipse(490, 590, 212, 58, white)
    if small {
        fillEllipse(490, 586, 170, 38, coffee)
    } else {
        fillEllipse(490, 588, 180, 40, coffee)
    }

    // 湯気
    if !small {
        ctx.setAlpha(0.85)
        ctx.setLineWidth(30)
        for (x, y, h): (CGFloat, CGFloat, CGFloat) in [(400, 690, 110), (490, 700, 140), (580, 690, 110)] {
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addCurve(to: CGPoint(x: x, y: y + h), control1: CGPoint(x: x - 50, y: y + h * 0.42), control2: CGPoint(x: x + 50, y: y + h * 0.58))
            ctx.strokePath()
        }
        ctx.setAlpha(1)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try draw(size: 1024).write(to: assets.appendingPathComponent("icon-1024.png"))

// .icns を自分で組み立てる（iconutil は一時フォルダに書くので、sandbox の中で失敗する）。
// 形式：先頭に "icns" と全体の長さ、続けて「種類4文字・長さ・PNG」を並べる。
let kinds: [(String, Int)] = [
    ("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512),
]
func bigEndian(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).bigEndian) { Data($0) } }
var body = Data()
for (kind, size) in kinds {
    let png = draw(size: size)
    body += kind.data(using: .ascii)! + bigEndian(png.count + 8) + png
}
try (Data("icns".utf8) + bigEndian(body.count + 8) + body).write(to: assets.appendingPathComponent("AppIcon.icns"))
print("作成: assets/icon-1024.png・assets/AppIcon.icns")
