# Changelog

## Unreleased

## [0.13.0] - 2026-12-31

### Changed

- 書き出し時の同名ファイル回避、関連RAW・JPEG・XMPの候補探索、XMPの安全検査、元名からの除外文字列処理を効率化しました。
- 選択写真や設定が変わったとき、古いファイル名プレビューに必要なメタデータ取得を可能な範囲で中断するようにしました。
- 命名規則とメタデータの優先順位、原本・既存出力の保護、C2PA除去の安全条件は変更していません。

### Added

- 書き出し画面に診断用の性能計測ログを追加しました（既定OFF）。処理工程ごとの時間と件数を確認できます。性能計測行に写真名・パス・メタデータ値は含みません。

### 検証状況

- macOSのLightroom Classic 16.1で合成画像を使った比較を実施しました。通常の100枚・500枚書き出しでは処理時間の差は小さく、既存の連番ファイル500個を避けて1枚を書き出す条件では中央値が約20.8%短くなりました。試験条件と詳細は[性能計測](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/v0.13.0/docs/performance.md)を参照してください。
- 旧版と改修版の新規出力3,330対、既存衝突ファイル1,500対で名前・件数・JPEGの符号化内容・ICCプロファイルが一致しました。入力1,210ファイルのSHA-256は不変でした。通常の書き出し画面からの試験でも1枚の出力と診断ログを確認しました。
- 今回の実機試験では実RAWの現像、プロファイルが異なる仮想コピー、真正な署名を含むC2PA文書、NAS転送は未検証です。
- macOSとWindowsで共通ZIPの自動テストを実施しています。WindowsのLightroom Classic実機は未検証です。

## [0.12.0] - 2026-12-24

### Added

- 撮影日時・カメラメーカー・機種・レンズ名をLightroomのカタログから取得する設定を追加（既定OFF）。プレビューと書き出しで同じ取得設定を使用。

### Changed

- JPEG・RAF・DNG・XMPのメタデータ取得、診断、C2PA / JUMBF除去をLightroom SDKとLua 5.1で処理。ExifTool、Perl、dkjsonの同梱と実行ファイル選択欄を廃止。旧プリセットの実行パスは使用しません。
- カタログ設定OFFでは従来のXMP → RAW → JPGの項目別優先順位を維持。フィルムシミュレーションには書き出しJPEGの既知の現像プロファイルを優先します。
- C2PA削除時は今回の生成JPEGから新しい作業ファイルを排他作成し、対象外の全バイトとJUMBFの残存を検査します。破損や未対応の構造では処理を停止します。
- 進捗に書き出し予定件数を表示。レンダリング開始前の取消しでは、レンダリングを開始しません。
- 後処理のアプリパス欄と選択ボタンを横一列に配置し、「指定したアプリケーションで開く」の選択時にだけ有効化。
- macOS Apple SiliconとWindows x64の配布ZIPを一本化。CIでは同じZIPを両OSで検証します。
- 配布ZIPは新しいフォルダーに展開してください。旧版のフォルダーへの上書き展開では、以前の実行ファイルが残る場合があります。

### 検証状況

- macOSのLightroom Classicで動作確認済み（利用者報告）。
- GitHub ActionsではmacOSとWindowsの両方で共通ZIPを使ったLua動作検証に合格。WindowsのLightroom Classic実機では未検証です。

## [0.11.0] - 2026-12-23

### Added

- FILM SIMULATION の FORTE CHROME に対応。撮って出し JPG・RAF、Lightroom の XMP・書き出し JPG から取得し、`{FilmSim}` を `FORTE-CHROME` と表示。

### Fixed

- 仮想コピーで変更したフィルムシミュレーションが書き出し JPEG に記録されていても、元画像の XMP の値で命名される問題を修正。
- 書き出し JPEG に既知の現像プロファイルがない場合は、従来どおり元の XMP → RAW → JPG の順に判定します。書き出し前のプレビューと最終名は異なる場合があります。

### Changed

- 同梱の ExifTool を 13.59 から 13.70 に更新しました。

## [0.10.5] - 2026-10-24

### Fixed

