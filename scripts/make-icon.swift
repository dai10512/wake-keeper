// ロゴを描き、assets/ に PNG（1024）と AppIcon.icns を作る。
//   swift scripts/make-icon.swift
// 図柄：朝焼けの色の角丸の中に、開いた目（起きている）。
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
    ctx.setFillColor(NSColor.black.cgColor)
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
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setStrokeColor(white)
    ctx.setFillColor(white)

    // 開いた目（起きている）
    let left = CGPoint(x: 222, y: 470), right = CGPoint(x: 802, y: 470)
    ctx.setLineWidth(54)
    ctx.move(to: left)
    ctx.addQuadCurve(to: right, control: CGPoint(x: 512, y: 470 + 330))
    ctx.addQuadCurve(to: left, control: CGPoint(x: 512, y: 470 - 330))
    ctx.closePath()
    ctx.strokePath()
    ctx.fillEllipse(in: CGRect(x: 512 - 92, y: 470 - 92, width: 184, height: 184))

    // まつ毛の代わりの3本の線（ぱっちり）
    ctx.setAlpha(0.6)
    ctx.setLineWidth(40)
    for degrees: CGFloat in [60, 90, 120] {
        let a = degrees * .pi / 180
        let c = CGPoint(x: 512, y: 430)
        ctx.move(to: CGPoint(x: c.x + 300 * cos(a), y: c.y + 300 * sin(a)))
        ctx.addLine(to: CGPoint(x: c.x + 370 * cos(a), y: c.y + 370 * sin(a)))
        ctx.strokePath()
    }
    ctx.setAlpha(1)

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
