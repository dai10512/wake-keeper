<img src="assets/icon-1024.png" width="128" alt="WakeKeeper のアイコン">

# WakeKeeper

Mac を眠らせないための、メニューバーのアプリ。

- 動く環境：macOS 14 以降
- 配布：ソースだけ（自分でビルドして使う。下の「インストール」）

- ふだんは Mac を起こしたままにする。フタを閉じても眠らせない
- 熱が高い・電池が危ないときだけ、自分で切る
- ネットの接続には触らない（接続は [NetKeeper](https://github.com/dai10512/net-keeper) の役目）

## 2つで1セット：カバンの Mac に、声で仕事を頼む

**声で話す相手は Claude Duet、手を動かすのは Mac の Claude Code。この2つをつなぐと、歩きながらでも運転しながらでも、開発が進む。**

```mermaid
flowchart LR
    Y(["🗣️ あなた<br>歩きながら・運転しながら"]) == "声で頼む" ==> D["📱 Claude Duet<br>iPhone・CarPlay<br>話を聞いて、仕事を渡す"]
    D == "仕事を渡す" ==> C["💻 Claude Code<br>カバンの中の Mac<br>コードを書く・テストする"]
    C -. "できたことを声で聞く" .-> D
    NK["NetKeeper<br>ネットにつなぎ続ける"] --> C
    WK["WakeKeeper<br>眠らせない"] --> C
```

ただし、Mac が眠ったり、ネットが切れたりすると、Claude Code に声が届かない。それを防ぐのが、この2つのアプリ。

| アプリ | 役目 |
|---|---|
| [NetKeeper](https://github.com/dai10512/net-keeper) | ネットにつなぎ続ける。どこにもつながっていなければ、iPhone のテザリングにつなぎ直す |
| [WakeKeeper](https://github.com/dai10512/wake-keeper) | 眠らせない。フタを閉じても起こしておき、熱・電池が危ないときだけ自分で切る |

<img src="docs/manga.png" width="860" alt="4コマの漫画。1：家で、Mac をつけたままカバンに入れる。WakeKeeper が、フタを閉じても眠らせない。2：歩きながら、iPhone の Claude Duet に「さっきの続き、進めておいて」と話す。カバンの中の Mac で Claude Code が動く。3：車で、車の画面の Claude Duet に「次は、テストもお願い」と声をかける。Mac は助手席のカバンの中で作業中。4：帰ってきて Mac を開くと、仕事が進んでいる。外ではずっと、NetKeeper が iPhone のテザリングにつないでいた">

### Claude Duet と Claude Code のつなぎ方

1. Mac で NetKeeper と WakeKeeper を動かしておく
2. Mac の作業したいフォルダで `claude remote-control` を打ち、開いたままにする（[Remote Control の公式の説明](https://code.claude.com/docs/en/remote-control)）
3. iPhone の Claude に、Mac の Claude Code と同じアカウントでログインする
4. Claude Duet に「Mac の Claude Code に、さっきの続きを頼んで」のように話す

- これは作者の使い方。Duet から Claude Code に頼む手順は、公式の説明にはまだ見当たらない（2026-12-29 時点）。うまく渡らないときは、Claude アプリの Code の画面から、同じセッションに直接頼める
- 手を動かす側は、Codex など、ほかの AI でもよい。Mac が起きてつながっていることが土台になるのは同じ（つなぎ方は、それぞれの説明を見る）

### 場所ごとのつながり方

| 場所 | ネット | Mac への指示 |
|---|---|---|
| 🏠 家 | **Wi-Fi**。つながっていれば NetKeeper は何もしない | Claude Duet に話しかける。Claude アプリから Claude Code に直接も頼める |
| 🎒 カバンで持ち歩き | **テザリング**。iPhone でインターネット共有をオンにすると、自動でつながる | 同じ |
| 🌳 公園などの出先 | **テザリング**。カバンから出して開いても、つながったまま | 同じ |
| 🚗 車（CarPlay） | **テザリング**。CarPlay につなぐと iPhone がテザリングをオンにし、NetKeeper が自動でつなぐ | CarPlay から Claude Duet に話しかける |

**車で切れても、自動で戻る。** ワイヤレスの CarPlay は iPhone の Wi-Fi を使うので、つないだ瞬間にテザリングが切れることがある。
そこで、iPhone のオートメーションがテザリングをオンにし直し、NetKeeper が Mac をつなぎ直す（[iPhone の設定](https://github.com/dai10512/net-keeper#carplay-につないだらテザリングをオン)）。この2つがそろって、車でも使える。

Wi-Fi を使うのは家だけで、外ではいつも自分の iPhone のテザリングを使う。
移動中は、Mac のフタを閉じたまま、カバンや車の中に置いておける。運転中は、画面を触らず声だけで頼む。

## インストール

必要なもの：macOS 14 以降、Swift が使える Xcode またはコマンドラインツール（`xcode-select --install`）

```sh
git clone https://github.com/dai10512/wake-keeper.git
cd wake-keeper
scripts/build-app.sh --install   # ビルドして ~/Applications/WakeKeeper.app に置く
open ~/Applications/WakeKeeper.app
```

- ビルドだけなら `scripts/build-app.sh`（`build/WakeKeeper.app` ができる）。署名は ad-hoc（自分の Mac で使う前提）
- ログイン時に起動：メニューの「ログイン時に起動」をオンにする
- 更新：`git pull` してから `scripts/build-app.sh --install` をもう一度（動いていれば止めて入れ替える）
- フタを閉じても起こしておくには、初回だけメニューの「準備する…」で管理者のパスワードを1回入れる（下の「仕組み」）
- 消すとき：設定の「準備を取り消す…」で `/etc/sudoers.d/wakekeeper` を消してから、アプリを終了して `~/Applications/WakeKeeper.app` を消す

## ひと目で

```mermaid
stateDiagram-v2
    direction LR
    [*] --> 切
    切 --> 入 : メニューで入れる
    入 --> 切 : 熱・電池が危ない
    入 --> 切 : 期限が来た・手でやめる
    note right of 入
        フタを開けても閉じても見張る
        15秒ごとに確かめる
    end note
    note right of 切
        ふつうの眠り方に戻す
        フタが閉じていれば眠らせる
        自動では戻らない
    end note
```

切ったあとは自動で入り直さない。熱や電池が落ち着いてから、メニューで入れ直す。

入・切と期限は保存していて、アプリの入れ替え・終了・Mac の再起動のあとも続く（期限が過ぎていれば「切」で始まる）。

## 使い方

| メニュー | すること |
|---|---|
| スリープを止める | 30分・1時間・2時間・4時間・ずっと から選ぶ |
| スリープ止めをやめる | すぐ切る |
| フタを閉じても起こしておく | 初回だけ「準備する…」で管理者のパスワードを1回聞く |
| 画面も消さない | 画面の消灯も止める |
| ログイン時に起動 | Mac にログインしたら立ち上げる |

## 自分で切る条件（数字は仮）

| 条件 | AC 電源 | 電池 |
|---|---|---|
| 熱：macOS の判定（`ProcessInfo.thermalState`）が「高い」（`.serious`）以上 | 見る | 見る |
| 電池の残りが 20% 未満 | ― | 見る |
| 電池が 10分で 10% 以上減った | ― | 見る |

- フタの開け閉めに関わらず、入の間はいつも見る
- フタが閉じていれば、切ったあと Mac を眠らせる（`pmset sleepnow`）
- 電源の種類を読めないときは AC として扱う（電池の条件で誤って切らない側）
- 数字は `Sources/WakeCore/Policy.swift` の `SafetyLimits` で変えられる

## 15秒ごとの判断

```mermaid
flowchart TD
    A[15秒ごと] --> B{入？}
    B -- いいえ --> R{眠らせない設定が<br>残っている？}
    R -- はい --> R2[戻すのをやり直す<br>閉じていれば眠らせる]
    R -- いいえ --> Z[何もしない]
    B -- はい --> C{期限が来た？}
    C -- はい --> D[切る<br>閉じていれば眠らせる]
    C -- いいえ --> E{熱が高い？}
    E -- はい --> S[切る<br>閉じていれば眠らせる]
    E -- いいえ --> F{AC 電源？}
    F -- はい --> K[そのまま]
    F -- いいえ --> G{残り 20% 未満<br>または 10分で 10% 減？}
    G -- はい --> S
    G -- いいえ --> K
```

判断は `Sources/WakeCore/Policy.swift`（副作用なし・試験つき）。

## 仕組み

| 場面 | 使うもの | 権限 |
|---|---|---|
| フタを開けている間 | IOKit の電源アサーション | 不要 |
| フタを閉じている間 | `pmset -a disablesleep 1` | 管理者 |

- フタの分は、初回に「準備する…」を押すと、管理者のパスワードを1回聞いて `/etc/sudoers.d/wakekeeper` を置く
  - 中身は、自分のユーザーが `pmset -a disablesleep 0` と `1` だけをパスワードなしで打てる、という1行
  - 熱・電池で切るとき、パスワードを聞かずに元へ戻すために要る
  - 取り消しは、設定の「準備を取り消す…」（そのファイルを消す）
- `disablesleep 1` を入れるのは、「入」かつ「フタを閉じても起こしておく」の間だけ
  - やめる・期限・終了・熱や電池で切るときに `0` に戻す
  - 戻せなかったときは、切のあとも15秒ごとにやり直す
  - 異常終了で残ったときは、次の起動で戻す（「入」を続けるなら入れ直す）
- フタの状態を読めないときは、前の状態のまま扱う

## 記録

`~/Library/Logs/WakeKeeper.log` に1行ずつ書く。秘密（パスワード・ネットワーク名など）は書かない。512KB を超えたら古い半分を捨てる。

```text
2026-12-24 00:47:12 入：ずっと（AC 100%・熱 ふつう）
2026-12-24 00:47:40 フタを閉じた（AC 100%・熱 ふつう）
2026-12-24 00:47:40 眠らせない設定（disablesleep 1）を入れた
2026-12-24 08:09:03 電源：電池に切り替わった（電池 98%・熱 ふつう）
2026-12-24 10:31:55 切：電池の残りが少ない（電池 19%・熱 ふつう・直近10分で 2% 減）
2026-12-24 10:31:55 眠らせない設定（disablesleep 0）を戻した
2026-12-24 10:31:55 眠らせた（pmset sleepnow）
```

（例。時刻と数字は架空）

## 注意

- 止めどきは WakeKeeper では持たない。頼むときに「何時まで」と決める
- 手で戻すとき：`sudo pmset -a disablesleep 0`

## 試験

```sh
swift test
```

## ライセンス

[MIT](LICENSE)。無保証。電源まわりの設定（`pmset`・sudoers）を変えるので、中身を読んでから使ってください。
