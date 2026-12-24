# パッケージング

v0.12.0からmacOS Apple Silicon・Windows x64共通のZIPを配布しています。ビルドにはNode.js 20以上とPython 3.9以上が必要です。追加パッケージ、ネットワーク接続、ネイティブコンパイラーは不要です。

## 生成

リポジトリのルートで次を実行します。

```sh
node scripts/package.mjs
```

既定の出力先は `dist/` です。任意の空きディレクトリは `--output <directory>` で指定できます。例えば、旧OS別ZIPや既存配布物を残したまま新しい出力を生成するには、次のコマンドを使用します。

```sh
node scripts/package.mjs --output dist/shared
```

同名のZIP・SHA-256ファイルは上書きしません。古い配布物も自動削除しません。

## 配布物

```text
fuji-photo-renamer-lightroom-plugin-<version>.zip
fuji-photo-renamer-lightroom-plugin-<version>.zip.sha256
```

ZIPには `FujiPhotoRenamer.lrplugin/` と、その中の許可されたLuaソース、MITライセンス、ビルド時に生成するINSTALL.md、PACKAGE_MANIFEST.jsonを収録します。Adobe SDK、テスト用Lua、個人の画像、ExifTool、Perl、dkjson、ネイティブ実行ファイルは収録しません。

マニフェストはスキーマ3で、版、対象（`macos: arm64` と `windows: x64`）、収録ファイルのパス・SHA-256・実行権限を保持します。配布検証はマニフェスト・ソース・ZIPの実内容とSHA-256が一致するか、不要なファイル・実行コードが含まれないかを確認します。

## ZIPの動作確認

macOS上で、日本語・空白を含むフォルダーにZIPを展開して別のテスト用Lua 5.1で命名、同名回避、XMPの読み取り、JUMBF除去、原本のバイト列不変を確認します。Windows x64のCIでも、macOSで生成した同じZIPをテスト用Luaで確認します。テスト用Luaは公式ソースと固定SHA-256を照合してからビルドし、配布ZIPには含めません。

SHA-256ファイルがZIPの内容と一致することは、macOSなら生成・ダウンロードしたフォルダーで、例えば次のように確認できます。

```sh
shasum -a 256 -c fuji-photo-renamer-lightroom-plugin-0.12.0.zip.sha256
```

Windows PowerShellでは `Get-FileHash -Algorithm SHA256` でZIPの値を表示し、対応する `.sha256` の先頭の64桁と比較してください。

CIの詳しい手順は[テスト](testing.md)と[リリース手順](releases.md)を参照してください。WindowsのLightroom Classic実機は未検証です。

旧版の配置方式・同梱依存の記録は[Phase 12の履歴](archive/phase12-packaging.md)に保存しています。旧版のフォルダーへ上書き展開しないでください。
