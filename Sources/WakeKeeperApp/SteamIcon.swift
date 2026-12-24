import AppKit
import Observation

/// メニューバーのコーヒーの絵。入の間は湯気をゆらし、ひと目で入とわかるようにする。
/// - 絵は湯気の位相をずらしたコマを先に作っておき、タイマーで差し替えるだけにする（負担を小さくする）
/// - 「視差効果を減らす」がオンのときは動かさず、湯気つきの止まった絵にする（切の月とは形で見分けられる）
@Observable
final class SteamAnimator {
    /// 1周のコマ数と、1コマの長さ。1周 = frameCount × interval 秒
    static let frameCount = 8
    static let interval: TimeInterval = 0.25

    private(set) var frame = 0
    private(set) var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wantsRunning = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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
        apply()
    }

    /// いま出す絵
    var image: NSImage {
        reduceMotion ? SteamIcon.still : SteamIcon.frames[frame]
    }

    private func apply() {
        let shouldRun = wantsRunning && !reduceMotion
        if shouldRun, timer == nil {
            let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.frame = (self.frame + 1) % Self.frameCount
            }
            t.tolerance = Self.interval / 2   // まとめて起こせるようにして、電池への負担を減らす
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !shouldRun, let t = timer {
            t.invalidate()
            timer = nil
            frame = 0
        }
    }
}

/// メニューバー用のコーヒーカップの絵（テンプレート画像。明暗はシステムに任せる）
enum SteamIcon {
    static let size = NSSize(width: 18, height: 18)

    static let frames: [NSImage] = (0..<SteamAnimator.frameCount).map {
        make(phase: Double($0) / Double(SteamAnimator.frameCount))
    }

    /// 動かさないときの絵。湯気は見えるように出す
    static let still: NSImage = make(phase: 0)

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
