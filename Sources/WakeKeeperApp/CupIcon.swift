import AppKit

/// メニューバーのコーヒーカップの絵。動きではなく色で入・切を見分ける。
/// - 入：オレンジに塗ったカップと湯気（色つき。明るい・暗いメニューバーのどちらでも見える色）
/// - 切：線だけの透けたカップ、湯気なし（テンプレート画像。明暗はシステムに任せる）
enum CupIcon {
    static let size = NSSize(width: 18, height: 18)
    static let orange = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.0, alpha: 1)

    static let on: NSImage = rasterize(make(filled: true), template: false)
    static let off: NSImage = rasterize(make(filled: false), template: true)

    /// 毎回線を描き直さないよう、1倍・2倍のビットマップにしておく
    static func rasterize(_ vector: NSImage, template: Bool) -> NSImage {
        let image = NSImage(size: size)
        for scale in [1, 2] {
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            vector.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        image.isTemplate = template
        return image
    }

    static func make(filled: Bool) -> NSImage {
        NSImage(size: size, flipped: false) { _ in
            let color = filled ? orange : NSColor.black
            color.setFill()
            color.setStroke()

            // 受け皿
            let saucer = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1, width: 15, height: 1.6),
                                      xRadius: 0.8, yRadius: 0.8)
            saucer.fill()

            // カップ（上が広い台形を丸める）。切は線だけ
            let inset: CGFloat = filled ? 0 : 0.6
            let cup = NSBezierPath()
            cup.move(to: NSPoint(x: 3 + inset, y: 9.5 - inset))
            cup.line(to: NSPoint(x: 13 - inset, y: 9.5 - inset))
            cup.curve(to: NSPoint(x: 10.5 - inset / 2, y: 3.2 + inset),
                      controlPoint1: NSPoint(x: 13 - inset, y: 6), controlPoint2: NSPoint(x: 12 - inset, y: 3.2 + inset))
            cup.line(to: NSPoint(x: 5.5 + inset / 2, y: 3.2 + inset))
            cup.curve(to: NSPoint(x: 3 + inset, y: 9.5 - inset),
                      controlPoint1: NSPoint(x: 4 + inset, y: 3.2 + inset), controlPoint2: NSPoint(x: 3 + inset, y: 6))
            cup.close()
            if filled {
                cup.fill()
            } else {
                cup.lineWidth = 1.2
                cup.lineJoinStyle = .round
                cup.stroke()
            }

            // 取っ手
            let handle = NSBezierPath()
            handle.lineWidth = 1.3
            handle.move(to: NSPoint(x: 12.6, y: 8.6))
            handle.curve(to: NSPoint(x: 11.8, y: 5),
                         controlPoint1: NSPoint(x: 16.2, y: 8.8), controlPoint2: NSPoint(x: 15.6, y: 4.6))
            handle.stroke()

            // 湯気 3本（入だけ）
            guard filled else { return true }
            for (i, x) in [4.9, 8.0, 11.1].enumerated() {
                let path = NSBezierPath()
                path.lineWidth = 1.0
                path.lineCapStyle = .round
                let bottom = 11.0, top = i == 1 ? 17.2 : 16.2
                let steps = 12
                for s in 0...steps {
                    let y = bottom + (top - bottom) * Double(s) / Double(steps)
                    let t = (y - bottom) / 5.0 - Double(i) * 0.33
                    let p = NSPoint(x: x + 0.75 * sin(2 * .pi * t), y: y)
                    s == 0 ? path.move(to: p) : path.line(to: p)
                }
                path.stroke()
            }
            return true
        }
    }
}
