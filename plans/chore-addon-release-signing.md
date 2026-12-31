# chore: LINE 未読アドオンの release 署名

2026-12-31 JST

## 背景

アドオンと本体は署名レベルの権限で連携するため、配布する APK は同じ鍵で署名する必要がある。
アドオンには release の署名設定がなく、手作業で `apksigner` をかけるしかなかった。

## 方針

- `addons/line-unread/app/build.gradle.kts` が、本体の `android/key.properties` を読んで release 署名する。
  相対パスの `storeFile` は、本体と同じく `android/app` を基準にする。
- 鍵がないときは署名なしにする。本体と違い debug 鍵へは代用しない（本体とつながらない APK ができるため）。
- README にビルドと署名確認の手順を書く。
- 鍵は CI に置かない。CI は debug ビルドに加え、鍵なしの release ビルドで署名なし APK ができることを確認する。

## 確認

- 鍵がある状態: `assembleRelease` の APK の証明書が、本体の release APK と一致する。
- 鍵がない状態: `app-release-unsigned.apk` ができる。
