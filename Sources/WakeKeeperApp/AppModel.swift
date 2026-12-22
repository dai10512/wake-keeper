import AppKit
import Observation
import ServiceManagement
import WakeCore

/// アプリの状態と操作。15秒おきに「続けるか・やめるか」を確かめる。
@MainActor
@Observable
final class AppModel {
    // 画面に出す状態
    private(set) var isOn = false
    private(set) var endAt: Date?
    private(set) var lidClosedSince: Date?
    private(set) var lidReady = false
    private(set) var message: String?
    /// フタを閉じても眠らない設定（disablesleep 1）を、このアプリが入れているか
    private(set) var lidActive = false

    // 設定（UserDefaults に残す）
    var keepWithLidClosed: Bool {
        didSet { defaults.set(keepWithLidClosed, forKey: Key.keepLid); applyLidSwitch() }
    }
    var lidMinutes: Int {
        didSet { defaults.set(lidMinutes, forKey: Key.lidMinutes) }
    }
    var keepDisplayOn: Bool {
        didSet {
            defaults.set(keepDisplayOn, forKey: Key.display)
            if isOn { assertion.hold(keepDisplayOn: keepDisplayOn) }
        }
    }

    static let lidChoices = [30, 60, 120]
    static let durationChoices: [(String, TimeInterval?)] = [
        ("30分", 1800), ("1時間", 3600), ("2時間", 7200), ("4時間", 14400), ("ずっと", nil),
    ]

    private enum Key {
        static let keepLid = "keepWithLidClosed"
        static let lidMinutes = "lidMinutes"
        static let display = "keepDisplayOn"
        /// このアプリが「眠らせない設定」を入れたままか（異常終了のあと、次の起動で戻すため）
        static let weDisabled = "weDisabledSleep"
        /// スリープ止めの入・切と期限（再起動・ログインのあとも続けるため）
        static let isOn = "isOn"
        static let endAt = "endAt"
    }

    private let defaults = UserDefaults.standard
    private let assertion = IdleAssertion()
    private var timer: Timer?

    init() {
        defaults.register(defaults: [Key.lidMinutes: 60])
        keepWithLidClosed = defaults.bool(forKey: Key.keepLid)
        lidMinutes = WakePolicy.clampLidMinutes(defaults.integer(forKey: Key.lidMinutes))
        keepDisplayOn = defaults.bool(forKey: Key.display)
        lidReady = SleepSwitch.isReady()
        lidActive = defaults.bool(forKey: Key.weDisabled)

        // 前回「入」のまま終わっていたら、同じ期限で続ける（期限が過ぎていれば「切」）
        let savedEnd = defaults.object(forKey: Key.endAt) as? Double
        switch WakePolicy.resume(wasOn: defaults.bool(forKey: Key.isOn),
                                 endAt: savedEnd.map(Date.init(timeIntervalSince1970:)), now: Date()) {
        case .on(let end): start(until: end)
        case .off: saveOn()
        }
        // 「切」で始めるのに、眠らせない設定が残っていれば戻す
        if !isOn { restoreSleep() }

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // 終了・再起動では、Mac の設定だけ戻し、「入」の記録は残す（次の起動で続ける）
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

    var lidText: String? {
        guard isOn, keepWithLidClosed, let closed = lidClosedSince else { return nil }
        let at = closed.addingTimeInterval(TimeInterval(lidMinutes * 60))
        return "フタを閉じています。\(Self.clock(at)) に眠ります"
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
        start(until: seconds.map { Date().addingTimeInterval($0) })
    }

    /// スリープ止めを入れる。`end` が nil なら「ずっと」。
    private func start(until end: Date?) {
        guard assertion.hold(keepDisplayOn: keepDisplayOn) else {
            message = "スリープ止めを入れられませんでした"
            return
        }
        isOn = true
        endAt = end
        lidClosedSince = nil
        message = nil
        saveOn()
        applyLidSwitch()
    }

    /// スリープ止めをやめ、Mac の設定を元に戻す。
    func stop() {
        assertion.release()
        isOn = false
        endAt = nil
        lidClosedSince = nil
        saveOn()
        restoreSleep()
    }

    /// アプリの終了で、スリープ止めと Mac の設定だけ戻す。「入」の記録は消さない。
    private func suspend() {
        assertion.release()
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
        guard isOn, keepWithLidClosed else { restoreSleep(); return }
        guard lidReady else {
            message = "「フタを閉じても起こしておく」は、準備がまだです"
            return
        }
        if SleepSwitch.set(disabled: true) {
            defaults.set(true, forKey: Key.weDisabled)
            lidActive = true
        } else {
            message = "フタを閉じたときの設定を入れられませんでした"
        }
    }

    /// 今の入・切と期限を残す。
    private func saveOn() {
        defaults.set(isOn, forKey: Key.isOn)
        if let endAt { defaults.set(endAt.timeIntervalSince1970, forKey: Key.endAt) }
        else { defaults.removeObject(forKey: Key.endAt) }
    }

    /// このアプリが入れた「眠らせない設定」を外す。入れていなければ触らない。
    private func restoreSleep() {
        guard defaults.bool(forKey: Key.weDisabled) else { return }
        if SleepSwitch.set(disabled: false) {
            defaults.set(false, forKey: Key.weDisabled)
            lidActive = false
        } else {
            message = "眠らせない設定を戻せませんでした。ターミナルで sudo pmset -a disablesleep 0"
        }
    }

    private func tick() {
        guard isOn else { return }
        let now = Date()
        if Lid.isClosed() == true {
            if lidClosedSince == nil { lidClosedSince = now }
        } else {
            lidClosedSince = nil
        }
        let state = WakeState(isOn: isOn, endAt: endAt, keepWithLidClosed: keepWithLidClosed,
                              lidClosedSince: lidClosedSince,
                              lidTimeout: TimeInterval(lidMinutes * 60))
        switch WakePolicy.decide(state, now: now) {
        case .keep:
            break
        case .stopByTimer:
            stop()
        case .stopAndSleepByLid:
            stop()
            SleepSwitch.sleepNow()
        }
    }
}
