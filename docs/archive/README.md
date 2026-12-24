# 開発・検証の履歴

このディレクトリは過去の実装、設計判断、検証を記録する場所です。現在はLightroom SDKとLuaだけで動作し、macOS Apple Silicon・Windows x64共通のZIPを配布します。旧版のコマンド、依存ツール、設定、当時の未検証項目を現在の利用手順として使用しないでください。

利用・開発の現行手順は[ドキュメント一覧](../README.md)を参照してください。

## 段階別の記録

| 文書 | 当時の検証対象 |
| --- | --- |
| [Phase 1](phase1-lightroom.md) | SDKの最小実装と基本書き出し |
| [Phase 2](phase2-exiftool.md) | 旧ExifToolを使ったメタデータ取得 |
| [Phase 3](phase3-metadata-sources.md) | 関連ファイル探索・曖昧性検査 |
| [Phase 4](phase4-metadata-merge.md) | メタデータ項目の統合 |
| [Phase 5](phase5-manufacturers.md) | メーカー比較と正規化 |
| [Phase 6](phase6-templates.md) | テンプレートエンジン |
| [Phase 7](phase7-filename-safety.md) | ファイル名の安全性・衝突回避 |
| [Phase 8](phase8-export-dialog.md) | 書き出し設定UI |
| [Phase 9](phase9-export-integration.md) | 実写真のプレビュー・書き出し統合 |
| [Phase 10](phase10-c2pa.md) | JUMBF除去・作業出力の所有確認 |
| [Phase 11](phase11-testing.md) | テスト整備と手動検証 |
| [Phase 12](phase12-packaging.md) | 旧ExifTool/Perl同梱・OS別ZIPの配布 |

## その他の記録

- [段階別の開発・検証経緯](development-history.md)
- [Lightroom SDKとLuaへの移行](sdk-lua-migration.md)：ExifToolとの比較、移行時の性能・安全性、macOSの実機確認
- [元名の除外文字列・透かし・後処理](filename-cleanup-export-options.md)：旧版UIの仕様変更・SDK根拠・検証履歴
- [ADR 0001](../adr/0001-c2pa-private-output.md) と [ADR 0002](../adr/0002-bundled-exiftool.md)：当時の技術判断

## 整理前の文書原本

公開されたv0.12.0（コミット `656545a864af5ec0c31ef66d7e6cbcf846ad1d48`）に、移動・編集前の全ドキュメントを保存しています。当時の設計や詳細な履歴を参照するには[固定版のdocs一式](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/tree/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs)を開いてください。

現行文書へ移した仕様と、過去の検証記録を混同しないよう、整理前の主要文書へのリンクを以下に残します。

- [README](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/README.md)・[旧文書一覧](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/README.md)
- [旧要件と段階別要件](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/requirements.md)・[旧アーキテクチャ](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/architecture.md)
- [旧トークン仕様](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/tokens.md)・[旧メタデータ解決仕様](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/metadata-resolution.md)・[旧C2PA仕様](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/c2pa.md)
- [旧開発ガイド](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/development.md)・[テスト・技術検証の全履歴](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/testing.md)・[旧パッケージング](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/packaging.md)・[Release・CIの旧検証記録](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/releases.md)

SDK資料の参照元・SHA-256や旧版のテスト結果は、これらの固定された記録から確認できます。
