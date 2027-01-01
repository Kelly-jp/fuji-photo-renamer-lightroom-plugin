# アーキテクチャ

Fuji Photo Renamerの実行時処理はLightroom Classic SDKとLua 5.1で構成します。メタデータ取得、ファイル名生成、JUMBF除去、保存、後処理を分け、ファイルを扱う境界を明確にします。

## 構成と依存方向

```text
Info.lua
  └─ ExportServiceProvider.lua             SDK登録入口・依存の接続
      ├─ ui/ExportDialog.lua               設定・プレビュー
      ├─ ui/ExclusionEditor.lua            除外文字列の作業コピー・編集
      ├─ lightroom/ExportServiceProvider.lua 書き出し手順
      ├─ MetadataLoader.lua                 メタデータ解析の接続
      ├─ infrastructure/                  SDKとファイルI/O
      └─ core/                            純Luaの値処理
```

coreはSDK、実ファイルI/O、OSプロセスに依存しません。インフラとSDKの接続部分が普通のLuaテーブルやバイト列へ変換し、coreへ渡します。ルートの登録入口はSDKモジュールを読み込み、各モジュールには必要な依存だけを引数で渡します。

## モジュールの責務

| モジュール | 責務 |
| --- | --- |
| `Info.lua` | SDK宣言、プラグインの名称・版、書き出しと診断メニューの登録 |
| `ExportServiceProvider.lua` | SDK接続とモジュールの読み込み |
| `ui/ExportDialog.lua` | 設定検証、プリセット、サンプルプレビュー、C2PA・後処理UI |
| `ui/ExclusionEditor.lua` | 登録済み除外文字列の作業コピー、状態遷移、確定と取消し |
| `lightroom/ExportServiceProvider.lua` | 設定の固定、レンダリング待ち、各写真の命名・保存・通知 |
| `MetadataLoader.lua` | メタデータ解析に必要なモジュールの接続 |
| `infrastructure/MetadataSourceResolver.lua` | 対応するXMP / RAW / JPG候補の探索・曖昧性検査 |
| `infrastructure/MetadataReader.lua` | テンプレートに応じたファイル・カタログの取得と項目統合 |
| `infrastructure/FileMetadata.lua` | 読み取り専用ファイル、範囲・読取量・回数の検証 |
| `infrastructure/JpegMetadata.lua` / `TiffReader.lua` / `XmpReader.lua` | JPEG、RAF、DNG、XMPの対象タグ解析 |
| `core/MetadataTags.lua` | タグから命名項目とFilmSimの判定 |
| `core/MetadataResolver.lua` | 入力元の項目単位の採用・有効値検査 |
| `core/TemplateParser.lua` / `TokenResolver.lua` | テンプレート構文と命名候補の生成 |
| `core/ManufacturerNormalizer.lua` / `FilenameExclusions.lua` | メーカー比較と元名からの文字列除外 |
| `core/FilenameSanitizer.lua` / `CollisionResolver.lua` | ファイル名整形と衝突時の次候補 |
| `infrastructure/ExportArtifact.lua` / `core/JpegIntegrity.lua` | SDK生成物の所有確認とJUMBFを除いた作業JPEG、対象外のバイト列検証 |
| `infrastructure/FileSystem.lua` | 入力パス保護、保存先の解決、非上書き保存 |
| `infrastructure/ExportPostProcessing.lua` | 成功した最終JPEGだけを標準SDKで表示、指定アプリへ渡す |

診断メニューは `Phase2Diagnostic.lua` と関連する診断モジュールから現行のLua解析を呼び出します。名称にPhase番号が残っていますが、旧ExifToolを使用する入口ではありません。

## 書き出しフロー

1. プリセットから設定を読み、テンプレートを検証して、必要な取得項目を特定する。
2. Lightroomの標準保存先・ファイル設定・透かしを利用し、SDKのレンダリング完了を写真ごとに待つ。
3. カタログの元画像パスを基準に関連入力を探索する。元のRAW、JPG、XMPと今回の生成JPEGを区別する。
4. 必要に応じてファイルまたはカタログから項目を取得する。FilmSimに限り今回の生成JPEGの既知の現像プロファイルを優先する。
5. 元名から除外文字列を削除し、トークン展開・ファイル名整形で候補名を決める。
6. C2PA除去ONの場合、SDK生成JPEGを検証してJUMBFを除いた新規作業ファイルを作成し、対象外のバイト列とJUMBF残存を確認する。
7. 保存先の候補を確認して衝突を回避し、SDKの移動処理で最終名に保存する。既存ファイルを上書きしない。
8. 保存できたJPEGだけを後処理へ渡す。キャンセル、失敗時に所有を確認できる作業ファイルだけを処理する。

元画像名の除外は関連ファイル探索に影響しません。書き出しJPEGが最終名と同じパスにSDKによって生成済みの場合は、その生成JPEGに不要な番号を追加しない経路を持ちます。

