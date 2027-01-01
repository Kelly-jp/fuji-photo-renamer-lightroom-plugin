# ドキュメント

## 利用する

- [リポジトリのREADME](../README.md)：概要、ダウンロード、対応環境
- [利用ガイド](user-guide.md)：導入、設定、操作、不具合の対処
- [ファイル名トークン](tokens.md)：対応トークン、表示規則、命名例
- [メタデータ取得仕様](metadata-resolution.md)：取得元、関連ファイル、対応形式
- [C2PA / Content Credentials](c2pa.md)：除去対象、安全境界、制限

## 開発・検証する

- [開発ガイド](development.md)：開発環境、ソースの読み込み、ログ
- [アーキテクチャ](architecture.md)：モジュールの責務、処理フロー、SDK出典
- [要件](requirements.md)：対象範囲、機能、安全性
- [テスト](testing.md)：実行手順と各OSでの検証結果
- [性能計測](performance.md)：v0.13.0の計測記録、合成データ、開発用ベンチマーク
- [パッケージング](packaging.md)：共通配布ZIP・チェックサム生成
- [GitHub Release](releases.md)：リリース準備、自動検証と公開

## 設計判断と履歴

- [ADR 0003：SDK・Luaへの移行と共通配布ZIP](adr/0003-sdk-lua-runtime.md)（現行）
- [ADR 0001：新規作業出力だけにC2PA除去を適用](adr/0001-c2pa-private-output.md)（安全原則を現行方式でも継承）
- [ADR 0002：旧ExifTool・Perlの同梱方式](adr/0002-bundled-exiftool.md)（廃止済み）
- [開発・検証の履歴](archive/README.md)：旧版のPhase別記録と移行時の検証
- [変更履歴](../CHANGELOG.md)：各リリースの変更点

過去の実装・検証記録には廃止済みの設定、コマンド、対応範囲が含まれます。最新の利用・開発手順には上記の現行文書を使用してください。
