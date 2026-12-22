import XCTest
@testable import WakeCore

final class ClaudeGuardTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let hour: TimeInterval = 3600

    // MARK: フタの記録

    func testフタを閉じたら時刻を残し_開けたら全部消す() {
        var s = GuardState()
        ClaudeGuard.observeLid(&s, closed: true, seenClosedAt: t0)
        XCTAssertEqual(s.lidClosedSince, t0)
        ClaudeGuard.observeLid(&s, closed: true, seenClosedAt: t0 + 60)
        XCTAssertEqual(s.lidClosedSince, t0, "後から見ても、最初の時刻のまま")
        ClaudeGuard.observeLid(&s, closed: true, seenClosedAt: t0 - 30)
        XCTAssertEqual(s.lidClosedSince, t0 - 30, "アプリが早く見ていれば、そちらに寄せる")
        s.allowUntil = t0 + hour
        ClaudeGuard.observeLid(&s, closed: false, seenClosedAt: t0)
        XCTAssertEqual(s, GuardState())
    }

    func testフタが読めなければ記録を変えない() {
        var s = GuardState(lidClosedSince: t0)
        ClaudeGuard.observeLid(&s, closed: nil, seenClosedAt: t0 + 10)
        XCTAssertEqual(s.lidClosedSince, t0)
    }

    // MARK: 止める・通す

    func test閉じて1時間までは書き込みも通す() {
        var s = GuardState(lidClosedSince: t0)
        XCTAssertEqual(ClaudeGuard.pre(&s, kind: .write, toolName: "Edit", toolUseId: "a",
                                       now: t0 + hour - 1, lockAfter: hour), .pass)
        XCTAssertNil(s.pendingAsk)
    }

    func test閉じて1時間を過ぎたら書き込みはaskで読み取りは通す() {
        var s = GuardState(lidClosedSince: t0)
        XCTAssertEqual(ClaudeGuard.pre(&s, kind: .read, toolName: "Read", toolUseId: "r",
                                       now: t0 + hour, lockAfter: hour), .pass)
        guard case .ask = ClaudeGuard.pre(&s, kind: .write, toolName: "Edit", toolUseId: "a",
                                          now: t0 + hour, lockAfter: hour) else {
            return XCTFail("ask になるはず")
        }
        XCTAssertEqual(s.pendingAsk?.toolUseId, "a")
    }

    func testフタが開いていれば止めない() {
        var s = GuardState()
        XCTAssertEqual(ClaudeGuard.pre(&s, kind: .write, toolName: "Edit", toolUseId: "a",
                                       now: t0 + 99 * hour, lockAfter: hour), .pass)
    }

    // MARK: 許可

    func test許可されたら1時間通し_過ぎたらまた止める() {
        var s = GuardState(lidClosedSince: t0)
        let t1 = t0 + 2 * hour
        _ = ClaudeGuard.pre(&s, kind: .write, toolName: "Edit", toolUseId: "a", now: t1, lockAfter: hour)
        XCTAssertTrue(ClaudeGuard.post(&s, toolName: "Edit", toolUseId: "a", now: t1 + 5, grant: hour))
        XCTAssertNil(s.pendingAsk)
        XCTAssertEqual(ClaudeGuard.pre(&s, kind: .write, toolName: "Bash", toolUseId: "b",
                                       now: t1 + hour, lockAfter: hour), .pass)
        guard case .ask = ClaudeGuard.pre(&s, kind: .write, toolName: "Bash", toolUseId: "c",
                                          now: t1 + 5 + hour, lockAfter: hour) else {
            return XCTFail("期限が過ぎたら、また ask")
        }
    }

    func testほかの操作のPostToolUseでは延ばさない() {
        var s = GuardState(lidClosedSince: t0)
        _ = ClaudeGuard.pre(&s, kind: .write, toolName: "Edit", toolUseId: "a", now: t0 + hour, lockAfter: hour)
        XCTAssertFalse(ClaudeGuard.post(&s, toolName: "Read", toolUseId: "r", now: t0 + hour, grant: hour))
        XCTAssertNil(s.allowUntil)
        var empty = GuardState()
        XCTAssertFalse(ClaudeGuard.post(&empty, toolName: "Edit", toolUseId: "a", now: t0, grant: hour))
    }

    func testIDが取れないときは同じ道具で30分以内なら延ばす() {
        var s = GuardState(lidClosedSince: t0)
        _ = ClaudeGuard.pre(&s, kind: .write, toolName: "Edit", toolUseId: nil, now: t0 + hour, lockAfter: hour)
        var late = s
        XCTAssertFalse(ClaudeGuard.post(&late, toolName: "Edit", toolUseId: nil, now: t0 + hour + 1800, grant: hour))
        XCTAssertFalse(ClaudeGuard.post(&s, toolName: "Write", toolUseId: nil, now: t0 + hour + 1, grant: hour))
        XCTAssertTrue(ClaudeGuard.post(&s, toolName: "Edit", toolUseId: nil, now: t0 + hour + 1, grant: hour))
    }

    // MARK: 見分け

    func kind(_ tool: String, _ input: [String: Any] = [:]) -> ToolKind {
        ToolClassifier.classify(toolName: tool, input: input)
    }

    func bash(_ command: String) -> ToolKind { kind("Bash", ["command": command]) }

    func test組み込みの道具() {
        for t in ["Read", "Glob", "Grep", "WebFetch", "WebSearch", "Agent", "TodoWrite"] {
            XCTAssertEqual(kind(t), .read, t)
        }
        for t in ["Edit", "Write", "MultiEdit", "NotebookEdit", "知らない道具"] {
            XCTAssertEqual(kind(t), .write, t)
        }
    }

    func testMCPは名前で見分ける() {
        XCTAssertEqual(kind("mcp__claude_ai_Slack__slack_read_channel"), .read)
        XCTAssertEqual(kind("mcp__claude_ai_Slack__slack_send_message"), .write)
        XCTAssertEqual(kind("mcp__claude_ai_Google_Calendar__list_events"), .read)
        XCTAssertEqual(kind("mcp__plugin_aws-core_aws-mcp__aws___get_tasks"), .read)
        XCTAssertEqual(kind("mcp__claude_ai_Gmail__send_message"), .write)
        XCTAssertEqual(kind("mcp__claude_ai_Gmail__trash_thread"), .write)
    }

    func testBashの読み取り() {
        for c in ["ls -la", "git status -sb", "git log --oneline -5", "cat README.md | head -20",
                  "cd Sources && grep -rn Lid .", "gh pr view 3 --json title", "git branch -a -vv",
                  "find . -name '*.swift'", "sed -n 1,20p a.swift", "git diff 2>&1"] {
            XCTAssertEqual(bash(c), .read, c)
        }
    }

    func testBashの書き込みと分からないもの() {
        for c in ["rm -rf build", "echo hi > a.txt", "cat a >> b", "git commit -m x", "git push",
                  "git branch new-branch", "git branch -D old", "find . -name x -delete",
                  "find . -exec rm {} \\;", "sed -i '' s/a/b/ f", "sed -n w.txt f", "sed -n -e 1p -e 'w out' f", "ls; rm x",
                  "ls && touch y", "echo $(rm x)", "echo `rm x`", "git log --output=a.txt",
                  "rg --pre ./x foo", "swift build", "FOO=1 ls", "sleep 9 &", "",
                  "gh pr create --draft", "gh api repos/x/y", "python3 -c 'print(1)'", "ls | sh"] {
            XCTAssertEqual(bash(c), .write, c)
        }
    }

    // MARK: ファイル

    func test状態をファイルに残して読み戻す() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wake-guard-test-\(UUID().uuidString)/state.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = GuardStore(url: url)
        XCTAssertEqual(store.load(), GuardState(), "ないときは空")
        let s = GuardState(lidClosedSince: t0, allowUntil: t0 + hour,
                           pendingAsk: PendingAsk(toolUseId: "a", toolName: "Edit", at: t0))
        try store.save(s)
        XCTAssertEqual(store.load(), s)
        try Data("壊れた".utf8).write(to: url)
        XCTAssertEqual(store.load(), GuardState(), "壊れていれば空")
    }
}
