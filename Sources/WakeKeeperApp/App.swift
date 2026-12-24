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
            Image(systemName: model.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .accessibilityLabel("WakeKeeper: \(model.statusText)")
        }

        Settings {
            SettingsView(model: model)
        }
    }
}

struct MenuView: View {
    @Bindable var model: AppModel

    var body: some View {
        Text(model.statusText)
        if let lid = model.lidText { Text(lid) }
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
        Toggle("画面も消さない", isOn: $model.keepDisplayOn)
        Divider()

        Toggle("ログイン時に起動", isOn: $model.launchAtLogin)
        SettingsLink { Text("設定…") }
        Button("WakeKeeper を終了") { NSApplication.shared.terminate(nil) }
    }
}

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("スリープ止めを自分で切る条件") {
                Text("熱が高い（macOS の判定で「高い」以上）")
                Text("電池の残りが 20% 未満")
                Text("電池が 10分で 10% 以上減った")
                Text("AC 電源のときは熱だけを見ます。フタが閉じていれば、切ったあと眠らせます。また使うときは入れ直してください。")
                    .foregroundStyle(.secondary)
                Text("記録：~/Library/Logs/WakeKeeper.log")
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
    }
}
