import Foundation
import IOKit
import IOKit.pwr_mgt

/// フタ（クラムシェル）が閉じているかを読む。読めなければ nil。
public enum Lid {
    public static func isClosed() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString,
                                                    kCFAllocatorDefault, 0)?.takeRetainedValue()
        return value as? Bool
    }
}

/// 放っておいても眠らないようにする（フタを開けている間に効く。権限は要らない）。
public final class IdleAssertion {
    private var id: IOPMAssertionID = 0
    public private(set) var isHeld = false

    public init() {}

    @discardableResult
    public func hold(keepDisplayOn: Bool) -> Bool {
        release()
        let type = (keepDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep
                                  : kIOPMAssertionTypePreventUserIdleSystemSleep) as CFString
        let result = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "WakeKeeper: スリープ止め" as CFString, &id)
        isHeld = (result == kIOReturnSuccess)
        return isHeld
    }

    public func release() {
        guard isHeld else { return }
        IOPMAssertionRelease(id)
        isHeld = false
    }

    deinit { release() }
}

/// フタを閉じても眠らせない切り替え（`pmset -a disablesleep`）。管理者の権限が要る。
/// 初回に `/etc/sudoers.d/wakekeeper` を入れ、この2つのコマンドだけをパスワードなしで打てるようにする。
/// （フタを閉じたまま時間切れになったとき、パスワードを聞かずに元へ戻せる必要があるため）
public enum SleepSwitch {
    public static let sudoersPath = "/etc/sudoers.d/wakekeeper"
    static let pmset = "/usr/bin/pmset"

    /// sudoers に書く1行。ユーザー名は英数字・`_`・`-`・`.` だけを通す。
    public static func sudoersLine(user: String) -> String? {
        let ok = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.")
        guard !user.isEmpty, user.unicodeScalars.allSatisfy(ok.contains) else { return nil }
        return "\(user) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 0, \(pmset) -a disablesleep 1\n"
    }

    /// パスワードなしで切り替えられる状態か（何も変えない）。
    public static func isReady() -> Bool {
        run("/usr/bin/sudo", ["-n", "-l", pmset, "-a", "disablesleep", "0"]).status == 0
    }

    /// 初回の準備。macOS の標準のダイアログで管理者のパスワードを聞く。
    public static func install() -> Bool {
        guard let line = sudoersLine(user: NSUserName()) else { return false }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("wakekeeper-sudoers-\(UUID().uuidString)")
        do { try line.write(to: tmp, atomically: true, encoding: .utf8) } catch { return false }
        defer { try? FileManager.default.removeItem(at: tmp) }
        // 文法を確かめてから置く（壊れた sudoers を置くと sudo が使えなくなるため）
        let shell = "/usr/sbin/visudo -cf '\(tmp.path)' && "
            + "/usr/bin/install -m 0440 -o root -g wheel '\(tmp.path)' \(sudoersPath)"
        let script = "do shell script \"\(shell)\" with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script]).status == 0 && isReady()
    }

    /// 準備を取り消す（sudoers の1ファイルを消す）。
    public static func uninstall() -> Bool {
        let script = "do shell script \"/bin/rm -f \(sudoersPath)\" with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script]).status == 0
    }

    /// 眠らせない設定を入れる・外す。
    @discardableResult
    public static func set(disabled: Bool) -> Bool {
        run("/usr/bin/sudo", ["-n", pmset, "-a", "disablesleep", disabled ? "1" : "0"]).status == 0
    }

    /// 今、眠らせない設定が入っているか。読めなければ nil。
    public static func isDisabled() -> Bool? {
        let r = run(pmset, ["-g"])
        guard r.status == 0 else { return nil }
        return parseSleepDisabled(r.output)
    }

    /// `pmset -g` の出力から `SleepDisabled` を読む。行がなければ false。
    public static func parseSleepDisabled(_ output: String) -> Bool {
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.first == "SleepDisabled", parts.count >= 2 { return parts[1] == "1" }
        }
        return false
    }

    /// 今すぐ眠らせる（権限は要らない）。
    public static func sleepNow() {
        _ = run(pmset, ["sleepnow"])
    }

    static func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}
