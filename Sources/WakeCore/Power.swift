import Foundation
import IOKit.ps

/// 電源と熱を読む。
public enum Power {
    public static func read() -> PowerReading {
        PowerReading(onAC: isOnAC(), batteryPercent: batteryPercent(), heat: heat())
    }

    /// AC 電源から給電されているか。読めなければ true（安全側：電池の見張りで誤って眠らせない）。
    static func isOnAC() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        else { return true }
        return type == kIOPSACPowerValue
    }

    /// 内蔵電池の残り（%）。電池がない・読めなければ nil。
    static func batteryPercent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue()
                    as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return cur * 100 / max
        }
        return nil
    }

    static func heat() -> Heat {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .critical
        }
    }
}

/// `~/Library/Logs/WakeKeeper.log` に1行ずつ足す。秘密（パスワード・ネットワーク名など）は書かない。
public enum EventLog {
    public static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/WakeKeeper.log")
    /// これを超えたら古い半分を捨てる
    static let maxBytes = 512 * 1024

    public static func write(_ text: String, at now: Date = Date()) {
        let line = "\(stamp(now)) \(text)\n"
        guard let data = line.data(using: .utf8) else { return }
        let fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > maxBytes,
           let old = try? Data(contentsOf: url) {
            // 行の途中で切らないよう、最初の改行の次から残す
            let tail = old.suffix(maxBytes / 2)
            let start = tail.firstIndex(of: 0x0A).map { tail.index(after: $0) } ?? tail.startIndex
            try? tail[start...].write(to: url)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    /// 電源と熱を短く（例：「電池 63%・熱 ふつう」）
    public static func describe(_ r: PowerReading) -> String {
        let source = r.onAC ? "AC" : "電池"
        let pct = r.batteryPercent.map { " \($0)%" } ?? ""
        return "\(source)\(pct)・熱 \(r.heat.label)"
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: d)
    }
}
