# Feat: アプリ起動中は画面を消灯しない設定

Issue: <https://github.com/iq3-run/session-timer-app/issues/128>

## Scope（2026-12-18、ユーザーとの事前確認事項）

- 端末のシステム設定（画面消灯までの時間）は**書き換えない**。アプリの画面にだ
  け指定し（Android `FLAG_KEEP_SCREEN_ON` / iOS `idleTimerDisabled`）、アプリ
  を離れる・終了すると端末の設定どおりに戻る。追加の権限は不要。
- 初期値は **ON**。設定シートで ON/OFF でき、保存される。
- iOS も同時に対応する（同じプラグインで両OSをカバーできるため）。
- 明るさ設定（#129、無操作時に暗くする）は**別 PR**。ON/OFF（消灯しない）と
  暗くする/暗くしないは別の軸として扱う。

## 設計

- 依存追加: `wakelock_plus`。以前 `chore-remove-unused-deps-and-minify.md` で
  未使用のため外した依存だが、今回は実際に使うため再導入する。
- `KeepScreenOnController`（`MutationQueueNotifier<bool>`、キー
  `keep_screen_on`、既定 ON）。値が bool でない保存値は既定値に戻す。
- `screenWakeLockProvider`: `wakelock_plus` を包んだ関数型。テストで差し替える。
- `KeepScreenOnScheduler`: アプリ根に置くウィジェット。設定が読み込まれた時と変
  更された時に反映し、破棄時に解除する。読み込み中・失敗時（値なし）は何もしな
  い。プラットフォーム失敗は握りつぶして `debugPrint`（`HomeWidgetScheduler`
  と同じ許容）。
- 設定シートに「画面表示」セクション（スイッチ＋補足文）を追加。

## テスト

- コントローラー: 既定ON・保存値の読み込み・不正値のフォールバック・保存・保存
  失敗。
- スケジューラー: 既定ONで反映・保存済みOFFの反映・変更への追従・破棄時の解除・
  プラットフォーム失敗の許容。
- 設定シート: スイッチの初期値・OFFへの切り替えと永続化・スクリーンリーダー用
  ラベル。

## 動作確認（未実施）

実機/エミュレータで縦・横の両方を確認する（CLAUDE.md「実機・エミュレータでの動
作確認」）。確認項目: ON 中は端末の消灯時間が過ぎても点灯し続ける／OFF にすると
端末の設定どおり消灯する／アプリを離れると元に戻る。
