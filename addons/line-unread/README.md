# セッションタイマー LINE 未読（アドオン）

セッションタイマー本体に、LINE の**指定したグループの「届いたメッセージの数」**を出すための、
別の Android アプリです（issue 132）。本体とは別にインストールし、入れたときだけ、本体の
「外部パネル」にその数が出る、という設計です。Android だけの機能なので、本体のコードから切り離してあります。

本体側の「LINE 未読」パネルと組み合わせて使います。使う人向けの手順は
[使い方マニュアル](../../docs/user-manual.md)にあります。アドオンの画面では、通知アクセスの許可と、
「接続の確認」（連携用サービスの動作確認）ができます。

試作（`addons/line-notification-probe/`）で確かめた方式をもとにしています。連携の仕様は
`plans/feat-external-panel.md` を見てください。

## 何をするか

- 端末の通知を読み（`NotificationListenerService`）、LINE（`jp.naver.line.android`）の通知だけを見る。
- 会話ごとに、通知が出てから消えるまでに**届いたメッセージの数**を数える。
  LINE は通知に未読数を持たせない（常に 0）ため、`line.message.id` の種類の数を数えている。
- 通知が消えても、数は 0 に戻さない（読んだときも、相手が送信を取り消したときも、同じ通知の消え方をするため、区別できない）。0 に戻すのは、本体からの `MARK_READ`（パネルをタップして LINE を開いたとき、または長押しで「既読にする」）だけ。
- 本体からの問い合わせに、数を答える。送信者と本文は、本体が頼んだとき（`includeBody`）だけ、最新の 1 件か、会話ごとに最新の 20 件までを答える（メモリ上だけ。`MARK_READ`、通知の読み取りの切断、アプリの終了で捨てる。通知が消えただけでは捨てない）。

## 保存・送信しない

- **何もディスクへ書かず、ネットワークも使いません**（INTERNET の権限は持っていません）。
  数も本文も、このアプリのメモリ上だけです。強制停止や再起動で消えます。
- 答える相手は、本体だけのつもりです。連携用のサービスは、本体が定義する署名レベルの権限
  （`com.iq3run.session_timer.permission.PANEL_DATA`）で守られ、さらに、メッセージの送り主が
  このアドオンと同じ署名かを毎回確かめます。本体がまだ権限を定義していないあいだ（本体より先に
  アドオンを入れたとき）は、他のアプリが同じ名前の権限を先に定義できてしまうため、後者の確認が
  守りになります。debug 版は公開の鍵で署名されるので、どちらの確認も実質の保護にはなりません。

## 数について（限界）

- 数は「約 N 件」です。パネルから「既読にする」までに届いた分を数えます。
- アドオンが動き始める前に届いた分は数えられません。そのときは「N 件以上」と表示します
  （通知が持つメッセージの件数が、数えた数より多いとき、または、接続した時点で出ていた通知のとき）。
- LINE の通知なら、メッセージ以外のものでも、会話の候補に出ることがあります（`line.chat.id` が
  ない通知は、名前か通知のキーで区別します）。
- パネルを使わずに LINE で読んだ分は、「既読にする」（パネルの長押し）まで残ります。送信が取り消された
  メッセージも、数えたまま残ります。通知だけでは、読んだのか取り消されたのかを区別できないためです。
  LINE 自体の未読数とは一致しない前提で使います。

## 入れ方

1. 本体（セッションタイマー）を先に入れる。**本体が権限を定義する**ので、本体より先に入れても、
   本体がそれを入れるまで、連携はできません。
2. このアプリを入れる。実際に使うときは、下の「配布用（release）」の APK を使う。開発の確認に使う
   debug 版は、CI の成果物 `line-unread-debug`（Actions の実行の Artifacts）から取り出す。
3. このアプリを開き、「通知へのアクセス設定を開く」から、通知へのアクセスをオンにする。
4. Android 13 以降で、オンにできないときは、アプリを開いたときの案内の手順で、
   「制限された設定」を許可する。
5. 本体に「LINE 未読」パネルを追加し、パネルの設定で見る会話を選ぶ。

debug 版の本体とアドオンは、同じ公開の debug 鍵（`keystore/`）で署名されます。実際の LINE の
メッセージを debug 版に扱わせないでください（`keystore/README.md` のリスクの説明）。

## ビルド

```bash
cd addons/line-unread
gradle :app:testDebugUnitTest :app:assembleDebug
```

`ANDROID_HOME`（または `local.properties` の `sdk.dir`）が要ります。本体のビルドには影響しません。
CI は `.github/workflows/addon-line.yml` です（debug のみ）。

### 配布用（release）

本体と同じ鍵で署名します。先に [本体の README の「リリース署名」](../../README.md#リリース署名android) の
とおり `android/key.properties` を用意してから、次を実行します。

```bash
cd addons/line-unread
gradle :app:assembleRelease
```

出力は `app/build/outputs/apk/release/app-release.apk` です。`android/key.properties` がないと、
署名なしの `app-release-unsigned.apk` になり、端末に入れられません。

つながるのは、同じ `key.properties` でビルドした本体の APK を直接配布する場合だけです。Play ストアから
入れた本体は、Google 側の鍵（Play App Signing）で署名されるため、このアドオンとは接続できません。

配布する前に、本体と署名が同じことを確かめます（`apksigner` は Android SDK の build-tools にあります）。
2 つの `SHA-256 digest` が一致し、`Android Debug` でないことを見ます。

```bash
apksigner verify --print-certs <本体の APK>
apksigner verify --print-certs <アドオンの APK>
```

Gradle の wrapper はこのフォルダにないので、`gradle` がない環境では、本体の wrapper を使えます
（本体を一度ビルドすると生成されます）。リポジトリのルートで実行します。

```bash
android/gradlew -p addons/line-unread :app:assembleRelease
```

配布するときは、[使い方マニュアル](../../docs/user-manual.md)の記載に合わせて、次の名前に変えて渡します
（パスはリポジトリのルートからです）。CI の成果物は debug ビルドなので、配布には使いません。

| ビルドの出力 | 配布する名前 |
| --- | --- |
| `build/app/outputs/flutter-apk/app-release.apk`（本体） | `session-timer.apk` |
| `addons/line-unread/app/build/outputs/apk/release/app-release.apk` | `session-timer-line-unread.apk` |

## 構成

| ファイル | 役割 |
| --- | --- |
| `ConversationTracker.kt` | 数える部分。Android に依存せず、時刻を引数で受けるので、JVM のテストがある |
| `ListenerService.kt` | 通知を読み、`NotificationEvent` にして tracker へ渡す |
| `PanelService.kt` | 本体からのバインドを受け、`Messenger` で数を返す（プロトコル v4） |
| `Protocol.kt` | メッセージの種類と `Bundle` のキー |
| `IntentBook.kt` | 通知が持つ「その会話を開く」操作を、メモリ上だけで持つ。Android に依存せず、JVM のテストがある |
| `Runtime.kt` | tracker・操作の保持と、サービス間の通知 |
| `MainActivity.kt` | 状態の表示と、連携用サービスの動作確認（件数だけ） |
