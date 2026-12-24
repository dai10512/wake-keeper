import AppKit

/// メニューバーのコーヒーカップの絵。動きではなく色で入・切を見分ける。
/// - 入：オレンジに塗ったカップと湯気（色つき。明るい・暗いメニューバーのどちらでも見える色）
/// - 切：線だけの透けたカップと湯気（テンプレート画像。明暗はシステムに任せる）
enum CupIcon {
    static let size = NSSize(width: 18, height: 18)
    static let orange = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.0, alpha: 1)

    static let on: NSImage = rasterize(make(filled: true), template: false)
    static let off: NSImage = rasterize(make(filled: false), template: true)

    /// パネル用の大きい絵（メニューバーと同じ図柄）
    static let panelOn: NSImage = rasterize(make(filled: true), template: false, side: 32)
    static let panelOff: NSImage = rasterize(make(filled: false), template: true, side: 32)

    /// 毎回線を描き直さないよう、1倍・2倍のビットマップにしておく
    static func rasterize(_ vector: NSImage, template: Bool, side: CGFloat = 18) -> NSImage {
        let size = NSSize(width: side, height: side)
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

    /// アプリのロゴ（scripts/make-icon.swift）と同じ線を、1024 の座標のまま縮めて描く。
    /// 受け皿・取っ手・胴・口・湯気の位置と曲線は make-icon.swift と同じ数字にしている（変えるときは両方）。
    /// 入も切も湯気を描いて、位置と形をそろえる（切だけ下に偏らないように）。
    static func make(filled: Bool) -> NSImage {
        NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            // ロゴの図柄（x 220〜822・y 200〜835 ほど）を 18pt の枠に収める
            let k: CGFloat = 17.2 / 640
            ctx.translateBy(x: 9 - 516 * k, y: 0.4 - 198 * k)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: 0, y: -22)   // make-icon.swift の大きいサイズと同じずらし

            let color = (filled ? orange : NSColor.black).cgColor
            ctx.setFillColor(color)
            ctx.setStrokeColor(color)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGRect {
                CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)
            }
            func clear(_ draw: () -> Void) {
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                draw()
                ctx.restoreGState()
            }

            // 受け皿（ふちの厚みごと1色で塗り、カップの影の楕円を抜いて足もとを見せる）
            ctx.fillEllipse(in: ellipse(512, 284, 292, 60))
            ctx.fill(CGRect(x: 220, y: 284, width: 584, height: 16))
            ctx.fillEllipse(in: ellipse(512, 300, 292, 60))
            clear { ctx.fillEllipse(in: ellipse(490, 304, 160, 34)) }

            // 取っ手
            ctx.setLineWidth(46)
            ctx.move(to: CGPoint(x: 668, y: 548))
            ctx.addCurve(to: CGPoint(x: 622, y: 404), control1: CGPoint(x: 812, y: 580), control2: CGPoint(x: 800, y: 392))
            ctx.strokePath()

            // カップの胴
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 278, y: 590))
            body.addCurve(to: CGPoint(x: 420, y: 306), control1: CGPoint(x: 284, y: 430), control2: CGPoint(x: 340, y: 306))
            body.addLine(to: CGPoint(x: 560, y: 306))
            body.addCurve(to: CGPoint(x: 702, y: 590), control1: CGPoint(x: 640, y: 306), control2: CGPoint(x: 696, y: 430))
            body.closeSubpath()
            let rim = ellipse(490, 590, 212, 58)
            let coffee = ellipse(490, 588, 180, 40)

            if filled {
                // 入：胴と口を塗り、コーヒーの面を抜く
                clear { ctx.addPath(body); ctx.fillPath() }   // 取っ手の付け根を胴の形で切る
                ctx.addPath(body); ctx.fillPath()
                ctx.fillEllipse(in: rim)
                clear { ctx.fillEllipse(in: coffee) }
            } else {
                // 切：中を抜いて、線だけのカップにする
                clear { ctx.addPath(body); ctx.fillPath(); ctx.fillEllipse(in: ellipse(490, 590, 230, 76)) }
                // 胴は上の辺を閉じず、端を口の輪の内側で切る（丸い端と口の線が重なると、口の左右が団子になる）
                ctx.saveGState()
                ctx.setLineCap(.butt)
                ctx.setLineWidth(38)
                ctx.move(to: CGPoint(x: 278, y: 570))
                ctx.addCurve(to: CGPoint(x: 420, y: 306), control1: CGPoint(x: 284, y: 430), control2: CGPoint(x: 340, y: 306))
                ctx.addLine(to: CGPoint(x: 560, y: 306))
                ctx.addCurve(to: CGPoint(x: 702, y: 570), control1: CGPoint(x: 640, y: 306), control2: CGPoint(x: 696, y: 430))
                ctx.strokePath()
                ctx.restoreGState()
                // 口は線で引かず、外の楕円を塗って内の楕円を抜く（開口の高さを 4px ほど残す）
                ctx.fillEllipse(in: ellipse(490, 590, 230, 76))
                clear { ctx.fillEllipse(in: ellipse(490, 590, 174, 36)) }
            }

            // 湯気（ロゴと同じ S 字。細いと消えるのでロゴの 30 より太く、口とくっつかないよう下端を少し上げる）
            ctx.setLineWidth(36)
            for (x, y, h): (CGFloat, CGFloat, CGFloat) in [(400, 700, 100), (490, 710, 130), (580, 700, 100)] {
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addCurve(to: CGPoint(x: x, y: y + h),
                             control1: CGPoint(x: x - 50, y: y + h * 0.42), control2: CGPoint(x: x + 50, y: y + h * 0.58))
                ctx.strokePath()
            }
            return true
        }
    }
}