- Node.js 24でmacOSにも再現した依存取得時のHTTP解析エラーを解消するため、CIの取得をPython標準HTTPSへ統一。固定URL・SHA-256検証を維持し、不一致や既存ファイルを上書きせず停止。
- WindowsとReleaseの取得処理を共通化し、通信失敗・破損・キャッシュ不一致・並行書き込みの回帰テストを追加。


## [0.10.4] - 2026-10-24

### Fixed

- Windowsの日本語設置パスで同梱ExifToolがPerl DLLを見つけられない問題を、既存の8.3短縮パスでの起動により修正。短縮名が利用できない非ASCII設置先・作業先では明確なエラーを表示。
- Windows checkoutの改行変換による固定dkjsonのハッシュ不一致を防ぎ、原版のLFバイトを保持。
- Windows上の依存取得を固定URL・SHA-256付きPython HTTPSで実行し、Node.jsのHTTP解析エラーを回避。
- 公式定義でNode.js 24対応を確認したActionsへ更新し、Node.js 20の非推奨警告に対処。ワークフロー内のNode.jsも24へ統一。
- PRでWindows ZIP生成と実プラグイン用ランナーの日本語パスでの起動・JPEG読取・入力不変を確認。起動失敗の標準エラーを記録。

### Known limitations

- Windowsの8.3短縮名が利用できない環境で非ASCII設置先・作業先を使う場合は未対応です。短縮名の有効化やOS設定の変更は行いません。
- Lightroom Classic上のWindows操作は引き続き未検証です。macOSはad-hoc署名のみです。

## [0.10.3] - 2026-10-24

### Added

- Lightroom ClassicのJPEG書き出しで、撮影日時・カメラ・レンズ・フィルムシミュレーション・元名を使う9種のトークンとプレビューに対応。
- XMP → RAW → JPGの項目単位のメタデータ解決、RAF / DNG探索、同一メーカーの省略、元名から複数の指定文字列を削除する設定を提供。
- 標準の保存先・透かし、保存後のFinder / Explorer表示・指定アプリ起動に対応。
- ExifToolを同梱したmacOS Apple Silicon / Windows x64のZIP生成とSHA-256検証、今回生成したJPEGだけのC2PA / JUMBF削除に対応。
- バージョンタグからOS別検証を経てGitHub Release下書きを作成。公開は手動。

### Fixed

- 処理終了の集計ダイアログを廃止し、警告はログ、書き出し失敗はLightroomのエラー報告へ記録。表示名を「Fuji Photo Renamer」へ統一。
- v0.10.2のRelease準備が版別CHANGELOGの欠落で停止した問題を解消するため、版とリリースノートをそろえた0.10.3を準備。エラーに対象版・修正方法を表示し、PRで実リポジトリのリリース情報を検証。

### Known limitations

- macOSはad-hoc署名のみで、Developer ID署名・公証はありません。
- WindowsでのLightroom操作は未検証です。Windows同梱ExifToolの起動確認は初回のReleaseワークフローで実施します。

## 開発履歴（初回リリース準備以前）

以下は開発段階ごとの追加・変更記録です。現在の機能一覧・制約は上の版別ノートとREADMEを参照してください。

### Fixed

- プラグイン名と書き出し先の表示名から「開発検証版」を削除。

- 処理終了ダイアログを警告・失敗時も含めて廃止（0.10.2.26）。書き出し失敗はLightroom標準のエラー報告、メタデータ・後処理の警告はSDKログへ記録。
- ファイル名トークン9個を1行に配置し、除外欄の操作説明を簡潔化。「後処理」の見出しを短縮。
- 除外文字列の編集開始/完了で書き出しを制御し、Returnによる誤書き出しを防止（0.10.1.25）。末尾追加の改行ボタンを削除し、MacはOption＋Return、WindowsはCtrl＋Jを使って改行する案内を表示（Windows実機未確認）。
- 正常終了時の情報ダイアログを廃止し、警告・失敗時の通知を維持。

### Added

