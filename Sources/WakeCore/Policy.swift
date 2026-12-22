import Foundation

/// 今の状態。判断に要るものだけを持つ（時計・フタ・設定）。
public struct WakeState: Equatable, Sendable {
    /// スリープ止めが入っているか
    public var isOn: Bool
    /// 止める期限。nil は「ずっと」
    public var endAt: Date?
    /// フタを閉じても起こしておく設定か
    public var keepWithLidClosed: Bool
    /// フタを閉じた時刻。開いていれば nil
    public var lidClosedSince: Date?
    /// フタを閉じてから切るまでの秒数
    public var lidTimeout: TimeInterval

    public init(isOn: Bool, endAt: Date?, keepWithLidClosed: Bool,
                lidClosedSince: Date?, lidTimeout: TimeInterval) {
        self.isOn = isOn
        self.endAt = endAt
        self.keepWithLidClosed = keepWithLidClosed
        self.lidClosedSince = lidClosedSince
        self.lidTimeout = lidTimeout
    }
}

public enum WakeDecision: Equatable, Sendable {
    /// そのまま
    case keep
    /// 期限が来たので、スリープ止めをやめる（Mac は眠らせない。ふだんの設定に戻すだけ）
    case stopByTimer
    /// フタを閉じたまま時間が過ぎたので、スリープ止めをやめて眠らせる
    case stopAndSleepByLid
}

/// 起動したときに、前回の「入」を続けるか
public enum ResumeDecision: Equatable, Sendable {
    /// 「切」で始める
    case off
    /// 「入」で始める。endAt が nil なら「ずっと」
    case on(endAt: Date?)
}

public enum WakePolicy {
    /// 今どうするかを決める。副作用はない。
    public static func decide(_ s: WakeState, now: Date) -> WakeDecision {
        guard s.isOn else { return .keep }
        // フタの時間切れを先に見る（閉じたままなら、眠らせるところまでやる）
        if s.keepWithLidClosed, let closed = s.lidClosedSince,
           now.timeIntervalSince(closed) >= s.lidTimeout {
            return .stopAndSleepByLid
        }
        if let end = s.endAt, now >= end {
            // フタが閉じているなら、やめたあと眠らせる
            return s.lidClosedSince != nil ? .stopAndSleepByLid : .stopByTimer
        }
        return .keep
    }

    /// アプリを起動したとき、前回の「入」を続けるかを決める。
    /// 期限が過ぎていたら続けない。
    public static func resume(wasOn: Bool, endAt: Date?, now: Date) -> ResumeDecision {
        guard wasOn else { return .off }
        if let endAt, now >= endAt { return .off }
        return .on(endAt: endAt)
    }

    /// フタを閉じてから切るまでの分数として使える値に丸める（1分〜24時間）。
    public static func clampLidMinutes(_ minutes: Int) -> Int {
        min(max(minutes, 1), 24 * 60)
    }
}
