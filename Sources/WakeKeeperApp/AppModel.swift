import AppKit
import Observation
import ServiceManagement
import WakeCore

/// アプリの状態と操作。15秒おきに「続けるか・やめるか・眠らせるか」を確かめる。
@MainActor
@Observable
final class AppModel {
    // 画面に出す状態
    private(set) var isOn = false
    private(set) var endAt: Date?
    private(set) var lidClosed = false
    /// 熱・電池のために眠らせて、フタを開ける・電源につなぐのを待っている理由
    private(set) var pausedReason: SafetyReason?
    private(set) var lidReady = false
    private(set) var message: String?

    // 設定（UserDefaults に残す）
    var keepWithLidClosed: Bool {
        didSet { defaults.set(keepWithLidClosed, forKey: Key.keepLid); applyLidSwitch() }
    }
    var keepDisplayOn: Bool {
        didSet {
            defaults.set(keepDisplayOn, forKey: Key.display)
            if isOn { assertion.hold(keepDisplayOn: keepDisplayOn) }
        }
    }

    static let durationChoices: [(String, TimeInterval?)] = [
        ("30分", 1800), ("1時間", 3600), ("2時間", 7200), ("4時間", 14400), ("ずっと", nil),
    ]

    private enum Key {
        static let keepLid = "keepWithLidClosed"
        static let display = "keepDisplayOn"
        /// このアプリが「眠らせない設定」を入れたままか（異常終了のあと、次の起動で戻すため）
        static let weDisabled = "weDisabledSleep"
    }

    private let defaults = UserDefaults.standard
    private let assertion = IdleAssertion()
    private var timer: Timer?
    private var drain = DrainTracker()
    private let limits = SafetyLimits()
    /// 前回の電源（切り替わりをログに残すため）
    private var lastOnAC: Bool?

