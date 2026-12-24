# fuji-photo-renamer-lightroom-plugin

Adobe Lightroom ClassicからJPEGを書き出す際に、撮影日時・カメラ・レンズ・フィルムシミュレーションなどを使ってファイル名を付けるプラグインです。指定したテンプレートに応じて、カタログや XMP / RAW / JPG の情報を使います。

## できること

- 撮影情報のトークンを組み合わせたファイル名の設定とプレビュー。
- XMP → RAW → JPGの順で、欠けたメタデータを項目ごとに補完。RAF / DNGを同じフォルダーや1つ上のフォルダーから探索。
- カメラとレンズのメーカーが同じ場合に、レンズメーカーを省略。
- `-DxO_DeepPRIME XD2s_XD`など、複数の指定文字列を元ファイル名から削除してからテンプレートを適用。
- Lightroom標準の書き出し場所・サブフォルダー・透かし設定を利用。
- 保存後にFinder / Explorerで表示、または指定アプリで開く。
- 新しく書き出すJPEGだけを対象に、C2PA / Content Credentials（JUMBF）を削除するオプション（既定OFF）。

元RAW・元JPG・XMPは変更しません。同名ファイルがある場合は`_001`、`_002`を付け、既存ファイルを上書きしません。

## 取得元の選択

メタデータ取得、ファイル名の生成、C2PA削除はLightroom SDKとLuaで処理します。固定文字と `{Original}` だけで命名する場合は、入力候補の保護に必要な探索だけを行います。

「撮影日時・カメラメーカー・機種・レンズ名にカタログの値を使う」をONにすると、`{Date}`、`{Time}`、`{DateTime}`、`{CameraMaker}`、`{Camera}`、`{Lens}` の取得元を切り替えられます。記録時刻やレンズ名が変わる場合があるため、既定と旧プリセットはOFFです。取得元は設定欄の下部に表示します。

## ファイル名の例

```text
テンプレート:
{DateTime}_{CameraMaker}_{Camera}_{LensMaker}_{Lens}_{FilmSim}_{Original}

出力例（同じメーカーの省略ON）:
20261008_123456_FUJIFILM_X-H2S_XF200mm-F2-R-LM-OIS-WR_PROVIA_DSCF1234.jpg
```

拡張子は自動で付きます。トークン値の連続空白はハイフンへ変換し、英字の大文字・小文字は保持します。

対応トークンは`{Date}`、`{Time}`、`{DateTime}`、`{Original}`、`{CameraMaker}`、`{Camera}`、`{LensMaker}`、`{Lens}`、`{FilmSim}`です。表示形式や欠落時の扱いは[トークン仕様](docs/tokens.md)を参照してください。

書き出し時の `{FilmSim}` は、今回の JPEG に記録された既知の現像プロファイルを優先します。仮想コピーなどでは、元画像と XMP を使うプレビューと最終名が異なることがあります。書き出し設定で現像情報を除外した場合など、プロファイルを識別できないときは元の XMP → RAW → JPG の順で判定します。

## 動作対象

- Adobe Lightroom Classic（クラウド版Lightroomは対象外）
- macOS Apple Silicon / Windows x64（Intel Macは対象外）
- JPEG書き出し

0.12.0はmacOS Apple SiliconのLightroom Classic 16.1で実機検証を行いました。Windows x64のLightroom実機確認は保留です。[対応形式と検証結果](docs/sdk-lua-migration.md)

## インストールと使い方

1. macOS・Windows共通のZIPを解凍し、`FujiPhotoRenamer.lrplugin/`を任意の場所に置きます。ZIPは下記の手順でビルドできます。
2. Lightroom Classicの「ファイル → プラグインマネージャー → 追加」で、そのフォルダーを登録します。
3. 写真の書き出し画面で「Fuji Photo Renamer」を選びます。
4. テンプレートと「書き出し場所」を設定し、必要に応じてプレビュー・メーカー省略・透かし・後処理を設定して書き出します。

配布ZIPに実行ファイルは含まれません。旧版から更新する場合は新しいフォルダーへ解凍して登録します。旧プリセットに保存されたExifToolパスは無視します。

除外文字列は「除外文字列を編集…」から1行に1件ずつ入力し、「編集を完了」を押します。改行はMacでは **Option＋Return**、Windowsでは **Ctrl＋J** です（Windowsは実機未確認）。設定は書き出しプリセットへ保存できます。

処理終了ダイアログは表示しません。書き出し失敗はLightroom標準のエラー報告で確認でき、メタデータや後処理の警告は[ログ](docs/development.md#書き出しログ)に記録します。

## ビルド方法

Node.js 20以上とPython 3.9以上を用意し、リポジトリのルートで実行します。CIではNode.js 26.15.1とPython 3.15.3を使用します。

```sh
node scripts/package.mjs
```

macOS Apple SiliconとWindows x64で共通のZIPと、そのSHA-256ファイルを生成します。ビルドはネットワーク接続やネイティブコンパイラーを使いません。既定の出力先は `dist/` です。別の場所には `--output <directory>` を指定します。同名のZIPやSHA-256ファイルは置き換えません。[配布物の構成と検査](docs/packaging.md)

## GitHub Release

`Info.lua`と`CHANGELOG.md`の版をそろえてmainへマージし、`v0.10.5`のようなタグをpushすると、GitHub Actionsが共通ZIPを生成し、同じZIPをmacOS Apple SiliconとWindows x64で検証して、ZIPとSHA-256ファイルを添付したRelease下書きを作成します。自動公開はしません。[準備・公開・失敗時の手順](docs/releases.md)

## テスト

Lua / luac 5.1を用意し、リポジトリルートで実行します。

```sh
python3 scripts/run-tests.py --suite core
python3 scripts/run-tests.py --suite sdk
node --test tests/packaging_test.mjs
python3 tests/archive_test.py
python3 tests/run_tests_test.py
```

macOSで実ファイル読み書きを含む全Luaテストを実行します。

```sh
python3 scripts/run-tests.py
```

LuaがPATH上にない場合は`--lua /absolute/path/to/lua --luac /absolute/path/to/luac`を指定します。SDK境界テストはLightroom実機での動作確認とは異なります。[開発・テストの詳しい手順](docs/development.md)

## リポジトリ構成とドキュメント

- `src/FujiPhotoRenamer.lrplugin/`: Lua / Lightroom Classic SDKによるプラグイン本体
- `scripts/`: ZIP生成、配布検証、テスト実行
- `tests/`・`fixtures/`: 単体・結合テストと検証用素材
- `docs/`: 要件、設計、開発手順、技術検証の記録

設計書と段階別の開発・検証記録は[ドキュメント一覧](docs/README.md)にまとめています。変更内容は[CHANGELOG](CHANGELOG.md)、貢献時の指針は[AGENTS.md](AGENTS.md)を参照してください。

## ライセンス

本プロジェクトはMIT Licenseで配布します。ZIPにライセンス本文を含めます。[MIT License](LICENSE)
