# keystore

`shared-debug.keystore` は、**debug ビルドだけ**に使う、公開の鍵です。

- パスワードは `android`、別名は `shareddebug`。秘密ではありません。リポジトリを見られる人は誰でも、
  この鍵で署名したアプリを作れます。
- 使う目的は 2 つです。
  - CI や手元で作った debug の APK を、毎回の上書きインストールで入れられるようにする。
    以前は実行のたびに鍵が変わり、前に入れた APK の上には入りませんでした。
  - 本体とアドオン（`addons/`）を同じ署名にする。アドオンとの連携が、署名レベルの権限で
    守られるため（#132）。
- パスワードと別名は、`android/app/build.gradle.kts` にも書いてあります。鍵を作り直すときは、
  両方を更新してください。

## release には使いません

- release の署名は `android/key.properties`（ignore 済み）の鍵で行います。ここでいう「配布する
  APK」は release のことです。CI の成果物の debug APK は、動作確認用で、配布用ではありません。
- `key.properties` が無いときの release の代用は、今までどおり、各自の端末の標準の debug 鍵です。
  共有の鍵ではありません。そのため、そうして作った release の試作 APK は、共有の鍵の debug
  APK の上には入りません（逆も同じです）。

## 公開の鍵のリスク

この鍵で署名した他のアプリは、debug 版の本体やアドオンが定義する署名レベルの権限を取れます。
debug 版を入れた端末では、署名による連携の保護は実質ありません。

- debug 版は、実際のデータ（実際の LINE のメッセージなど）を扱う運用には使わない。
- debug 版を入れた端末に、この鍵で署名した信頼できない APK を入れない。
- アドオンの署名レベルの権限で守るものは、debug 版でも安全な範囲にとどめる。

## 使うときの注意

- この鍵で署名した APK を入れた端末では、別の鍵の debug APK の上には入りません。切り替えの
  最初の 1 回だけ、先に入っているアプリをアンインストールしてください。
- `flutter run` などが「Keystore file ... not found」で急に失敗したら、鍵のファイルが消えて
  います。`git checkout keystore/` で戻してください。

## 鍵の作り方（変更が要るときだけ）

```bash
keytool -genkeypair -keystore keystore/shared-debug.keystore -storepass android \
  -keypass android -alias shareddebug -keyalg RSA -keysize 2048 -validity 36500 \
  -dname "CN=Session Timer Shared Debug Key (public - debug only), O=session-timer-app"
```
