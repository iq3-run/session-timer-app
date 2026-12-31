# ライセンス一覧の画面

作成: 2026-12-31 JST

- 設定画面の「このアプリについて」から、Flutter標準の`showLicensePage`を開きます。
- 一覧はFlutterがパッケージの`LICENSE`から自動で作るため、手で保守しません。
- AndroidのネイティブライブラリはFlutterの一覧に入らないため、`lib/core/licenses/android_licenses.dart`で登録します。本文は`assets/licenses/`に置きます（Apache 2.0はAPK内の同梱ファイル、protobufと`desugar_jdk_libs`は配布元の`LICENSE`）。
- 区分は、2026-12-31 JSTに各ライブラリのPOMで確認しました。protobufの2件がBSD 3条項、`desugar_jdk_libs`がGPL v2＋クラスパス例外で、ほかはApache 2.0です。
- ライブラリが増えたときは手で追記します。
- プライバシーポリシーは別の作業です（D7の決定が必要）。
