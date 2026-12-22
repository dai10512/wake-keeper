import Foundation

// Claude Code の PreToolUse / PostToolUse フック（wake-guard）の判断。副作用はない。
//
// - フタを閉じて一定時間（既定1時間）たったら、書き込みの操作だけ「ask」にして止める
// - 読み取りの操作は、いつでも通す
// - ask をユーザーが許可したら（PostToolUse が来たら）、そこからまた一定時間（既定1時間）通す
// - フタを開けたら、記録を全部消す

/// 操作の種類
public enum ToolKind: Equatable, Sendable {
    case read
    case write
}

/// フックをまたいで残す状態（JSON のファイルに置く）
public struct GuardState: Codable, Equatable, Sendable {
    /// フタを閉じた時刻（アプリかフックが最初に見た時刻）。開いていれば nil
    public var lidClosedSince: Date?
    /// ユーザーが許可した、書き込みを通す期限
    public var allowUntil: Date?
    /// ask にして、ユーザーの返事を待っている操作
    public var pendingAsk: PendingAsk?

    public init(lidClosedSince: Date? = nil, allowUntil: Date? = nil, pendingAsk: PendingAsk? = nil) {
        self.lidClosedSince = lidClosedSince
        self.allowUntil = allowUntil
        self.pendingAsk = pendingAsk
    }
}

public struct PendingAsk: Codable, Equatable, Sendable {
    public var toolUseId: String?
    public var toolName: String
    public var at: Date

    public init(toolUseId: String?, toolName: String, at: Date) {
        self.toolUseId = toolUseId
        self.toolName = toolName
        self.at = at
    }
}

public enum GuardDecision: Equatable, Sendable {
    /// 口を出さない（ふだんの権限の流れのまま）
    case pass
    /// ユーザーに確かめる
    case ask(reason: String)
}

public enum ClaudeGuard {
    public static let defaultLockAfter: TimeInterval = 3600
    public static let defaultGrant: TimeInterval = 3600
    /// tool_use_id が取れないとき、ask と PostToolUse を結びつけてよい時間
    static let pendingMatchWindow: TimeInterval = 30 * 60

    /// フタの状態を記録に映す。`closed` が nil（読めない）なら何もしない。
    /// `seenClosedAt` は閉じているのを見た時刻。前の記録より早ければ、そちらに寄せる。
    public static func observeLid(_ s: inout GuardState, closed: Bool?, seenClosedAt: Date) {
        switch closed {
        case .some(false):
            s = GuardState()
        case .some(true):
            if let c = s.lidClosedSince { s.lidClosedSince = min(c, seenClosedAt) }
            else { s.lidClosedSince = seenClosedAt }
        case .none:
            break
        }
    }

    /// 書き込みを止めている最中か
    public static func isLocked(_ s: GuardState, now: Date, lockAfter: TimeInterval) -> Bool {
        guard let closed = s.lidClosedSince, now.timeIntervalSince(closed) >= lockAfter else { return false }
        if let until = s.allowUntil, now < until { return false }
        return true
    }

    /// PreToolUse での判断。ask にするときは、返事待ちとして記録する。
    public static func pre(_ s: inout GuardState, kind: ToolKind, toolName: String, toolUseId: String?,
                           now: Date, lockAfter: TimeInterval) -> GuardDecision {
        guard kind == .write, isLocked(s, now: now, lockAfter: lockAfter) else { return .pass }
        s.pendingAsk = PendingAsk(toolUseId: toolUseId, toolName: toolName, at: now)
        let minutes = Int(lockAfter / 60)
        return .ask(reason: "WakeKeeper: フタを閉じて\(minutes)分を過ぎたので、書き込みを止めています。"
                    + "許可すると、ここからまた書き込めるようになります。")
    }

    /// PostToolUse での判断。返事待ちの操作が実行された（＝ユーザーが許可した）なら、期限を延ばす。
    /// 延ばしたら true。
    public static func post(_ s: inout GuardState, toolName: String, toolUseId: String?,
                            now: Date, grant: TimeInterval) -> Bool {
        guard let p = s.pendingAsk else { return false }
        let matched: Bool
        if let a = p.toolUseId, let b = toolUseId {
            matched = (a == b)
        } else {
            matched = (p.toolName == toolName && now.timeIntervalSince(p.at) < pendingMatchWindow)
        }
        guard matched else { return false }
        s.allowUntil = now.addingTimeInterval(grant)
        s.pendingAsk = nil
        return true
    }
}

// MARK: - 読み取りか書き込みかの見分け

public enum ToolClassifier {
    /// 書き込みをしない組み込みの道具。ここにないものは書き込みとみなす（分からなければ止める側）
    static let readTools: Set<String> = [
        "Read", "Glob", "Grep", "LS", "NotebookRead", "WebFetch", "WebSearch",
        "TodoWrite", "TodoRead", "Task", "Agent", "Skill", "ToolSearch", "AskUserQuestion",
        "EnterPlanMode", "ExitPlanMode", "BashOutput", "TaskOutput", "TaskGet", "TaskList",
        "ListMcpResourcesTool", "ReadMcpResourceTool", "ReadMcpResourceDirTool", "LSP",
        "ReadNotifications", "ListAgents",
    ]

    /// MCP の道具のうち、名前の頭の語（前置きを1語まで許す）がこれなら読み取りとみなす
    static let mcpReadVerbs: Set<String> = ["get", "list", "read", "search", "query", "fetch", "describe", "view", "find"]

