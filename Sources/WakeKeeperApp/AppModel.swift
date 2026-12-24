import AppKit
import Observation
import ServiceManagement
import WakeCore

/// アプリの状態と操作。15秒おきに「続けるか・やめるか・眠らせるか」を確かめる。
@MainActor
@Observable
final class AppModel {
    // 画面に出す状態
    private(set) var isOn = false {
        didSet { if isOn != oldValue { steam.setRunning(isOn) } }
    }
    /// メニューバーの湯気のアニメーション（入の間だけ動く）
    let steam = SteamAnimator()
    private(set) var endAt: Date?
    /// いま選ばれている長さ（nil は「ずっと」。画面でどのボタンを選んだかを見せる）
    private(set) var chosen: TimeInterval?
    private(set) var lidClosed = false
    private(set) var lidReady = false
    private(set) var message: String?
    /// いまの電源と熱（画面に出す。開いたときと15秒ごとに読み直す）
    private(set) var power: PowerReading? {
        didSet { if let power { steam.setOnBattery(!power.onAC) } }
    }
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
        /// スリープ止めの入・切と期限（入れ替え・再起動・ログインのあとも続けるため）
        static let isOn = "isOn"
        static let endAt = "endAt"
        /// 選んだ長さ（画面でどのボタンを選んだかを、起動し直しても見せるため）
        static let chosen = "chosen"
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

        // 前回「入」のまま終わっていたら、同じ期限で続ける（期限が過ぎていれば「切」）
        let savedEnd = (defaults.object(forKey: Key.endAt) as? Double).map(Date.init(timeIntervalSince1970:))
        switch WakePolicy.resume(wasOn: defaults.bool(forKey: Key.isOn), endAt: savedEnd, now: Date()) {
        case .on(let end):
            start(until: end, length: end == nil ? nil : defaults.object(forKey: Key.chosen) as? Double,
                  resumed: true)
        case .off: saveOn()
        }
        // 「切」で始めるのに、眠らせない設定が残っていれば戻す
        if !isOn, defaults.bool(forKey: Key.weDisabled) { restoreSleep() }

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // 終了・入れ替えでは Mac の設定だけ戻し、「入」の記録は残す（次の起動で続ける）
            MainActor.assumeIsolated { self?.suspend() }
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
        start(until: seconds.map { Date().addingTimeInterval($0) }, length: seconds, resumed: false)
    }

    /// スリープ止めを入れる。`end` が nil なら「ずっと」。`resumed` は起動時に前回の続きを始めるとき。
    private func start(until end: Date?, length: TimeInterval?, resumed: Bool) {
        guard assertion.hold(keepDisplayOn: keepDisplayOn) else {
            message = "スリープ止めを入れられませんでした"
            return
        }
        isOn = true
        chosen = length
        endAt = end
        lidClosed = Lid.isClosed() == true
        drain = DrainTracker()
        message = nil
        lastSafetyStop = nil
        let until = endAt.map { "\(Self.clock($0)) まで" } ?? "ずっと"
        let power = EventLog.describe(Power.read())
        EventLog.write("入\(resumed ? "（起動時に前回の続き）" : "")：\(until)（\(power)）")
        saveOn()
        applyLidSwitch()
    }

    /// スリープ止めをやめ、Mac の設定を元に戻す。
    func stop(reason: String = "手で") {
        if isOn { EventLog.write("切：\(reason)") }
        assertion.release()
        isOn = false
        endAt = nil
        saveOn()
        restoreSleep()
    }

    /// アプリの終了で、スリープ止めと Mac の設定だけ戻す。「入」の記録は消さない。
    private func suspend() {
        if isOn { EventLog.write("アプリの終了（入は残し、次の起動で続ける）") }
        assertion.release()
        restoreSleep()
    }

    /// 今の入・切と期限を残す。
    private func saveOn() {
        defaults.set(isOn, forKey: Key.isOn)
        if let endAt { defaults.set(endAt.timeIntervalSince1970, forKey: Key.endAt) }
        else { defaults.removeObject(forKey: Key.endAt) }
        if let chosen { defaults.set(chosen, forKey: Key.chosen) }
        else { defaults.removeObject(forKey: Key.chosen) }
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
