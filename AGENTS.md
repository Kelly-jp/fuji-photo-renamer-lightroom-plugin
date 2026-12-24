# Repository Guidelines

## 対象と現在の作業範囲

Adobe Lightroom Classic専用の写真書き出しプラグインです。Lua / Lightroom Classic SDKを使い、Windows x64 / macOS Apple Siliconを対象とします。Intel Macはユーザー指示により対象外です。0.12.0で実行時処理をLightroom SDKとLua 5.1へ移行しました。WindowsのLightroom実機検証は保留です。指示なしにリリース公開や対応範囲の拡大を行わないでください。

追加指示により元名の除外文字列・標準透かし・書き出し後の表示/指定アプリ起動を実装しています。除外は元名のstemだけへ適用し、その後にテンプレート展開します。最終JPEGだけを後処理へ渡します。仕様・SDK出典は`docs/user-guide.md`と`docs/architecture.md`に従ってください。

追加指示によりGitHub Release下書きの作成を自動化します。`vMAJOR.MINOR.PATCH`タグのmain包含・Info.lua一致・CHANGELOGの版別説明を必須とし、macOSビルドとWindows x64での配布物テストの成功後だけ下書きを作ります。手順は`docs/releases.md`に従い、指示なしにタグpushやRelease公開を行わないでください。

## 構成と設計の基準

- `src/FujiPhotoRenamer.lrplugin/` はプラグイン本体です。登録入口から `lightroom/ExportServiceProvider.lua` へ委譲します。 `infrastructure/MetadataReader.lua` が取得元を選び、 `MetadataLoader.lua` がファイル取得を接続します。 `core/MetadataTags.lua` がタグを命名項目へ変換します。 `ExportArtifact.lua` が所有を確認して新規作業JPEGを作成し、 `core/JpegIntegrity.lua` が対象外バイト列を照合します。
- `docs/`: 利用ガイド、要件、現行の設計・メタデータ解決・トークン・C2PA・配布・テストの仕様。過去のPhase・移行の記録は`docs/archive/`。
- `tests/`: 単体・結合テスト。Phase 1 の SDK 境界テストと手動検証は `docs/archive/phase1-lightroom.md` を参照。`fixtures/metadata/`: 匿名化した入力と期待結果。
- `scripts/` は検証・配布用です。 `package.mjs` で許可されたLuaソース、ライセンス、インストール説明、マニフェストをZIPにします。Lua 5.1.5の取得とハッシュ検証はCIのテスト用です。バイナリをGitへ追加せず、生成物は `.cache/`、`build/`、`dist/` に置きます。

変更前に関連文書を読み、仕様変更時は文書も更新してください。KISS、YAGNI、DRY を優先します。汎用フレームワーク、DI コンテナ、将来用途だけの抽象化は追加しません。core は SDK、ファイル I/O に依存しない純粋な Lua 処理として設計します。

## 開発・検証

LuaテストはLua 5.1、実行補助・アーカイブ処理はPython 3標準ライブラリ、配布スクリプトはNode.js標準機能で実行します。追加のnpm / Pythonパッケージは使いません。`run-tests.py`はファイルごとに独立したプロセスを使い、core / sdk / nativeを分離します。nativeはmacOS上でファイルを読み書きするテストです。新規Luaテストはスイート一覧へ登録してください。コマンドは`docs/testing.md`、配布検証は`docs/packaging.md`を参照します。Lua 5.1互換を維持し、SDKダブルや配布CLIテストをLightroom実機の確認と呼ばないでください。第三者のライセンスと原版を保持し、取得・準備済みファイルのハッシュ不一致を無視して再取得・パッケージしません。生成物を暗黙に上書きせず、`git diff --check`等で差分を確認します。Lint・公開リリースの自動化は未導入です。

実装時のインデントはスペース 4 個、モジュール名は `TemplateParser.lua` のように PascalCase、関数・変数は camelCase を基本とします。コメントは設計理由を説明します。テストは `tests/core/*_test.lua` の命名を予定し、正常系、欠落、不正入力、衝突、外部処理失敗を独立して検証します。詳細は `docs/testing.md` に従ってください。

## 必須の安全ルール

元 RAW、元 JPG、XMP、カタログ内の元画像は読み取り専用です。既存ファイルを暗黙に上書きしません。C2PA/JUMBF 削除は、今回生成したことを追跡できる書き出しファイルだけに適用します。任意パスやフォルダ全体を削除対象に渡してはいけません。

SDK API を推測で使用しないでください。不明点は Adobe 公式 SDK リファレンスまたは SDK 同梱サンプルで確認し、バージョン、出典、実機結果を記録します。未確認事項は `docs/testing.md` の技術検証項目として残してください。エラーを握りつぶさず、タイムアウトやキャンセルを明示的に扱います。

## コミットと PR

`feat:`、`fix:`、`docs:`、`test:`、`chore:` と日本語の説明を使用します。例: `docs: 項目単位のメタデータ解決仕様を定義`。変更は単一目的にまとめ、main/master へ直接コミットしません。PR に目的、仕様への影響、検証結果、未検証事項を記載し、関連 Issue、UI 画像、命名の入出力例を必要に応じて添えます。

返答、質問、要約は日本語で行い、識別子、ログ、コマンド出力は原文を維持します。秘密情報や個人情報を含む写真・メタデータはコミットしません。
