# 段階別の開発・検証経緯

> **履歴資料**：当時の実装・検証記録です。旧版の設定やコマンドは現行手順ではありません。[現在の利用・開発手順](../README.md)・[整理前の文書原本](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/development-history.md)。

READMEから移したPhase 1〜10の説明です。各段階での対象範囲や制約を振り返る記録であり、現在のインストール手順ではありません。「未統合」「同梱物なし」「固定test_命名」などの説明は、その段階の状態を表します。記載されたバージョン番号は移動前のREADMEの値を保持しており、各Phaseの当時の版を示すものではありません。

現在の利用・ビルド手順は[README](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/README.md)、設計と各Phaseの詳細記録は[ドキュメント一覧](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/README.md)を参照してください。Phase 11・12の経緯も一覧から参照できます。

## Phase 1 の検証記録（旧版）

以下は固定 `test_` 命名だった Phase 1 の手順です。この記録内のPhase 9は統合時点の確認手順です。現在の利用方法はREADMEを参照してください。

1. Lightroom Classic の「ファイル → プラグインマネージャー → 追加」で `src/FujiPhotoRenamer.lrplugin/` を選択する。
2. 複製した元画像を専用カタログへ登録し、書き出し先として「Fuji Photo Renamer — 開発検証版」を選ぶ。
3. 標準の「書き出し場所」で「特定のフォルダー」または「元の写真と同じフォルダー」を選び、必要なら「サブフォルダーに保存」を指定して JPEG を書き出す。
4. 指定先の `test_DSCF1234.jpg` のような出力と元画像のハッシュ不変を確認する。同名ファイルがある場合は失敗する。

「後でフォルダーを選択」やデスクトップ等の保存先も利用できます。同名ファイルは標準の「既存のファイル」の設定にかかわらず拒否します。この検証版ではカタログへの追加とスタック追加は適用しません。旧版からはプラグインを再読み込みし、書き出し画面を開き直してください。

SDK 宣言の最低バージョンは 11.0 です。これは確認済みの Classic 動作バージョンを意味しません。完全な確認手順、API の出典、未解決事項は [Phase 1 検証記録](phase1-lightroom.md) を参照してください。

## Phase 2 の単体確認

プラグインを再読み込みし、「ファイル（またはライブラリ）→ プラグインエクストラ → メタデータ取得 / 入力ファイル探索を検証…」から「ExifTool でメタデータ取得」を選び、検証用 ExifTool 実行ファイルと写真を選びます。今回は `/opt/homebrew/bin/exiftool` で macOS ネイティブ読み取りを検証しました。macOS の Lightroom 内でも、ユーザーが同じ XMP の FilmSim 取得成功を確認しています。

メニューが出ない場合は、プラグインマネージャーでパスがこのリポジトリの `src/FujiPhotoRenamer.lrplugin/`、表示名が「Fuji Photo Renamer — 開発検証版」、バージョンが `0.10.1.25` であることを確認します。「プラグイン作成者ツール」から再読み込みし、改善しなければ Lightroom Classic を再起動してください。

XMP の FilmSim は、既知の Lightroom Look / CameraProfile に対応します（例：Camera PROVIA/Standard → PROVIA）。未知のプロファイルは未取得として扱います。

診断メニューは元画像を読み取るだけです。書き出し名は Phase 1 の固定ルールのままで、テンプレート・項目別マージにはまだ統合しません。探索は Phase 3 の単体機能です。同梱用 ExifTool ペイロードは未準備です。API、タグ、実データ結果、残課題は [Phase 2 記録](phase2-exiftool.md) を参照してください。

## Phase 3 の探索確認

プラグインを再読み込みし、バージョン `0.10.1.25` を確認します。「ファイル（またはライブラリ）→ プラグインエクストラ → メタデータ取得 / 入力ファイル探索を検証…」で「XMP / RAW / JPG の探索」を選び、元 JPG / JPEG / RAF / DNG を選びます。3 モードの探索結果を表示し、ExifTool は実行しません。

