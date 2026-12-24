import AppKit
import SwiftUI
@main
struct ShotsMain {
    @MainActor static func main() {
        let app = NSApplication.shared; app.setActivationPolicy(.regular)
        let d = Shooter {
            let off = AppModel(); off.stop()
            let on = AppModel(); on.start(for: 7200)
            return [("panel-off", AnyView(PanelView(model: off).background(Color(nsColor: .windowBackgroundColor)))),
                    ("panel-on", AnyView(PanelView(model: on).background(Color(nsColor: .windowBackgroundColor)))),
                    ("settings", AnyView(SettingsView(model: on).frame(height: 700)))]
        }
        app.delegate = d; app.run()
    }
}