    public static func classify(toolName: String, input: [String: Any]) -> ToolKind {
        if readTools.contains(toolName) { return .read }
        if toolName == "Bash" {
            let command = input["command"] as? String ?? ""
            return isReadOnlyBash(command) ? .read : .write
        }
        if toolName.hasPrefix("mcp__") {
            // 最後の「__」の後ろが道具の名前。頭の1語（slack_ のような前置き）の次までを見る
            let action = toolName.components(separatedBy: "__").last?.lowercased() ?? ""
            let words = action.split(separator: "_").map(String.init)
            if words.prefix(2).contains(where: mcpReadVerbs.contains) { return .read }
        }
        return .write
    }

    /// 読み取りだけの単純なコマンド（どれでもない・読めない書き方は書き込みとみなす）
    static let readCommands: Set<String> = [
        "ls", "cat", "head", "tail", "grep", "egrep", "fgrep", "rg", "wc", "pwd", "which", "file",
        "stat", "du", "df", "date", "whoami", "echo", "printf", "cut", "tr", "jq", "diff", "cd",
        "true", "basename", "dirname", "realpath", "uname", "id", "uniq",
    ]
    static let gitReadSubcommands: Set<String> = [
        "status", "log", "diff", "show", "blame", "rev-parse", "ls-files", "grep", "describe", "shortlog",
    ]
    static let ghReadVerbs: Set<String> = ["view", "list", "diff", "checks", "status"]

    public static func isReadOnlyBash(_ command: String) -> Bool {
        let c = command.replacingOccurrences(of: "2>&1", with: " ")
        // 書き出し・コマンドの差し込み・裏で流す、は読み取りと言い切れない
        for bad in [">", "$(", "`", "<(", "&\n"] where c.contains(bad) { return false }
        if c.trimmingCharacters(in: .whitespaces).hasSuffix("&") { return false }
        let separators = CharacterSet(charactersIn: ";|&\n")
        let segments = c.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !segments.isEmpty else { return false }
        return segments.allSatisfy(isReadOnlySegment)
    }

    static func isReadOnlySegment(_ segment: String) -> Bool {
        let words = segment.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard let head = words.first else { return false }
        let args = Array(words.dropFirst())
        // ファイルに書き出す・別のコマンドを動かすオプション
        if args.contains(where: { $0.hasPrefix("--output") || $0 == "--pre" || $0.hasPrefix("--pre=") }) {
            return false
        }
        switch head {
        case "git":
            guard let sub = args.first else { return false }
            if gitReadSubcommands.contains(sub) { return true }
            if sub == "branch" {
                // 一覧を出すだけ（作る・消す・名前を変えるは書き込み）
                let ok: Set<String> = ["-a", "-r", "-v", "-vv", "--list", "--show-current", "--all", "--remotes"]
                return args.dropFirst().allSatisfy(ok.contains)
            }
            if sub == "remote" { return args.dropFirst().allSatisfy { $0 == "-v" } }
            return false
        case "gh":
            guard args.count >= 2, ["pr", "issue", "run", "repo", "release"].contains(args[0]) else {
                return false
            }
            return ghReadVerbs.contains(args[1])
        case "find":
            let bad: Set<String> = ["-delete", "-exec", "-execdir", "-ok", "-okdir", "-fprint", "-fprint0", "-fprintf", "-fls"]
            return !args.contains(where: bad.contains)
        case "sed":
            // -n で表示するだけの形を通す。-i（書き換え）・-f（別ファイルの台本）・台本の w（書き出し）は止める
            guard args.contains("-n"),
                  !args.contains(where: { $0.hasPrefix("-i") || $0.hasPrefix("-f") }) else { return false }
            var scripts: [String] = []
            var i = 0
            while i < args.count {
                if args[i] == "-e", i + 1 < args.count { scripts.append(args[i + 1]); i += 2; continue }
                if !args[i].hasPrefix("-"), !args.contains("-e") { scripts.append(args[i]); break }
                i += 1
            }
            return !scripts.contains(where: { $0.contains("w") || $0.contains("W") })
        default:
            return readCommands.contains(head)
        }
    }
}

// MARK: - 状態のファイル

public struct GuardStore: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// 既定の置き場所。環境変数 WAKE_GUARD_STATE があれば、そちらを使う（試験用）
    public static func standard() -> GuardStore {
        if let p = ProcessInfo.processInfo.environment["WAKE_GUARD_STATE"], !p.isEmpty {
            return GuardStore(url: URL(fileURLWithPath: p))
        }
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/WakeKeeper", isDirectory: true)
        return GuardStore(url: base.appendingPathComponent("claude-guard.json"))
    }

    /// 読めなければ（ない・壊れている）空の状態
    public func load() -> GuardState {
        guard let data = try? Data(contentsOf: url) else { return GuardState() }
        return (try? Self.decoder.decode(GuardState.self, from: data)) ?? GuardState()
    }

    public func save(_ s: GuardState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        // 同じフォルダに書いてから置き換える（.atomic はほかのフォルダを使うことがあり、sandbox で失敗する）
        let tmp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(getpid()).tmp")
        try Self.encoder.encode(s).write(to: tmp)
        guard rename(tmp.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: tmp)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// 読んで、変えて、変わったときだけ書く
    @discardableResult
    public func update<T>(_ body: (inout GuardState) -> T) -> T {
        var s = load()
        let before = s
        let result = body(&s)
        if s != before {
            do { try save(s) } catch {
                FileHandle.standardError.write(Data("wake-guard: 状態を書けませんでした（\(url.path)）: \(error)\n".utf8))
            }
        }
        return result
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