RAF / DNG と XMP の拡張子は大小文字不問、stem は完全一致です。複数候補は推測で選ばずエラーにします。原画像の書き込み、メタデータの読取・マージ、書き出しへの統合は行いません。macOS の探索診断の基本動作はユーザー報告で確認済みです。[Phase 3 の仕様・確認手順](phase3-metadata-sources.md)

## Phase 4 の項目単位統合

共通検証メニューで「ExifTool でメタデータ取得」→「XMP → RAW → JPG を統合」を選び、検証用 ExifTool と元 JPG / RAW を指定します。関連入力を探索して読み取り、各項目の値と採用元を表示します。SDK・ExifTool に依存しない core が項目ごとに有効性を検証し、下位の入力で欠落を補います。

書き出し処理への統合は行いません。メーカー比較・命名候補は後続 Phase で診断へ追加しています。[Phase 4 の仕様・手動確認](phase4-metadata-merge.md)

## Phase 5 のメーカー比較

統合診断の末尾で、CameraMaker / LensMaker の比較キーと同一判定を確認できます。FUJIFILM の既知表記揺れ、TAMRON / SIGMA、未知メーカーの ASCII 大小文字・空白揺れに対応します。元のメタデータやファイル名は変更しません。[Phase 5 の仕様と手順](phase5-manufacturers.md)

## Phase 6 の命名候補

同じ統合診断で、固定サンプルテンプレートのメーカー省略 ON/OFF の候補名、空欄・省略項目を表示します。拡張子は JPEG を想定します。ファイルの保存・リネームは行いません。設定 UI と任意テンプレート入力は Phase 8 に残します。[Phase 6 の仕様と手順](phase6-templates.md)

## Phase 7 の安全処理と衝突例

統合診断で「Phase 7 整形後」と、同名があると仮定した `_001.jpg` / `_002.jpg` の候補を表示します。実保存先の探索・予約・保存は行いません。core は OS の比較規則を明示した名前配列を受け取る設計です。[Phase 7 の仕様と手順](phase7-filename-safety.md)

## Phase 8 の書き出し設定 UI

書き出し先「Fuji Photo Renamer — 開発検証版」にテンプレート、サンプルプレビュー、RAW 探索方法、メーカー省略、C2PA 削除設定を追加しました。トークンボタンはクリックでテンプレート末尾へ追加します。拡張子は必ず自動付加します。テンプレート入力とメーカー省略でプレビューが更新され、設定は書き出しプリセット用に宣言しています。Phase 8 時点の保存名は `test_<元名>.jpg` でした。現行は Phase 9 のテンプレート保存です。Phase 8 時点は C2PA ON を拒否していましたが、現行の削除・検証は Phase 10 に接続済みです。[Phase 8 の仕様・手動手順](phase8-export-dialog.md)

## Phase 9 の書き出し統合

1. プラグインを再読み込みして `0.10.1.25` を確認し、「Fuji Photo Renamer — 開発検証版」の書き出し画面を開く。
2. 「ExifTool 実行ファイルを選択…」で開発用ツールを指定する。空欄の場合は同梱パスを使いますが、同梱物はまだありません。PATH は探索しません。
3. テンプレートと標準の「書き出し場所」を設定する。C2PA 削除は OFF。
4. 必要なら「選択中の写真でプレビューを更新」を押す。書き出しは各写真から情報を読み直し、テンプレート名で保存します。同名は `_001`、`_002` を付加します。

例：`{DateTime}_{CameraMaker}_{Camera}_{FilmSim}_{Original}`。拡張子は自動付加します。選択写真のプレビューは実際の書き出し対象・衝突名の確定値ではありません。元 RAW / JPG / XMP は読み取り専用です。[Phase 9 の手動検証・SDK 出典・制約](phase9-export-integration.md)

## Phase 10 の C2PA / JUMBF 削除

「書き出し JPEG の C2PA / Content Credentials を削除する」を ON にすると、SDK生成結果から新しい作業コピーを作り、JUMBFを削除します。元RAW/JPG/XMPは変更しません。ExifTool再読取とJPEGの非JUMBFバイト保持検証が成功したコピーだけを保存します。既定OFFです。64 MiB超や未対応・破損構造、警告・削除失敗は拒否します。[Phase 10 の仕様・手動検証](phase10-c2pa.md)
