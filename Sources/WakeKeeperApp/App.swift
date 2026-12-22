import SwiftUI
import WakeCore

/// メニューバーに常駐するアプリ。Dock には出さない（Info.plist の LSUIElement）。
@main
struct WakeKeeperApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            Image(nsImage: Self.icon(isOn: model.isOn, lidActive: model.lidActive))
                .accessibilityLabel("WakeKeeper: \(model.statusText)")
        }

        Settings {
            SettingsView(model: model)
        }
    }

    /// メニューバーのアイコン。
    /// 切：白黒の線、入：白黒の塗り、フタを閉じても眠らない設定が入っている：オレンジの塗り。
    static func icon(isOn: Bool, lidActive: Bool) -> NSImage {
        let name = isOn ? "cup.and.saucer.fill" : "cup.and.saucer"
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
        guard lidActive else {
            base.isTemplate = true
            return base
        }
        let colored = base.withSymbolConfiguration(.init(paletteColors: [.systemOrange])) ?? base
        colored.isTemplate = false
        return colored
    }
}

struct MenuView: View {
    @Bindable var model: AppModel

    var body: some View {
        Text(model.statusText)
        if let lid = model.lidText {
            Text(lid)
        } else if model.lidActive {
            Text("フタを閉じても眠りません（閉じて\(Self.label(model.lidMinutes))まで）")
        }
        if let message = model.message { Text("⚠️ \(message)") }
        Divider()

        Menu(model.isOn ? "時間を変える" : "スリープを止める") {
            ForEach(AppModel.durationChoices, id: \.0) { title, seconds in
                Button(title) { model.start(for: seconds) }
            }
        }
        if model.isOn {
            Button("スリープ止めをやめる") { model.stop() }
        }
        Divider()

        if model.lidReady {
            Toggle("フタを閉じても起こしておく", isOn: $model.keepWithLidClosed)
        } else {
            Button("フタを閉じても起こしておく（準備する…）") {
                model.setUpLid()
                if model.lidReady { model.keepWithLidClosed = true }
            }
        }
        Picker("フタを閉じてから切るまで", selection: $model.lidMinutes) {
            ForEach(AppModel.lidChoices, id: \.self) { m in
                Text(Self.label(m)).tag(m)
            }
            if !AppModel.lidChoices.contains(model.lidMinutes) {
                Text("\(Self.label(model.lidMinutes))（自分で決めた時間）").tag(model.lidMinutes)
            }
        }
        Toggle("画面も消さない", isOn: $model.keepDisplayOn)
        Divider()

        Toggle("ログイン時に起動", isOn: $model.launchAtLogin)
        SettingsLink { Text("設定…（時間を自分で決める）") }
        Button("WakeKeeper を終了") { NSApplication.shared.terminate(nil) }
    }

    static func label(_ minutes: Int) -> String {
        if minutes % 60 == 0 { return "\(minutes / 60)時間" }
        if minutes > 60 { return "\(minutes / 60)時間\(minutes % 60)分" }
        return "\(minutes)分"
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var text = ""

    var body: some View {
        Form {
            Section("フタを閉じてから切るまで") {
                HStack {
                    TextField("分", text: $text)
                        .frame(width: 70)
                        .onSubmit(apply)
                    Text("分")
                    Button("決める", action: apply)
                }
                Text("今：\(MenuView.label(model.lidMinutes))（1分〜24時間）")
                    .foregroundStyle(.secondary)
            }
            Section("フタを閉じても起こしておく") {
                if model.lidReady {
                    Text("準備済み（\(SleepSwitch.sudoersPath)）")
                    Button("準備を取り消す…") { model.removeLidSetup() }
                } else {
                    Text("準備がまだです。管理者のパスワードを1回だけ聞きます。")
                    Button("準備する…") { model.setUpLid() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .onAppear { text = String(model.lidMinutes) }
    }

    private func apply() {
        guard let m = Int(text.trimmingCharacters(in: .whitespaces)) else { return }
        model.lidMinutes = WakePolicy.clampLidMinutes(m)
        text = String(model.lidMinutes)
    }
}
