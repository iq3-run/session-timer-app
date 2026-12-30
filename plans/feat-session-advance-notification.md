# feat: セッションの○日前に通知する (#131)

決定の経緯は #131 のコメント（2026-12-30 JST）。

## 仕様

- 通知チャンネル: フラッシュ通知（`flash_points_v2`、重要度 max）と分けて、`session_advance`（名前「○日前の通知」、重要度は標準）を使う。Android の端末の設定で個別にオフや重要度の変更ができる（iOS はチャンネルがないため区別しない）（2026-12-31 JST に決定）。
- iOS の予約上限（64件）: iOS では日時の近い順に64件だけを予約し、遠い通知が直近のフラッシュ通知を押し出さないようにする。漏れた分は次の予約し直しで入る。
- フラッシュ通知と「○日前の通知」の両チャンネルは、アプリの起動時に作る（最初の通知の前から端末の設定で変更できる）。
- 対象: 現在選択中の組（`sessionEventsProvider`）の、種別ごとに通知をオンにしたイベント。
- 日数: 「○日前」を複数指定できる。初期値は未設定（通知なし）。
- 時刻: 全体で1つ。初期値は 09:00。
- A/B 日程: A と B の両方を通知する。系統が A/B のイベントだけ、イベント名の前に `[A]` / `[B]` を付ける。
  共通（`SessionTrack.common`）のイベントは系統表記なしで1件だけ通知する（A/B で重複させない）。
- 文面: `<日数>日後: [A] 2WE（<日付>）`（A/B のイベント）、`<日数>日後: OR（<日付>）`（共通のイベント）。
  イベント名はスケジュール画面の表記（例: 2WE）。
- 設定の置き場所: 日程設定画面（`session_schedule_settings_screen.dart`）。

## 実装方針

既存の通知パイプラインを使う。`notificationCandidateEventsProvider` が返す `FlashEvent`（id・instant・label・kind。kind で通知チャンネルを選ぶ）に、
○日前のイベントを足すだけで、`NotificationScheduler` の再予約と `NotificationService.rescheduleAll` がそのまま働く。

1. 設定の保存: 種別ごとのオン・オフ、日数の一覧、通知時刻を `SharedPreferences` に保存する
   （`flash_points_controller.dart` の保存・読み込みの作りに合わせる）。読み込み前は null にして、
   「予約が空」と誤認して既存の通知を消さない。
2. イベント生成: `advanceNotificationEvents(events, settings)` を純粋関数で作る。
   過去になったものは作らない。○日前の日付は `Duration(days: n)` を引かず、対象日から
   `DateTime(year, month, day - n, hour, minute)`（端末のローカル時刻）で組み立てる（夏時間をまたいでも時刻がずれない）。id は「イベント id＋日数＋日付」で、日程を動かすと別 id になるようにする。
3. 結線: `notificationCandidateEventsProvider` で、日程設定の読み込みを待って結合する。
4. UI: 日程設定画面に、種別のチェック、日数の追加・削除、通知時刻のピッカーを置く。
5. 再起動: `AndroidManifest.xml` に `android.permission.RECEIVE_BOOT_COMPLETED` と、
   `com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver`（`exported="false"`）を追加する。
   intent-filter は `android.intent.action.BOOT_COMPLETED`、`android.intent.action.MY_PACKAGE_REPLACED`、
   `android.intent.action.QUICKBOOT_POWERON`、`com.htc.intent.action.QUICKBOOT_POWERON`。既存コメント（再起動で消える前提）を書き直す。既存のフラッシュ通知にも効く。

## 確認する点

- 他の組のイベントは通知しない（選択中の組のみ）。切り替えると予約し直す。
- 数日先の通知は、端末再起動後も、アプリの更新後（`MY_PACKAGE_REPLACED`）も、アプリを開かずに鳴る（実機）。
- 日数や種別の設定変更、日程の追加・削除・移動で、予約が過不足なく入れ替わる。
- 通知の ID が、既存のフラッシュ通知の ID と衝突しない。
- README と `docs/` の通知の記述を実装に合わせる。

## テスト

- `advanceNotificationEvents`: 種別オフの除外、複数日数、過去の除外、A/B の文面（共通は1件で系統表記なし）、時刻の反映。
- 夏時間は対象外とする。日本のみで使う前提で、夏時間がないため、夏時間のあるタイムゾーンでの検証は行わない（実装は端末のローカル時刻で組み立てる）。
- 設定の保存・読み込みと、読み込み前に null になること。
- 日程設定画面のウィジェットテスト。
