<img src="assets/icon-1024.png" width="128" alt="WakeKeeper のアイコン">

# WakeKeeper

Mac を眠らせないための、メニューバーのアプリ。フタを閉じても起こしておける。
ネットの接続には触らない。

- 動く環境：macOS 14 以降
- 配布：ソースだけ（自分でビルドして使う。下の「作り方」）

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

## 注意

- フタを閉じたままカバンに入れると、熱がこもる。時間切れの設定を長くしすぎない
- 手で戻すとき：`sudo pmset -a disablesleep 0`

## 作り方

Xcode（か Command Line Tools）の Swift が要る。

```sh
swift test
scripts/build-app.sh --install   # ~/Applications/ に置く（ad-hoc 署名）
open ~/Applications/WakeKeeper.app
```

- 自分でビルドしたアプリは、その Mac でそのまま開ける
- アイコンの作り直し：`swift scripts/make-icon.swift`

## ライセンス

[MIT](LICENSE)。無保証。電源まわりの設定（`pmset`・sudoers）を変えるので、中身を読んでから使ってください。
