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
    /// いま選ばれている長さ（nil は「ずっと」。画面でどのボタンを選んだかを見せる）
    private(set) var chosen: TimeInterval?
    private(set) var lidClosed = false
    private(set) var lidReady = false
    private(set) var message: String?
    /// いまの電源と熱（画面に出す。開いたときと15秒ごとに読み直す）
    private(set) var power: PowerReading?
    /// 最後に自動で切った理由（画面で「なぜ止まったか」を見せる）
    private(set) var lastSafetyStop: String?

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
    /// 戻せなかったことを、もうログに書いたか（15秒ごとのやり直しで同じ行を重ねないため）
    private var loggedRestoreFailure = false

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

    /// ログイン時に起動するか。SMAppService の値は Observation で追えないので、
    /// 持っておいて、変えたあとと開いたときに読み直す（チェックが画面に出ない不具合の対策）。
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            message = nil
        } catch {
            message = "ログイン時の起動を変えられませんでした"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// 電源と熱を短く（例：「電池 63%・熱 ふつう」）
    var powerText: String? { power.map(EventLog.describe) }

    /// パネルを開いたときに電源と熱を読み直す
    func refresh() {
        power = Power.read()
        lidReady = SleepSwitch.isReady()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    static let restoreFailedMessage =
        "フタを閉じたときの設定を元に戻せませんでした。15秒ごとにやり直します。急ぐときは、ターミナルで次を打ってください：sudo pmset -a disablesleep 0"

    /// 「あと 1時間5分」のような残り時間
    static func remaining(until end: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return "あと \(minutes)分" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "あと \(h)時間" : "あと \(h)時間\(m)分"
    }

    static func clock(_ date: Date) -> String {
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
        chosen = seconds
        endAt = seconds.map { Date().addingTimeInterval($0) }
        lidClosed = Lid.isClosed() == true
        drain = DrainTracker()
        message = nil
        lastSafetyStop = nil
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
        restoreSleep()
    }

    /// 「フタを閉じても眠らせない」の準備（管理者のパスワードを1回聞く）。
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
        guard isOn, keepWithLidClosed else { restoreSleep(); return }
        guard lidReady else {
            message = "「フタを閉じても眠らせない」は、準備がまだです"
            return
        }
        // 入れたつもりでも、手で 0 に戻されていれば入れ直す
        if defaults.bool(forKey: Key.weDisabled), SleepSwitch.isDisabled() != false { return }
        if SleepSwitch.set(disabled: true) {
            defaults.set(true, forKey: Key.weDisabled)
            EventLog.write("眠らせない設定（disablesleep 1）を入れた")
        } else {
            EventLog.write("眠らせない設定（disablesleep 1）を入れられなかった")
            message = "フタを閉じたときの設定を入れられませんでした"
        }
    }

    /// このアプリが入れた「眠らせない設定」を外す。入れていなければ触らない。
    @discardableResult
    private func restoreSleep() -> Bool {
        guard defaults.bool(forKey: Key.weDisabled) else { return true }
        if SleepSwitch.set(disabled: false) {
            defaults.set(false, forKey: Key.weDisabled)
            loggedRestoreFailure = false
            if message == Self.restoreFailedMessage { message = nil }
            EventLog.write("眠らせない設定（disablesleep 0）を戻した")
            return true
        }
        if !loggedRestoreFailure {
            EventLog.write("眠らせない設定（disablesleep 0）を戻せなかった（15秒ごとにやり直す）")
            loggedRestoreFailure = true
        }
        message = Self.restoreFailedMessage
        return false
    }

    /// 切のあとも眠らせない設定が残っていたら、戻すのをやり直す。
    /// フタが閉じていれば眠らせる（熱いまま閉じて起きっぱなしにしないため）。
    private func retryRestore() {
        guard defaults.bool(forKey: Key.weDisabled) else { return }
        let restored = restoreSleep()
        if Lid.isClosed() == true {
            if restored { EventLog.write("やり直しで戻せたので眠らせた（pmset sleepnow）") }
            SleepSwitch.sleepNow()
        }
    }

    private func tick() {
        guard isOn else { power = Power.read(); retryRestore(); return }
        let now = Date()
        let power = Power.read()
        self.power = power
        // 入のまま「フタ」を切ったときに戻せていなければ、やり直す
        if !keepWithLidClosed, defaults.bool(forKey: Key.weDisabled) { restoreSleep() }
        drain.add(power, at: now, window: limits.drainWindow)
        if let last = lastOnAC, last != power.onAC {
            EventLog.write("電源：\(power.onAC ? "AC につないだ" : "電池に切り替わった")（\(EventLog.describe(power))）")
        }
        lastOnAC = power.onAC

        // 読めないときは前の値を保つ（誤って「開けた」扱いにしない）
        let closed = Lid.isClosed() ?? lidClosed
        if closed != lidClosed {
            EventLog.write("フタを\(closed ? "閉じた" : "開けた")（\(EventLog.describe(power))）")
            lidClosed = closed
        }

        let state = WakeState(isOn: isOn, endAt: endAt, lidClosed: lidClosed,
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
        case .stopBySafety(let reason):
            let drop = drain.dropInWindow
            stop(reason: "\(reason.label)（\(EventLog.describe(power))・"
                + "直近\(Int(limits.drainWindow / 60))分で \(drop)% 減）")
            lastSafetyStop = "\(reason.label)ため、\(Self.clock(now)) に自動で止めました"
            if lidClosed {
                EventLog.write("眠らせた（pmset sleepnow）")
                SleepSwitch.sleepNow()
            }
        }
    }
}