    init() {
        keepWithLidClosed = defaults.bool(forKey: Key.keepLid)
        keepDisplayOn = defaults.bool(forKey: Key.display)
        lidReady = SleepSwitch.isReady()

        // 前回、眠らせない設定を入れたまま終わっていたら、まず戻す
        if defaults.bool(forKey: Key.weDisabled) { restoreSleep() }

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop(reason: "アプリの終了") }
        }
    }

    // MARK: 表示

    var statusText: String {
        guard isOn else { return "スリープ止め：切" }
        var text = "スリープ止め：入"
        if let endAt { text += "（\(Self.clock(endAt)) まで）" } else { text += "（ずっと）" }
        return text
    }

    var lidText: String? {
        guard isOn else { return nil }
        if let pausedReason {
            return "\(pausedReason.label)ので眠らせました（フタを開ける・電源につなぐと戻ります）"
        }
        guard keepWithLidClosed, lidClosed else { return nil }
        return "フタを閉じています。熱と電池が危なくなったら眠ります"
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
                message = nil
            } catch {
                message = "ログイン時の起動を変えられませんでした"
            }
        }
    }

    private static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "H:mm"
        return f.string(from: date)
    }

    // MARK: 操作

    /// スリープ止めを入れる。`seconds` が nil なら「ずっと」。
    func start(for seconds: TimeInterval?) {
        guard assertion.hold(keepDisplayOn: keepDisplayOn) else {
            message = "スリープ止めを入れられませんでした"
            return
        }
        isOn = true
        endAt = seconds.map { Date().addingTimeInterval($0) }
        pausedReason = nil
        lidClosed = Lid.isClosed() == true
        drain = DrainTracker()
        message = nil
        let until = endAt.map { "\(Self.clock($0)) まで" } ?? "ずっと"
        let power = EventLog.describe(Power.read())
        EventLog.write("入：\(until)（\(power)）")
        applyLidSwitch()
    }

    /// スリープ止めをやめ、Mac の設定を元に戻す。
    func stop(reason: String = "手で") {
        if isOn { EventLog.write("切：\(reason)") }
        assertion.release()
        isOn = false
        endAt = nil
        pausedReason = nil
        restoreSleep()
    }

    /// 「フタを閉じても起こしておく」の準備（管理者のパスワードを1回聞く）。
    func setUpLid() {
        lidReady = SleepSwitch.install()
        message = lidReady ? nil : "準備できませんでした（パスワードの入力をやめた、など）"
        if lidReady { applyLidSwitch() } else { keepWithLidClosed = false }
    }

    func removeLidSetup() {
        keepWithLidClosed = false
        if SleepSwitch.uninstall() { lidReady = SleepSwitch.isReady() }
    }

    // MARK: 中身

    /// 「入」かつ「フタを閉じても」のときだけ、眠らせない設定を入れる。それ以外は戻す。
    private func applyLidSwitch() {
        guard isOn, keepWithLidClosed, pausedReason == nil else { restoreSleep(); return }
        guard lidReady else {
            message = "「フタを閉じても起こしておく」は、準備がまだです"
            return
        }
        guard !defaults.bool(forKey: Key.weDisabled) else { return }
        if SleepSwitch.set(disabled: true) {
            defaults.set(true, forKey: Key.weDisabled)
            EventLog.write("眠らせない設定（disablesleep 1）を入れた")
        } else {
            EventLog.write("眠らせない設定（disablesleep 1）を入れられなかった")
            message = "フタを閉じたときの設定を入れられませんでした"
        }
    }

    /// このアプリが入れた「眠らせない設定」を外す。入れていなければ触らない。
    private func restoreSleep() {
        guard defaults.bool(forKey: Key.weDisabled) else { return }
        if SleepSwitch.set(disabled: false) {
            defaults.set(false, forKey: Key.weDisabled)
            EventLog.write("眠らせない設定（disablesleep 0）を戻した")
        } else {
            EventLog.write("眠らせない設定（disablesleep 0）を戻せなかった")
            message = "眠らせない設定を戻せませんでした。ターミナルで sudo pmset -a disablesleep 0"
        }
    }

    private func tick() {
        guard isOn else { return }
        let now = Date()
        let power = Power.read()
        drain.add(power, at: now, window: limits.drainWindow)
        if let last = lastOnAC, last != power.onAC {
            EventLog.write("電源：\(power.onAC ? "AC につないだ" : "電池に切り替わった")（\(EventLog.describe(power))）")
        }
        lastOnAC = power.onAC

        let closed = Lid.isClosed() == true
        if closed != lidClosed {
            EventLog.write("フタを\(closed ? "閉じた" : "開けた")（\(EventLog.describe(power))）")
            lidClosed = closed
        }

        let state = WakeState(isOn: isOn, endAt: endAt, keepWithLidClosed: keepWithLidClosed,
                              lidClosed: lidClosed, paused: pausedReason != nil,
                              power: power, drop: drain.dropInWindow)
        switch WakePolicy.decide(state, now: now, limits: limits) {
        case .keep:
            break
        case .stopByTimer:
            stop(reason: "期限が来た")
        case .stopAndSleepByLid:
            stop(reason: "フタを閉じたまま期限が来た")
            EventLog.write("眠らせた（pmset sleepnow）")
            SleepSwitch.sleepNow()
        case .pauseAndSleep(let reason):
            // スリープ止めは入のまま。眠らせない設定だけ戻して眠らせる
            pausedReason = reason
            EventLog.write("眠らせた：\(reason.label)（\(EventLog.describe(power))・"
                + "直近\(Int(limits.drainWindow / 60))分で \(drain.dropInWindow)% 減）")
            restoreSleep()
            SleepSwitch.sleepNow()
        case .resume:
            EventLog.write("戻した：\(lidClosed ? "電源につないだ" : "フタを開けた")（\(EventLog.describe(power))）")
            pausedReason = nil
            drain = DrainTracker()
            applyLidSwitch()
        }
    }
}
