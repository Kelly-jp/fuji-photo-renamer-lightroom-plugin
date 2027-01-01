# 開発ガイド

プラグイン本体はLightroom Classic SDKとLua 5.1で実行します。ソースの変更前に[要件](requirements.md)、[アーキテクチャ](architecture.md)、[リポジトリの開発ルール](../AGENTS.md)を確認してください。

## 開発環境

| 用途 | 準備するもの |
| --- | --- |
| Lightroom上での動作確認 | Lightroom Classic / 公式SDK 16.1の参照資料 |
| Luaテスト | Lua / luac 5.1（CIは5.1.5） |
| ビルド・補助テスト | Node.js 20以上、Python 3.9以上（CIは26.15.1、3.15.3） |

SDK資料は開発者向けです。Luaとビルド用ランタイムも開発者・CIでのみ使用します。配布ZIPを使う利用者はインストールする必要がありません。追加のnpm / Pythonパッケージは不要です。

## 開発用プラグインの読み込み

Lightroom Classicのプラグインマネージャーで、リポジトリ内の `src/FujiPhotoRenamer.lrplugin/` を登録します。既存の配布版と同時に検証する場合は開発用フォルダーと試験用IDを分けてください。製品用IDの切り替えでは既存版が無効になるため注意してください。

コードを変更した場合はプラグインマネージャーで再読み込みし、書き出し画面を開き直します。テスト用カタログや複製素材で確認し、元画像・既存出力を変更しないでください。専用IDと別カタログだけではLightroom全体の前回書き出し設定の隔離を保証しません。

診断機能は「ファイル」または「ライブラリ → プラグインエクストラ → メタデータ取得 / 入力ファイル探索を検証…」から利用できます。

## 書き出しログ

写真単位の書き出し失敗は `rendition:uploadFailed()` でLightroomへ通知します。保存成功時のメタデータ警告や後処理失敗を `FujiPhotoRenamer` ログに記録します。開始時に続行できない重大エラーはダイアログで通知し、終了時の集計ダイアログは表示しません。旧版の性能計測ログは製品から削除し、開発テスト専用にしています。

参照したSDKのLrLogger仕様によるログフォルダーは以下です。

- macOS：`~/Library/Logs/Adobe/Lightroom/LrClassicLogs/`
- Windows：`%LOCALAPPDATA%\Adobe\Lightroom\Logs\LrClassicLogs\`

実際のLogger呼び出しはSDK境界テストで確認しています。このテストで両OSの実際のログファイル生成やLightroomでの表示を確認したわけではありません。

## テストと配布ZIP

Lua 5.1とluac 5.1が利用できる状態で、リポジトリルートから以下を実行します。

```sh
python3 scripts/run-tests.py --suite core
python3 scripts/run-tests.py --suite sdk
```

macOSで実ファイルの読み書きを含む全Luaスイートを実行する場合は次を使用します。

```sh
python3 scripts/run-tests.py
```

LuaがPATHにない場合は `--lua /absolute/path/to/lua --luac /absolute/path/to/luac` で指定できます。WindowsでPythonを起動するコマンドが `python` の場合は適宜読み替えてください。

配布ZIPは次のコマンドから生成します。

```sh
node scripts/package.mjs
```

詳しいコマンド・検証範囲は[テスト](testing.md)、[パッケージング](packaging.md)を参照してください。

## リポジトリの構成

```text
src/FujiPhotoRenamer.lrplugin/
  Info.lua                     SDK入口と版の宣言
  ExportServiceProvider.lua     登録入口と依存接続
  MetadataLoader.lua            メタデータ解析の接続
  Phase*Diagnostic.lua          診断
  core/                         純Luaの処理
  infrastructure/               SDK・ファイルI/O
  lightroom/                    書き出しフロー
  ui/                           設定・プレビュー
tests/                          自動テスト
fixtures/metadata/              合成検証用素材
scripts/                        ビルド・配布検査・テスト補助
docs/                           現行文書、ADR、履歴
.github/workflows/              PR・リリースのCI
```

個人写真は追跡対象にせず、開発用生成物は `.cache/` 、 `build/` 、 `dist/` に置きます。個人の画像やメタデータを含むファイル、秘密情報はコミットしないでください。

ドキュメントを更新するときは現行仕様と歴史的な検証記録を別にします。新しい仕様に合わせて[関連文書](README.md)も更新し、PRには検証結果・未確認事項を記録してください。
