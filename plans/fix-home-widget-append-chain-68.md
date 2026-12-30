# fix: home_widget を 0.11.0 に上げて WorkManager APPEND チェーン汚染を解消する (#68)

## 原因

`home_widget` 0.9.3 の `HomeWidgetBackgroundWorker` は `ExistingWorkPolicy.APPEND` で登録する。
アプリ未起動でコールバック未登録のままウィジェットを操作すると先頭の作業が失敗し、
後続の作業が起動後も実行されなくなる。

## 対応

上流の 0.11.0 で修正済み（`APPEND_OR_REPLACE` に変更、changelog の "Prevent WorkManager APPEND chain poisoning (#404)"）。
`pubspec.yaml` を `^0.11.0` に上げ、`pubspec.lock` は `home_widget` の行のみ更新する。

- 0.10.0（フォント・アイコン、プレビュー）と 0.11.0（生成ウィジェットの色）の破壊的変更は、いずれも生成ウィジェット関連で、本アプリは生成機能を使わないため影響しない。
- code-reviewer が、0.11.0 のソースと本アプリの利用 API（Dart・Kotlin・マニフェストの action）に互換性の問題がないことを確認済み。
- Dart 側で使う API は `registerInteractivityCallback` のみ。

## 確認

- `flutter analyze` / `flutter test`: 変更前の main と同じテスト失敗（`aligned_ticks` 等、ローカル Flutter が CI より古いため）のみ。
- 実機（要確認）: アプリ未起動でウィジェットのボタンを押す → アプリ起動 → ボタンが再び効くこと。
