import Foundation
import WakeCore

// wake-guard: Claude Code のフック。
//   wake-guard pre    PreToolUse（標準入力にフックの JSON）
//   wake-guard post   PostToolUse（標準入力にフックの JSON）
//   wake-guard status 今の状態を出す
//   wake-guard reset  記録を消す
// オプション：--lock-after-minutes N（既定60）・--grant-minutes N（既定60）
//
// フックとして動くときは、何があっても終了コード 0 で終える（2 で終えると操作を止めてしまうため）。
// 止めたいときは、JSON の permissionDecision: "ask" で伝える。

func minutesOption(_ name: String, default value: TimeInterval) -> TimeInterval {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count, let m = Int(args[i + 1]), m > 0 else {
        return value
    }
    return TimeInterval(m * 60)
}

func readHookInput() -> [String: Any] {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
}

func printJSON(_ object: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: object),
       let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

/// フタの状態。環境変数 WAKE_GUARD_LID（closed / open）があれば、そちらを使う（試験用）
func lidClosed() -> Bool? {
    switch ProcessInfo.processInfo.environment["WAKE_GUARD_LID"] {
    case "closed": return true
    case "open": return false
    default: return Lid.isClosed()
    }
}

let mode = CommandLine.arguments.dropFirst().first ?? ""
let lockAfter = minutesOption("--lock-after-minutes", default: ClaudeGuard.defaultLockAfter)
let grant = minutesOption("--grant-minutes", default: ClaudeGuard.defaultGrant)
let store = GuardStore.standard()
let now = Date()

switch mode {
case "pre":
    let input = readHookInput()
    let toolName = input["tool_name"] as? String ?? ""
    let toolInput = input["tool_input"] as? [String: Any] ?? [:]
    let kind = ToolClassifier.classify(toolName: toolName, input: toolInput)
    let decision = store.update { s -> GuardDecision in
        ClaudeGuard.observeLid(&s, closed: lidClosed(), seenClosedAt: now)
        return ClaudeGuard.pre(&s, kind: kind, toolName: toolName,
                               toolUseId: input["tool_use_id"] as? String, now: now, lockAfter: lockAfter)
    }
    if case .ask(let reason) = decision {
        printJSON(["hookSpecificOutput": [
            "hookEventName": "PreToolUse",
            "permissionDecision": "ask",
            "permissionDecisionReason": reason,
        ]])
    }

case "post":
    let input = readHookInput()
    let toolName = input["tool_name"] as? String ?? ""
    let granted = store.update { s -> Bool in
        ClaudeGuard.post(&s, toolName: toolName, toolUseId: input["tool_use_id"] as? String,
                         now: now, grant: grant)
    }
    if granted {
        printJSON(["hookSpecificOutput": [
            "hookEventName": "PostToolUse",
            "additionalContext": "WakeKeeper: ユーザーが許可したので、\(Int(grant / 60))分のあいだ書き込めます。",
        ]])
    }

case "status":
    // 今のフタを映して見せる（ファイルは変えない）
    var s = store.load()
    let lid = lidClosed()
    ClaudeGuard.observeLid(&s, closed: lid, seenClosedAt: now)
    let f = ISO8601DateFormatter()
    f.timeZone = .current
    print("状態のファイル: \(store.url.path)")
    print("フタ: \(lid.map { $0 ? "閉じている" : "開いている" } ?? "読めない")")
    print("フタを閉じた時刻: \(s.lidClosedSince.map(f.string) ?? "なし")")
    print("書き込みを許す期限: \(s.allowUntil.map(f.string) ?? "なし")")
    print("書き込み: \(ClaudeGuard.isLocked(s, now: now, lockAfter: lockAfter) ? "止めている" : "通している")")

case "reset":
    try? FileManager.default.removeItem(at: store.url)
    print("記録を消しました: \(store.url.path)")

default:
    FileHandle.standardError.write(Data("使い方: wake-guard pre|post|status|reset [--lock-after-minutes N] [--grant-minutes N]\n".utf8))
    exit(1)
}
