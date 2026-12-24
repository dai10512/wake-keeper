import AppKit
import Observation

/// メニューバーのコーヒーの絵。入の間は湯気をゆらし、ひと目で入とわかるようにする。
/// - 絵は湯気の位相をずらしたコマをビットマップで先に作っておき、タイマーで差し替えるだけにする
/// - メニューバーの描き直しは1回およそ10ms かかるため、コマは0.5秒ごとにとどめる（CPU 2〜3%）
/// - 電池で動いている間も止める（電池の減りを抑えるためのアプリなので）
/// - 「視差効果を減らす」がオンのときは動かさず、湯気つきの止まった絵にする（切の月とは形で見分けられる）
@Observable
final class SteamAnimator {
    /// 1周のコマ数と、1コマの長さ。1周 = frameCount × interval 秒
    static let frameCount = 6
    static let interval: TimeInterval = 0.5

    private(set) var frame = 0
    private(set) var reduceMotion = SteamAnimator.systemReduceMotion

    /// 「視差効果を減らす」がオンか。負荷を測るときだけ、起動引数
    /// `-debugIgnoreReduceMotion YES` で無視できる（設定は書き換えない）
    private static var systemReduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !UserDefaults.standard.bool(forKey: "debugIgnoreReduceMotion")
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wantsRunning = false
    private(set) var onBattery = false
    /// いま湯気を動かしているか
    private(set) var animating = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.reduceMotion = Self.systemReduceMotion
            self.apply()
        }
    }

    deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        timer?.invalidate()
    }

    /// 入・切が変わったときに呼ぶ
    func setRunning(_ running: Bool) {
        wantsRunning = running
        wantsRunningObserved = running
        apply()
    }

    /// 電源が変わったときに呼ぶ
    func setOnBattery(_ battery: Bool) {
        guard battery != onBattery else { return }
        onBattery = battery
        apply()
    }

    /// 湯気が止まっている理由（入の間だけ。動いていれば nil）。パネルで、なぜ止まっているかを見せる
    var stillReason: String? {
        guard wantsRunningObserved, !animating else { return nil }
        if reduceMotion { return "「視差効果を減らす」がオンなので、湯気は止めています" }
        if onBattery { return "電池で動いているので、湯気は止めています" }
        return nil
    }
    private var wantsRunningObserved = false

    /// いま出す絵
    var image: NSImage {
        animating ? SteamIcon.frames[frame] : SteamIcon.still
    }

    private func apply() {
        let shouldRun = wantsRunning && !reduceMotion && !onBattery
        if shouldRun, timer == nil {
            let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.frame = (self.frame + 1) % Self.frameCount
            }
            t.tolerance = Self.interval / 2   // まとめて起こせるようにして、電池への負担を減らす
            RunLoop.main.add(t, forMode: .common)
            timer = t
            animating = true
        } else if !shouldRun, let t = timer {
            t.invalidate()
            timer = nil
            frame = 0
            animating = false
        }
    }
}

/// メニューバー用のコーヒーカップの絵（テンプレート画像。明暗はシステムに任せる）
enum SteamIcon {
    static let size = NSSize(width: 18, height: 18)

    static let frames: [NSImage] = (0..<SteamAnimator.frameCount).map {
        rasterize(make(phase: Double($0) / Double(SteamAnimator.frameCount)))
    }

    /// 動かさないときの絵。湯気は見えるように出す
    static let still: NSImage = rasterize(make(phase: 0))

    /// 毎コマ線を描き直さないよう、1倍・2倍のビットマップにしておく
    static func rasterize(_ vector: NSImage) -> NSImage {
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
        image.isTemplate = true
        return image
    }

    /// phase は 0〜1。湯気の波を上へ流す
    static func make(phase: Double) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            // 受け皿
            let saucer = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1, width: 15, height: 1.6),
                                      xRadius: 0.8, yRadius: 0.8)
            saucer.fill()

            // カップ（上が広い台形を丸める）
            let cup = NSBezierPath()
            cup.move(to: NSPoint(x: 3, y: 9.5))
            cup.line(to: NSPoint(x: 13, y: 9.5))
            cup.curve(to: NSPoint(x: 10.5, y: 3.2),
                      controlPoint1: NSPoint(x: 13, y: 6), controlPoint2: NSPoint(x: 12, y: 3.2))
            cup.line(to: NSPoint(x: 5.5, y: 3.2))
            cup.curve(to: NSPoint(x: 3, y: 9.5),
                      controlPoint1: NSPoint(x: 4, y: 3.2), controlPoint2: NSPoint(x: 3, y: 6))
            cup.close()
            cup.fill()

            // 取っ手
            let handle = NSBezierPath()
            handle.lineWidth = 1.3
            handle.move(to: NSPoint(x: 12.6, y: 8.6))
            handle.curve(to: NSPoint(x: 11.8, y: 5),
                         controlPoint1: NSPoint(x: 16.2, y: 8.8), controlPoint2: NSPoint(x: 15.6, y: 4.6))
            handle.stroke()

            // 湯気 3本。位相をずらして、下から上へゆれが流れるように見せる
            for (i, x) in [4.9, 8.0, 11.1].enumerated() {
                let path = NSBezierPath()
                path.lineWidth = 1.0
                path.lineCapStyle = .round
                let bottom = 11.0, top = i == 1 ? 17.2 : 16.2
                let steps = 12
                for s in 0...steps {
                    let y = bottom + (top - bottom) * Double(s) / Double(steps)
                    let t = (y - bottom) / 5.0 - phase - Double(i) * 0.33
                    let dx = 0.75 * sin(2 * .pi * t)
                    let p = NSPoint(x: x + dx, y: y)
                    s == 0 ? path.move(to: p) : path.line(to: p)
                }
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
