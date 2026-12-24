import SwiftUI
import WakeCore

/// メニューバーに常駐するアプリ。Dock には出さない（Info.plist の LSUIElement）。
/// メニューの項目に詰め込まず、説明つきの小さなパネルを開く。
@main
struct WakeKeeperApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
        } label: {
            Image(systemName: model.isOn ? "cup.and.saucer.fill" : "cup.and.saucer")
                .accessibilityLabel("WakeKeeper: \(model.statusText)")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model)
        }
    }
}

// MARK: - パネル

struct PanelView: View {
    @Bindable var model: AppModel
    @State private var showSafety = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusCard(model: model)

            if let message = model.message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DurationSection(model: model)

            Divider()

            OptionRow(
                title: "フタを閉じても起こしておく",
                detail: model.lidReady
                    ? "ふだんはフタを閉じると眠ります。入れると、閉じても動き続けます。"
                    : "ふだんはフタを閉じると眠ります。入れると、閉じても動き続けます。初めてのときだけ、管理者のパスワードを聞きます。",
                isOn: Binding(
                    get: { model.keepWithLidClosed },
                    set: { on in
                        if on && !model.lidReady {
                            model.setUpLid()
                            if model.lidReady { model.keepWithLidClosed = true }
                        } else {
                            model.keepWithLidClosed = on
                        }
                    }))

            OptionRow(
                title: "画面も消さない",
                detail: "切っておくと、Mac は起きたまま、画面だけ設定どおりに暗くなります。",
                isOn: $model.keepDisplayOn)

            DisclosureGroup(isExpanded: $showSafety) {
                SafetyText()
                    .padding(.top, 4)
            } label: {
                Label("安全のため自動で止まるとき", systemImage: "shield.lefthalf.filled")
                    .font(.callout)
            }

            Divider()

            HStack {
                Toggle("ログイン時に起動", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.launchAtLogin = $0 }))
                    .toggleStyle(.checkbox)
                    .font(.callout)
                Spacer()
                SettingsLink { Text("設定…") }
                Button("終了") { NSApplication.shared.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { model.refresh() }
    }
}

/// いまの状態を、ひと目でわかる形で出す。
struct StatusCard: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: model.isOn ? "cup.and.saucer.fill" : "moon.zzz")
                .font(.system(size: 26))
                .foregroundStyle(model.isOn ? Color.accentColor : .secondary)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.isOn ? "Mac を起こしています" : "ふつうに眠ります")
                    .font(.headline)
                detail
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let power = model.powerText {
                    Text("いま：\(power)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var detail: some View {
        if model.isOn {
            if let endAt = model.endAt {
                Text("\(AppModel.clock(endAt)) まで（あと \(endAt, style: .relative)）。過ぎたら、Mac の設定どおりに眠るようになります。")
            } else {
                Text("止めるまでずっと。熱や電池が危なくなったら、自動で止まります。")
            }
            if model.keepWithLidClosed && model.lidClosed {
                Text("フタが閉じていますが、起こしたままにしています。")
            }
        } else if let stopped = model.lastSafetyStop {
            Text(stopped + "。落ち着いたら、もう一度選んでください。")
        } else {
            Text("Mac は、いつもの設定どおりに眠ります。下で時間を選ぶと、その間は眠らせません。")
        }
    }
}

/// 時間を選ぶところ。選んだ瞬間に始まる。
struct DurationSection: View {
    let model: AppModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.isOn ? "時間を変える" : "どのくらい起こしておく？")
                .font(.subheadline.weight(.semibold))
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(AppModel.durationChoices, id: \.0) { title, seconds in
                    Button(title) { model.start(for: seconds) }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .frame(maxWidth: .infinity)
                }
            }
            Text(model.isOn
                 ? "選び直すと、今からその時間に変わります。"
                 : "押すとすぐ始まります。時間が過ぎると、自動でふつうに戻ります。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if model.isOn {
                Button(role: .destructive) { model.stop() } label: {
                    Text("いますぐ止める").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
    }
}

/// 見出しと説明つきのスイッチ。
struct OptionRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

/// 自動で止まる条件の説明（パネルと設定で同じ文を使う）。
struct SafetyText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("次のどれかになると、起こすのをやめます。")
            Text("・本体が熱い（macOS の判定で「高い」以上）")
            Text("・電池の残りが 20% 未満")
            Text("・電池が 10分で 10% 以上減った")
            Text("電源につないでいるときは、熱だけを見ます。フタが閉じていれば、そのまま眠らせます。自動では再開しないので、落ち着いたらもう一度時間を選んでください。")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
    }
}

// MARK: - 設定

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("安全のため自動で止まるとき") {
                SafetyText()
            }
            Section("フタを閉じても起こしておく") {
                if model.lidReady {
                    Text("準備済みです。管理者のパスワードなしで、フタを閉じたときの設定を切り替えられます。")
                    Text(SleepSwitch.sudoersPath).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Button("準備を取り消す…") { model.removeLidSetup() }
                } else {
                    Text("準備がまだです。管理者のパスワードを1回だけ聞きます。")
                    Button("準備する…") { model.setUpLid() }
                }
            }
            Section("記録") {
                Text("いつ起こし始め、いつ・なぜ止めたかを残しています。パスワードやネットワーク名は書きません。")
                Button("記録を開く") { NSWorkspace.shared.open(EventLog.url) }
                    .disabled(!FileManager.default.fileExists(atPath: EventLog.url.path))
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
    }
}
