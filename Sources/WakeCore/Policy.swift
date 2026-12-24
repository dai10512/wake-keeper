import Foundation

/// 本体の熱。`ProcessInfo.ThermalState` と同じ4段階（テストで作りやすいよう独自に持つ）。
public enum Heat: Int, Comparable, Sendable {
    case nominal, fair, serious, critical

    public static func < (a: Heat, b: Heat) -> Bool { a.rawValue < b.rawValue }

    /// ログに出す短い名前
    public var label: String {
        switch self {
        case .nominal: return "ふつう"
        case .fair: return "やや高い"
        case .serious: return "高い"
        case .critical: return "とても高い"
        }
    }
}

/// 電源と熱の今の様子。
public struct PowerReading: Equatable, Sendable {
    /// AC 電源につないでいるか
    public var onAC: Bool
    /// 電池の残り（%）。電池のない Mac・読めないときは nil
    public var batteryPercent: Int?
    public var heat: Heat

    public init(onAC: Bool, batteryPercent: Int?, heat: Heat) {
        self.onAC = onAC
        self.batteryPercent = batteryPercent
        self.heat = heat
    }
}

/// スリープ止めを切る理由（ハードが危ないときだけ）。
public enum SafetyReason: String, Equatable, Sendable {
    /// 熱が高い
    case hot
    /// 電池の残りが少ない
    case lowBattery
    /// 電池の減りが速い
    case fastDrain

    public var label: String {
        switch self {
        case .hot: return "熱が高い"
        case .lowBattery: return "電池の残りが少ない"
        case .fastDrain: return "電池の減りが速い"
        }
    }
}

/// 切る基準（数字は仮。実機で試して直す）。
public struct SafetyLimits: Equatable, Sendable {
    /// この熱以上で切る
    public var heat: Heat = .serious
    /// 残りがこの % を切ったら切る
    public var lowBatteryPercent = 20
    /// `drainWindow` 秒の間にこの % 以上減ったら切る
    public var drainPercent = 10
    public var drainWindow: TimeInterval = 600

    public init() {}
}

/// 電池の残りの記録。減りの速さを見るために、直近の分だけ持つ。
public struct DrainTracker: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        public var at: Date
        public var percent: Int
    }

    public private(set) var samples: [Sample] = []

    public init() {}

    /// 1回分を足す。AC 電源のとき・残りが読めないときは記録を捨てる（充電中の値を混ぜない）。
    public mutating func add(_ r: PowerReading, at now: Date, window: TimeInterval) {
        guard !r.onAC, let p = r.batteryPercent else { samples.removeAll(); return }
        samples.append(Sample(at: now, percent: p))
        samples.removeAll { now.timeIntervalSince($0.at) > window }
    }

    /// 記録の中でいちばん多かった残りから、今までに減った %。
    public var dropInWindow: Int {
        guard let last = samples.last, let top = samples.map(\.percent).max() else { return 0 }
        return top - last.percent
    }
}

/// 今の状態。判断に要るものだけを持つ（時計・フタ・電源）。
public struct WakeState: Equatable, Sendable {
    /// スリープ止めが入っているか
    public var isOn: Bool
    /// 止める期限。nil は「ずっと」
    public var endAt: Date?
    /// フタが閉じているか
    public var lidClosed: Bool
    public var power: PowerReading
    /// 直近の電池の減り（%）
    public var drop: Int

    public init(isOn: Bool, endAt: Date?, lidClosed: Bool, power: PowerReading, drop: Int) {
        self.isOn = isOn
        self.endAt = endAt
        self.lidClosed = lidClosed
        self.power = power
        self.drop = drop
    }
}

public enum WakeDecision: Equatable, Sendable {
    /// そのまま
    case keep
    /// 期限が来たので、スリープ止めをやめる（Mac は眠らせない。ふだんの設定に戻すだけ）
    case stopByTimer
    /// フタを閉じたまま期限が来たので、スリープ止めをやめて眠らせる
    case stopAndSleepByLid
    /// ハードが危ないので、スリープ止めを切る（フタが閉じていれば眠らせる）
    case stopBySafety(SafetyReason)
}

public enum WakePolicy {
    /// 今どうするかを決める。副作用はない。
    public static func decide(_ s: WakeState, now: Date,
                              limits: SafetyLimits = SafetyLimits()) -> WakeDecision {
        guard s.isOn else { return .keep }
        if let end = s.endAt, now >= end {
            // フタが閉じているなら、やめたあと眠らせる
            return s.lidClosed ? .stopAndSleepByLid : .stopByTimer
        }
        // 入の間はいつも見張る（フタの開け閉めに関わらず）
        if let reason = safetyReason(s, limits: limits) { return .stopBySafety(reason) }
        return .keep
    }

    /// 眠らせる理由。AC 電源のときは熱だけを見る。
    public static func safetyReason(_ s: WakeState, limits: SafetyLimits) -> SafetyReason? {
        if s.power.heat >= limits.heat { return .hot }
        guard !s.power.onAC else { return nil }
        if let p = s.power.batteryPercent, p < limits.lowBatteryPercent { return .lowBattery }
        if s.drop >= limits.drainPercent { return .fastDrain }
        return nil
    }

    /// アプリを起動したとき、前回の「入」を続けるかを決める。期限が過ぎていたら続けない。
    public static func resume(wasOn: Bool, endAt: Date?, now: Date) -> ResumeDecision {
        guard wasOn else { return .off }
        if let endAt, now >= endAt { return .off }
        return .on(endAt: endAt)
    }
}

/// 起動したときに、前回の「入」を続けるか
public enum ResumeDecision: Equatable, Sendable {
    /// 「切」で始める
    case off
    /// 「入」で始める。endAt が nil なら「ずっと」
    case on(endAt: Date?)
}