- バージョンタグからテスト・OS別ZIP生成・Windows同梱ExifTool検証を経てGitHub Release下書きを作成するワークフローを追加。版・リリースノート・添付物ハッシュを検証し、自動公開と既存Releaseの上書きは行わない。
- 元名の除外文字列を複数指定できる設定を追加（0.10.0.24）。元名のstemから削除した後にテンプレートを展開し、プレビューと実保存に反映。
- 標準の透かし欄と、最終JPEGのFinder / Explorer表示・指定アプリ起動の後処理欄を追加。プリセット保存、失敗・キャンセル時の安全性を検証。
- macOSパッケージのPerlと全Mach-Oモジュールに明示的なad-hoc署名と厳密検証を追加（0.9.2.23）。署名後のハッシュ・対象一覧をmanifestへ記録。Developer ID・公証・Gatekeeperの設定変更は行わない。
- Phase 12の固定版ExifTool準備・OS別ZIP生成、ハッシュ検証・ライセンス通知・パッケージmanifestを追加。macOSはApple Silicon専用とし、同梱用Perlをソースからビルド。バイナリはGitへ追加しない。

- Phase 11の必須ケース対応表・手動Integration Testと、Python標準ライブラリによるテスト一括実行を追加。所有確認、メタデータ統合境界、EXIF/XMP/ICC保持、C2PA削除後の保存失敗を補い、Lua 622件と実行補助14件を検証。

- Phase 10のC2PA/JUMBF削除をJPEG限定で追加。SDK由来の所有ハンドルから新規作業出力を作り、独立JPEG保持検証とExifTool再読取の成功後だけ保存。
- JPEG core検証、合成・実JPEGコピーのネイティブ検証、ON/OFF・失敗・キャンセルの回帰とADRを追加。元画像は変更せず、実JPEGの非JUMBFバイト・画素・入力SHA-256不変を確認。

- Phase 9 の書き出し統合を追加。元画像から探索・読取・項目統合・テンプレート展開・整形・衝突候補生成を行い、標準保存先へ非上書きコピー。
- 検証用 ExifTool パスと選択写真の非同期プレビューを追加。パイプライン24、プレビュー11、実 ExifTool 合成連携4ケースを検証。元画像の書き込みや C2PA 削除は追加しない。

- Phase 8 の ExportDialog を追加。テンプレート入力・即時サンプルプレビュー・RAW 探索方法・メーカー省略・C2PA 設定とプリセット対象を宣言。標準保存先を継続利用。
- SDK 境界 28 件と手動確認手順を追加。不正設定と未実装の C2PA ON は書き出しを拒否し、監視を終了時に解除。実写真取得と命名保存への統合は未実装。

- Phase 7 の純 Lua FilenameSanitizer / CollisionResolver を追加。禁止文字、制御文字除去、UTF-8・予約名・長さ制約、既存名と予約名からの連番候補に対応。
- Phase 7 core 76 件と統合診断の整形・仮想衝突例を検証。実保存と Phase 8 以降は未実装。

- Phase 6 の純 Lua TemplateParser / TokenResolver を追加。13 トークン、意味に基づくメーカー省略、欠落区切り整理と診断候補 ON/OFF に対応。
- Phase 6 core 64 件と既存連携の候補表示・入力不変を検証。書き出し統合と Phase 7 以降は未着手。

- Phase 5 の純 Lua ManufacturerNormalizer と比較表示を追加。既知の FUJIFILM 別名、TAMRON / SIGMA、未知メーカーのキー比較に対応。元 Metadata は不変。
- Phase 5 core の 32 件と統合診断の比較表示を検証し、仕様・手動手順を追加。出力省略と Phase 6 は未実装。

- Phase 4 の純 Lua MetadataResolver と統合診断を追加。XMP → RAW → JPG の項目別採用、型・数値・日時検証、採用元・欠落・不採用理由を記録。
- Phase 4 の core 59 件・macOS 合成連携 6 件のテストと仕様文書を追加。Phase 5 以降は未着手。

- Phase 3 の読み取り専用 MetadataSourceResolver と探索診断メニューを追加。3 モード、RAF / DNG、XMP、拡張子大小文字、曖昧性検出に対応。
- Phase 3 の境界 43 件・macOS 合成配置 9 件のテストと検証記録を追加。Phase 4 以降は未着手。

