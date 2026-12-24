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
            // 形で見分けられるように、入は湯気の立つカップ（湯気がゆれる）、切は月にする
            Group {
                if model.isOn {
                    Image(nsImage: model.steam.image)
                } else {
                    Image(systemName: "moon.zzz")
                }
            }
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
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusCard(model: model)

            if let message = model.message {
                Label {
                    Text(message).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }

            DurationSection(model: model)

            Divider()

            OptionRow(
                title: "フタを閉じても眠らせない",
                detail: model.lidReady
                    ? "ふだんはフタを閉じると眠ります。入れると、時間を選んで始めた間は、閉じても動き続けます。"
                    : "ふだんはフタを閉じると眠ります。入れると、時間を選んで始めた間は、閉じても動き続けます。初めて入れるときに管理者のパスワードを聞きます（Mac のスリープの設定を、このアプリが切り替えられるようにするため）。",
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
                title: "画面も明るいままにする",
                detail: "入れると、画面も消えません。切ると、Mac は動いたまま、画面だけ設定どおりに暗くなります。",
                isOn: $model.keepDisplayOn)

            Label {
                Text(SafetyCopy.summary)
            } icon: {
                Image(systemName: "shield.lefthalf.filled")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Mac にログインしたら WakeKeeper を起動", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.checkbox)
                HStack {
                    Button("設定と詳しい説明…") {
                        NSApp.activate(ignoringOtherApps: true)
                        openSettings()
                    }
                    Spacer()
                    Button("終了") { NSApplication.shared.terminate(nil) }
                        .help("終了している間は、Mac はいつもの設定どおりに眠ります。眠らせない時間が残っていれば、次に起動したときに続きから始めます")
                }
            }
            .font(.callout)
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
            // メニューバーと同じく、入は湯気の立つカップにそろえる
            Image(systemName: model.isOn ? "cup.and.heat.waves.fill" : "moon.zzz")
                .font(.system(size: 26))
                .foregroundStyle(model.isOn ? Color.accentColor : .secondary)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isOn ? "Mac を眠らせないでいます" : "Mac はふつうに眠ります")
                    .font(.headline)
                detail
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let power = model.powerText {
                    Text("いまの電源：\(power)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if model.isOn, let reason = model.steam.stillReason {
                    Text(reason)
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
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text("\(AppModel.clock(endAt)) まで（\(AppModel.remaining(until: endAt, now: context.date))）。過ぎたらふつうに眠ります。")
                }
            } else {
                Text("止めるまでずっと。熱や電池が危なくなったときは、自動で止まります。")
            }
            if model.keepWithLidClosed {
                Text(model.endAt == nil ? "フタを閉じても眠りません。" : "フタを閉じても眠りません（時間が過ぎたら、閉じていればそのまま眠ります）。")
            }
        } else if let stopped = model.lastSafetyStop {
            Text(stopped + "。落ち着いたら、もう一度時間を選んでください。")
        } else {
            Text("いつもの設定どおりに眠ります。下で時間を選ぶと、その間は眠らせません。")
        }
    }
}

/// 時間を選ぶところ。押した瞬間に始まる。
struct DurationSection: View {
    let model: AppModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.isOn ? "時間を変える（いま：\(currentTitle)）" : "どのくらい眠らせないでおく？")
                .font(.subheadline.weight(.semibold))
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(AppModel.durationChoices, id: \.0) { title, seconds in
                    let selected = model.isOn && model.chosen == seconds
                    Button { model.start(for: seconds) } label: {
                        HStack(spacing: 3) {
                            if selected { Image(systemName: "checkmark") }
                            Text(title).lineLimit(1)
                        }
                        .fontWeight(selected ? .semibold : .regular)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(selected ? .accentColor : nil)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(model.isOn
                 ? "選び直すと、今からその時間に変わります（「ずっと」なら止めるまで）。"
                 : "押すとすぐ始まります。時間が過ぎると、自動でふつうに戻ります。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.isOn {
                Button { model.stop() } label: {
                    Text("いますぐ止める").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    /// いま選ばれている長さの名前（「4時間」「ずっと」）
    private var currentTitle: String {
        AppModel.durationChoices.first { $0.1 == model.chosen }?.0 ?? "ずっと"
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

/// 自動で止まる条件の文。数字は `SafetyLimits` から作る（値を変えても文がずれないように）。
enum SafetyCopy {
    static let limits = SafetyLimits()
    static var minutes: Int { Int(limits.drainWindow / 60) }

    static var summary: String {
        "本体が熱い・電池が \(limits.lowBatteryPercent)% 未満・\(minutes)分で \(limits.drainPercent)% 以上減った、のどれかになると自動で止まります（電源につないでいるときは熱だけ）。"
    }

    static var conditions: [String] {
        ["本体が熱い（macOS の判定で「\(limits.heat.label)」以上）",
         "電池の残りが \(limits.lowBatteryPercent)% 未満",
         "電池が \(minutes)分で \(limits.drainPercent)% 以上減った"]
    }

    static let note = "電源につないでいるときは、熱だけを見ます。フタが閉じていれば、そのまま眠らせます。自動では再開しないので、落ち着いたらもう一度時間を選んでください。"
}

// MARK: - 設定

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("このアプリでできること") {
                Text("メニューバーの月（切）・湯気の立つカップ（入）のアイコンを押して、Mac を眠らせない時間を選びます。時間が過ぎるか、「いますぐ止める」を押すと、いつもの設定どおりに眠るようになります。")
                    .fixedSize(horizontal: false, vertical: true)
                Text("入の間は、カップの湯気がゆれます。電池で動いているときと、「視差効果を減らす」がオンのときは、湯気を止めて電池の減りを抑えます。")
                    .fixedSize(horizontal: false, vertical: true)
                Text("メニューバーの中の位置は、⌘ キーを押しながらアイコンをドラッグすると変えられます。")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("安全のため自動で止まるとき") {
                ForEach(SafetyCopy.conditions, id: \.self) { Text("・\($0)") }
                Text(SafetyCopy.note)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("フタを閉じても眠らせない") {
                if model.lidReady {
                    Text("準備済みです。パスワードなしで、フタを閉じたときのスリープの設定を切り替えられます。")
                    Text(SleepSwitch.sudoersPath).font(.caption.monospaced()).foregroundStyle(.secondary)
                    Button("準備を取り消す…（パスワードを聞きます）") { model.removeLidSetup() }
                } else {
                    Text("準備がまだです。管理者のパスワードを1回だけ聞き、このアプリが「フタを閉じたときに眠らせない」設定だけを切り替えられるようにします。")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("準備する…") { model.setUpLid() }
                }
            }
            Section("記録") {
                Text("いつ始めて、いつ・なぜ止めたかを残しています。パスワードやネットワーク名は書きません。")
                Button("記録を開く") { NSWorkspace.shared.open(EventLog.url) }
                    .disabled(!FileManager.default.fileExists(atPath: EventLog.url.path))
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }
}