[メタデータ取得仕様](metadata-resolution.md)・[ファイル名のルール](tokens.md)・[JUMBF除去の安全境界](c2pa.md)

## プレビュー、エラー、後処理

プレビューは固定サンプルに実際の命名処理を適用します。写真選択、カタログ、関連ファイルにはアクセスしません。指定アプリのパス検証は命名計算とは別に行います。各写真のメタデータ取得は書き出し時にだけ実行します。

除外文字列は従来どおり改行区切りの設定値です。編集ダイアログはSDKの協調タスク（`LrFunctionContext.postAsyncTaskWithContext`）と独立した一時プロパティを使い、親設定はOK時のみ反映します。終了と例外の両方で編集ガードを解放し、古いダイアログの通知や結果は適用しません。旧値の読み込みだけでプリセットを書き換えません。

外部アプリのファイルパスは後処理欄に表示し、固定の「選択…」ボタンからOS標準の選択画面を直接開きます。除外編集と同じ協調タスクで扱い、キャンセル・選択エラー・選択中の別プリセットへの切り替えでは古い選択結果を保存しません。

入力の欠落と読み取りエラーは区別します。C2PA除去ONで検証が失敗した場合は出力を確定しません。キャンセルは新規処理を止め、確定済みの出力は保持します。失敗は写真単位でLightroomへ通知し、保存後のメタデータ警告や後処理エラーはログに記録します。

標準メタデータ欄への独自コントロール挿入と、標準後処理欄の再利用は公開SDKに対応APIがありません。C2PAを独立セクションに置き、後処理は独自設定欄で `LrShell.revealInShell`、`LrShell.openFilesInApp`、macOSのコマンドには `LrShell.openPathsViaCommandLine` を使います。コマンドには成功した最終JPEGを個別の引数として渡し、SDKの戻り値が0でなければ失敗として記録します。macOSでは実際の終了コード7に対してSDKが1792を返したため、ログにはSDKの戻り値をそのまま記録します。OSごとの符号化を独自に変換しません。任意のシェルコマンドや追加引数は組み立てません。

Export Actionsフォルダーの表示は一時メニュー操作とし、既存の3種類の後処理とプリセット設定から分離します。対象は[Adobe公式の既定保存先](https://helpx.adobe.com/jp/lightroom-classic/desktop/export-photos/export-presets-settings-plug-ins.html)です。macOSではSDKのホームフォルダーを起点に `Library/Application Support/Adobe/Lightroom/Export Actions`、Windowsでは `APPDATA` を起点に `Adobe/Lightroom/Export Actions` を指定します。明示的な操作時だけ既存のLightroom設定フォルダー直下の不足ディレクトリを作成し、macOSは `/usr/bin/open`、WindowsはシステムのExplorerをSDKから起動します。フォルダー内の項目は列挙・実行しません。カタログ固有のプリセット保存設定を使った場合の標準画面との場所の一致は未確認です。

透かしはSDKの標準 `watermarking` 欄に委ね、独自描画しません。

## SDKと技術資料

`Info.lua` の推奨SDKバージョンは16.1、最低対応バージョンは11.0です。最低バージョンの宣言は旧版から変えていません。Lightroom Classic 11.0以上の全バージョンで実機動作を確認したものではありません。利用者はSDKの追加インストールを必要としません。

- [Adobe公式Lightroom Classic SDK](https://developer.adobe.com/lightroom-classic/)：16.1、build `202612111216-abc68d7a` を参照。同梱Guideのp.22–23（SDK宣言）、p.55・58（独自セクションと標準後処理の制約）、p.61（カタログ追加）、p.93（非表示項目のレイアウト）を確認しました。
- 16.1 API Reference：`LrView.simple_list`、`LrDialogs.presentModalDialog`（actionBinding）、`LrBinding.makePropertyTable`、`LrFunctionContext.callWithContext` と既存SDK APIを照合。従来のAPIだけで実装し、16.1専用APIには依存しません。
- 旧[SDK 14.3の参照スナップショット](https://github.com/mingchuno/lightroom-classic-sdk/tree/b3cbd46b716523eb2eb9cf230d440fbecc52e0e5)との照合結果を[テスト](testing.md)に記載します。旧参照資料と公式配布ZIPの同一性は未確認です。

- [Adobe XMP仕様](https://developer.adobe.com/xmp/docs/xmp-specifications/)、[RAFの構造資料](https://wiki.freedesktop.org/libopenraw/Fuji_RAF/)、[ExifToolの富士フイルムタグ資料](https://exiftool.org/TagNames/FujiFilm.html)：メタデータ構造と移行検証の参照元です。製品はExifToolを起動しません。

第三者のSDK資料や実行ファイルはリポジトリ・配布ZIPに収録しません。設計判断は[ADRと履歴](README.md#設計判断と履歴)を参照してください。
