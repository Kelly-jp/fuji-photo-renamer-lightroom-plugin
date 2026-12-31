# テスト

自動テストとLightroom Classic実機検証を区別して扱います。Luaのテストや配布ZIP検査が成功しても、Lightroom Classicの実機動作すべてを確認したことにはなりません。

## リリースの検証結果

v0.13.0の開発時（2026-12-31）の検証結果です。

| 環境・項目 | 結果 |
| --- | --- |
| macOS Apple Silicon / Lightroom Classic 16.1 | 合成JPEG・XMPでの比較と通常の書き出し画面による試験に合格 |
| macOS CI / Lua 5.1.5 | 756件、21テストファイル合格。共通ZIPの動作試験にも合格 |
| macOS CI / Node.js、Python | 配布・リリース補助24件、Pythonテスト43件合格 |
| Windows x64 CI / Lua 5.1.5 | core 342件、SDK境界325件、計667件合格。共通ZIPの動作試験にも合格 |
| Windows x64 / Lightroom Classic | 実機未検証 |

[PR #30の検証結果](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/pull/30/checks)、[実機比較の方法と未検証事項](performance.md)。新規出力の名前・内容と既存ファイルを比較し、入力1,210ファイルのSHA-256が不変であることを確認しました。今回の実機試験は合成JPEG・XMPを対象としており、RAWの現像や異なるプロファイルの仮想コピーなどは対象外です。

### v0.12.0

v0.12.0（2026-12-24、コミット `656545a`）の検証結果です。

| 環境・項目 | 結果 |
| --- | --- |
| macOS Apple Silicon / Lightroom Classic 16.1 | 実機確認済み（移行時の記録、v0.12.0の利用者動作確認） |
| macOS CI / Lua 5.1.5 | 734件、20テストファイル合格。共通ZIP展開後のネイティブパイプライン11件も再実行し合格 |
| macOS CI / Node.js、Python | 配布・リリース補助24件、Pythonテスト40件合格 |
| Windows x64 CI / Lua 5.1.5 | core 341件、SDK境界305件、計646件・15テストファイル合格 |
| 配布物 | macOSで生成した1つのZIPを検証。WindowsとRelease作成ジョブでも同じ成果物・SHA-256を照合 |
| Windows x64 / Lightroom Classic | 実機未検証 |

共通ZIPの動作試験では、JPEG・XMPの取得、命名、JUMBF除去、日本語や空白を含むパス、同名回避、入力不変を確認しました。Windowsではテスト用LuaのUTF-8コードページを明示しています。Lightroom Classic上のWindowsのファイルパス・書き出しUI・実SDKの動作とは異なります。

証拠：[PR #22の事前検証](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/actions/runs/51507482160/attempts/2)、[mainの事前検証](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/actions/runs/51510272611)、[v0.12.0のRelease検証](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/actions/runs/51510527919)、[公開リリース](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/releases/tag/v0.12.0)。

macOSの移行時実機では、X-T6の仮想コピーのFilmSim、前回設定での書き出し、別名化、カタログ取得、C2PAオプションONでの書き出し、キャンセルを確認しました。署名付きC2PA JPEGの除去と画素不変は別のファイル検証です。[実測の詳細](archive/sdk-lua-migration.md#lightroom-classic-実機)

## 自動テストの構成

| 種類 | 主な対象 | 場所 |
| --- | --- | --- |
| core | テンプレート、メタデータの変換・採用、メーカー比較、ファイル名整形、衝突候補、JPEG構造 | `tests/core/` |
| SDK境界 | SDKのテストダブルによるプレビュー、探索、設定、書き出しフロー、安全な呼び出し順、後処理 | `tests/integration/` |
| native（macOS） | 実ファイルを使った取得、JPEG/JUMBF、命名保存、入力不変。Lightroom SDKはテストダブル | `tests/integration/` |
| 配布・リリース | ZIP、ハッシュ、構成、追加ツールなしの動作、版別ノートと添付物の検査 | `tests/` と `scripts/` |
| 実機 | LightroomのUI、原本・既存出力の保護、書き出し、プリセット、キャンセル、OS依存動作 | 手動確認 |

## 実行方法

Lua / luac 5.1とPythonを用意してリポジトリのルートで実行します。スイート一覧は `scripts/run-tests.py` で管理しています。

```sh
python3 scripts/run-tests.py --suite core
python3 scripts/run-tests.py --suite sdk
```

macOSの場合は全Luaテストまたはnativeスイートも実行できます。

```sh
python3 scripts/run-tests.py --shuffle-seed 24
python3 scripts/run-tests.py --suite native
```

Luaの明示指定が必要な場合は `--lua /absolute/path/to/lua --luac /absolute/path/to/luac` を使用します。Luaファイルごとに別プロセスで実行し、既定180秒の上限、非ゼロ終了、成功要約欠落を検出します。

Node.jsとPythonの検証：

```sh
node --test tests/packaging_test.mjs tests/release_test.mjs
python3 tests/archive_test.py
python3 tests/run_tests_test.py
python3 tests/performance_fixtures_test.py
python3 tests/release_download_test.py
python3 tests/windows_release_test.py
```

配布ZIPの試験例（macOS、Lua 5.1を指定）：

```sh
node scripts/package.mjs --output dist/test
python3 tests/package_native_test.py --lua /absolute/path/to/lua \
    dist/test/fuji-photo-renamer-lightroom-plugin-0.13.0.zip
```

バージョンを変更した場合はZIP名を置き換えてください。出力先は空のフォルダーを使用します。

Windows x64のCI向けに、`scripts/test-windows-package.ps1` が固定SHA-256と照合済みのLuaをVisual C++でビルドし、core・SDK境界および展開済みZIPの試験を実施します。[CIとリリースの仕組み](releases.md)

性能調査は[計測方法](performance.md)を参照してください。

## 技術検証項目

| 項目 | 合格条件・確認すること |
| --- | --- |
| SDK保存先・レンダリング | スキップ、保存失敗、競合、キャンセルを区別し、SDK生成JPEG以外を移動・削除しない。 |
| 元写真の取得 | 元画像パスを推測せず、移動済み・オフライン・関連候補の曖昧性をエラーにする。 |
| RAW・XMP・JPEGの取得 | 対応タグ、メタデータの意味・欠落・破損、UTF-8/16、分割XMPを確認する。 |
| 項目の統合 | 項目別優先順位、カタログ対象項目の取得元固定、仮想コピーのFilmSimの最終名を確認する。 |
| C2PA / JUMBF | 対象外バイト列、原本、既存出力を保持する。破損、未対応構造、部分書き込み・差し替えでは失敗にする。 |
| macOS / Windowsの配布 | 共通ZIPの内容・ハッシュ・権限・不要な依存の不在と、展開後の動作を検証する。 |

## Lightroom Classicでの手動確認

自動試験が代替できない確認には、個人情報を含まない専用カタログと複製素材を用意してください。

1. 配布ZIPを新しいフォルダーへ展開、登録して版を確認する。
2. XMP / RAF / DNG / JPEGの組み合わせと、欠落・曖昧な候補でプレビュー・保存結果を確認する。
3. カタログ取得のON/OFF、仮想コピー、前回の設定での書き出しの結果を確認する。
4. 除外文字列、メーカー省略、プリセット保存・復元、標準透かし、後処理の動作を確認する。
5. 同名出力、キャンセル、読取・保存失敗、C2PAのON/OFFを確認し、元画像・XMP・既存出力の前後SHA-256を比較する。署名付きC2PA素材は許諾済みの複製を使用する。
6. 日本語、空白、ASCII以外のパスを含む配置、保存先の名前長・パス長、SDKの非上書き契約・リンク・競合の境界を確認する。

各結果にはOS、Lightroom Classicの版、プラグイン版、条件、成功・失敗・未確認を記録します。WindowsのLightroom Classic実機は未検証です。またSDKダブルの試験だけでOSのすべてのファイルシステム・権限条件を保証しません。

## テスト用素材

追跡する素材は[合成検証用フィクスチャ](../fixtures/metadata/README.md)など、出典と許諾が確認できるものに限ります。個人の写真・位置情報・シリアル番号・編集内容を含む素材をコミットしないでください。基本スイートは実写真を自動探索しません。

旧版でのケース別検証結果、ExifTool比較、Windowsの旧依存ランタイムなどの検証経緯は[履歴資料](archive/README.md)に保存しています。