- Phase 2 の読み取り専用 ExifTool ラッパー、OS 別の期限付き runner、単体診断メニューを追加。
- dkjson 2.11 を公式 SHA-256・ライセンス付きで固定し、合成フィクスチャと Phase 2 テスト・検証記録を追加。
- ExifTool 13.55 で許諾済み X-H2S RAF の必要項目取得と SHA-256 不変を確認。Phase 2 は 83 件、Phase 1 の回帰は 66 件成功。

- Phase 1 の JPEG 一時レンダリング・固定命名・保存先選択に限定した最小 SDK プラグインを追加。
- Lua 5.1 の SDK 境界テストと Phase 1 の手動検証・API 出典・未解決事項の記録を追加。実機での成立性は未確認。

- 開発用ディレクトリとドキュメントの雛形を追加。
- Lightroom Classic 専用の要件、責務分離、メタデータ解決、13 トークン、C2PA 削除、ExifTool 同梱、テスト方針を定義。
- 未検証の技術検証 6 項目と、その手順・合格条件を記載。
- core / infrastructure / ui / lightroom と単体・結合テストのディレクトリを追加。本体コードは未実装。

### Changed

- 前回設定で元名 JPEG とテンプレート名 JPEG が残る経路に対処し、検証済み SDK 生成ファイルだけを非上書きで移動。最終名一致は再コピーせず、生成 JPEG の読取元除外と保存先退避の再適用を追加。

- トークン値の前後・連続空白を整理してハイフン化し、大小文字とテンプレートのリテラルを保持。Rust 版の既知 FilmSim 表示名に合わせて CLASSIC-Neg、PRO-Neg-Std 等へ変換。元 Metadata は不変。

- ユーザー指示により Sequence トークン・ボタン・セッション連番を廃止。通常は番号なし、衝突時だけ _001 / _002 を付与。旧末尾のトークンを UI で移行。

- ユーザー指示により ISO / FocalLength トークンとボタンを削除し、10 トークンへ整理。SDK 14.3 の公開 API でキャレット挿入を確認できないため、末尾追加を維持。

- ユーザー指示により Extension を廃止し、拡張子を常に自動付加。旧プリセット末尾のトークンを移行し、12 個のトークンを末尾へ追加するボタンを追加。

- DNG / JPG の既知編集プロファイルを旧 MakerNotes より優先し、FilmSim の採用ファイル・タグを統合診断へ追加。ユーザーが DNG 書き出しの実ケースで変更後 FilmSim 取得成功を確認。

- 新規 Phase3Diagnostic が SDK に認識されないエラーへ対処し、既存 Phase2Diagnostic を共通入口に変更。読取・探索処理は別ファイルを絶対パスで読み込む方式へ統一。

- fphoto-renamer の取得ロジックを参考に、XMP の CRS LookName / CameraProfile から既知の FilmSim を解決。実 XMP の PROVIA 取得と RAW / XMP の SHA-256 不変を確認。未知名の誤認防止を含め Phase 2 テストを 83 件へ拡張。

- SDK の ExifToolLoader 名前検索エラーを回避するため、検証メニューと依存モジュールの読み込みを絶対パスの loadfile に統一。名前検索失敗を再現する回帰テストを追加。

- Lightroom 独自 require へサブフォルダー名を渡して発生するエラーを修正。ルートの ExifToolLoader と dkjson を使用し、テストにも script name 制約を追加。

- Phase 2 の単体診断を File / Library 両方のプラグインエクストラへ登録し、読み込み版確認用に `0.1.5.6` へ更新。

- Phase 1 の保存先を標準の「書き出し場所」へ変更。特定フォルダー、元画像と同じフォルダー、サブフォルダー等を利用できるようにし、一時レンダリングと非上書きコピーは維持。境界テストは 66 件に拡張。

- AGENTS.md と README.md をプロジェクト固有の開発・安全ルールに更新。
- .gitignore を生成物、第三者配布物、秘密情報、非公開テスト素材向けに整理。
