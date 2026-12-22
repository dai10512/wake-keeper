# WakeKeeper

Mac を眠らせないための、メニューバーのアプリ（個人用）。
TetherKeeper とは別のアプリで、ネットの接続には触らない。

## できること

- スリープ止めの入・切。時間は 30分・1時間・2時間・4時間・ずっと から選ぶ
- フタを閉じても起こしておく
  - フタを閉じてから決めた時間（30分・1時間・2時間・自分で決めた分数）が過ぎたら、スリープ止めをやめて Mac を眠らせる
- 画面も消さない（選べる）
- ログイン時に起動

## 仕組み

| 場面 | 使うもの | 権限 |
|---|---|---|
| フタを開けている間 | IOKit の電源アサーション | 不要 |
| フタを閉じている間 | `pmset -a disablesleep 1` | 管理者 |

- フタの分は、初回に「準備する…」を押すと、管理者のパスワードを1回聞いて `/etc/sudoers.d/wakekeeper` を置く
  - 中身は、自分のユーザーが `pmset -a disablesleep 0` と `1` だけをパスワードなしで打てる、という1行
  - フタを閉じたまま時間切れになったとき、パスワードを聞かずに元へ戻すために要る
  - 取り消しは、設定の「準備を取り消す…」（そのファイルを消す）
- `disablesleep 1` を入れるのは、「入」かつ「フタを閉じても起こしておく」の間だけ
  - やめる・期限・終了のときに `0` に戻す
  - 異常終了で残ったときは、次の起動で戻す
- 15秒おきに、続けるか・やめるかを確かめる（判断は `Sources/WakeCore/Policy.swift`。試験つき）

## Claude Code のフック（wake-guard）

フタを閉じて1時間たったら、Claude Code の書き込みを止める。

- 止めるのは書き込みだけ。読み取り（Read・Grep・`git status` など）は通す
  - 止めた操作は、許可を求める画面（ask）になる
  - 許可すると、そこからまた1時間、書き込める
- フタを開けたら、記録を全部消す（閉じ直したら、また1時間から）
- フタを閉じた時刻は、アプリ（15秒おき）とフックの、早いほうを使う

### 見分け方（`Sources/WakeCore/ClaudeGuard.swift`。試験つき）

| 操作 | 扱い |
|---|---|
| Read・Glob・Grep・WebFetch・Agent など | 読み取り |
| Edit・Write・NotebookEdit・知らない道具 | 書き込み |
| Bash | `ls`・`cat`・`git status/log/diff`・`gh pr view` などだけなら読み取り。`>`・`$(…)`・知らないコマンドは書き込み |
| MCP | 名前の頭が get・list・read・search などなら読み取り |

迷うものは、書き込み（止める側）に倒す。

### 入れ方

```sh
scripts/install-guard.sh   # ~/.local/bin/wake-guard に置く
```

`~/.claude/settings.json` の `hooks` に足す。

```json
"PreToolUse": [
  { "matcher": "*", "hooks": [{ "type": "command", "command": "~/.local/bin/wake-guard pre", "timeout": 5 }] }
],
"PostToolUse": [
  { "matcher": "*", "hooks": [{ "type": "command", "command": "~/.local/bin/wake-guard post", "timeout": 5 }] }
]
```

- 時間を変える：`--lock-after-minutes 90`・`--grant-minutes 30`
- 今の状態：`wake-guard status`。記録を消す：`wake-guard reset`
- 記録の置き場所：`~/Library/Application Support/WakeKeeper/claude-guard.json`

## 注意

- フタを閉じたままカバンに入れると、熱がこもる。時間切れの設定を長くしすぎない
- 手で戻すとき：`sudo pmset -a disablesleep 0`

## 作り方

```sh
swift test
scripts/build-app.sh --install
open ~/Applications/WakeKeeper.app
```
