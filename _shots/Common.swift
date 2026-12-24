import AppKit
import SwiftUI

/// README 用：画面をふつうの窓に出して、画像に書き出す（一時ブランチだけ）
@MainActor
final class Shooter: NSObject, NSApplicationDelegate {
    let make: () -> [(String, AnyView)]
    var windows: [(String, NSWindow)] = []
    init(_ make: @escaping () -> [(String, AnyView)]) { self.make = make }
    func applicationDidFinishLaunching(_ n: Notification) {
        for (name, view) in make() {
            let host = NSHostingView(rootView: view)
            let size = host.fittingSize
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
                             styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
            w.appearance = NSAppearance(named: .aqua)
            w.contentView = host; w.makeKeyAndOrderFront(nil)
            windows.append((name, w))
        }
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { MainActor.assumeIsolated { self.shoot() } }
    }
    func shoot() {
        let dir = ProcessInfo.processInfo.environment["SHOT_DIR"]!
        for (name, w) in windows {
            let v = w.contentView!
            let b = v.bounds
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = b.size
            v.cacheDisplay(in: b, to: rep)
            try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name)_view.png"))
            w.orderFrontRegardless()
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-l\(w.windowNumber)", "\(dir)/\(name)_window.png"]
            try? p.run(); p.waitUntilExit()
            print(name, b.size, "screencapture", p.terminationStatus)
        }
        exit(0)
    }
}
