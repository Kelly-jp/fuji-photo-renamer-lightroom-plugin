# Fuji Photo Renamer

Adobe Lightroom Classicで写真を書き出すときに、撮影日時、カメラ、レンズ、富士フイルムのフィルムシミュレーションなどを組み合わせてJPEGのファイル名を付けるプラグインです。

`DSCF1234.RAF` を書き出すと、例えば次のように命名できます。

```text
20261008_123456_X-H2S_PROVIA_DSCF1234.jpg
```

## ダウンロード

[最新リリースをダウンロード](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/releases/latest)

macOS Apple Silicon・Windows x64共通の配布ZIP（`fuji-photo-renamer-lightroom-plugin-<version>.zip`）を利用できます。GitHubが自動生成する「Source code」のZIPとは異なります。

## 主な機能

- 9種類のトークンを組み合わせたファイル名の設定とサンプルプレビュー
- XMP、RAW、JPEGからのメタデータ取得と、Lightroomカタログを使った取得元の選択
- カメラとレンズのメーカー名の重複省略、元ファイル名から指定文字列の除外
- 同名ファイルがある場合の `_001`、`_002` による衝突回避
- Lightroom標準の保存先・透かし、保存先の表示、外部アプリ・macOSコマンドでの後処理
- 必要に応じたC2PA / Content Credentialsの除去（既定OFF）

元のRAW、JPEG、XMPは変更せず、既存の出力ファイルも上書きしません。C2PA除去を有効にすると、新しく書き出すJPEGの来歴情報とその他のJUMBF情報が失われます。[詳細と制限](docs/c2pa.md)

## 対応環境

Lightroom Classic専用です。最低対応バージョンの宣言は11.0です。実機で確認したバージョンは下表のとおりです。クラウド版Lightroom、Intel Mac、動画、JPEG以外の書き出しは対象外です。

| 環境 | v0.14.0の検証状況 |
| --- | --- |
| macOS Apple Silicon | Lightroom Classic 16.1で合成JPEGの書き出し、コマンドによる後処理、取消し、設定画面を確認。自動テスト合格 |
| Windows x64 | 共通ZIPの展開・命名などをCIで検証する構成。Lightroom Classic実機は未検証 |

[検証結果](docs/testing.md)・[性能計測](docs/performance.md)

入力元のJPEG / RAF / DNGと関連XMPを読み取ります。形式ごとの対応範囲は[メタデータ取得仕様](docs/metadata-resolution.md)を参照してください。

## インストールと書き出し

1. 配布ZIPを新しいフォルダーに展開します。
2. Lightroom Classicの「ファイル → プラグインマネージャー → 追加」で、展開した `FujiPhotoRenamer.lrplugin` フォルダーを登録します。
3. 写真の書き出し画面で「Fuji Photo Renamer」を選び、ファイル名テンプレートと保存先を設定します。
4. 「プレビュー（サンプル）」で命名形式を確認してJPEGを書き出します。

旧版から更新する場合は、旧フォルダーに上書きせず、新しいフォルダーへ展開して登録してください。

## テンプレートの例

| 用途 | テンプレート |
| --- | --- |
| 撮影日時と元名 | `{DateTime}_{Original}`（既定） |
| 撮影日時、機種、FilmSim、元名 | `{DateTime}_{Camera}_{FilmSim}_{Original}` |

拡張子は自動で付きます。

詳しい操作は[利用ガイド](docs/user-guide.md)、書式や対応トークンは[ファイル名トークン](docs/tokens.md)を参照してください。

## 対応フィルムシミュレーション

`{FilmSim}` には、富士フイルムのフィルムシミュレーション情報や、対応する既知の現像プロファイルから取得した名前を使用します。以下の21種類（フィルター違いを含む）に対応しています。

| フィルムシミュレーション | ファイル名での表記 |
| --- | --- |
| PROVIA / スタンダード | `PROVIA` |
| Velvia / ビビッド | `Velvia` |
| ASTIA / ソフト | `ASTIA` |
| PRO Neg. Hi | `PRO-Neg-Hi` |
| PRO Neg. Std | `PRO-Neg-Std` |
| CLASSIC CHROME | `CLASSIC-CHROME` |
| CLASSIC Neg. | `CLASSIC-Neg` |
| ETERNA / シネマ | `ETERNA` |
| ETERNA ブリーチバイパス | `ETERNA-BLEACH-BYPASS` |
| NOSTALGIC Neg. | `NOSTALGIC-Neg` |
| REALA ACE | `REALA-ACE` |
| FORTE CHROME | `FORTE-CHROME` |
| ACROS | `ACROS` |
| ACROS + Rフィルター | `ACROS+-R-FILTER` |
| ACROS + Yeフィルター | `ACROS+-Ye-FILTER` |
| ACROS + Gフィルター | `ACROS+-G-FILTER` |
| モノクロ | `MONOCHROME` |
| モノクロ + Rフィルター | `MONOCHROME+-R-FILTER` |
| モノクロ + Yeフィルター | `MONOCHROME+-Ye-FILTER` |
| モノクロ + Gフィルター | `MONOCHROME+-G-FILTER` |
| セピア | `SEPIA` |

フィルムシミュレーションを写真に適用する機能ではありません。書き出しJPEGに記録された既知の現像プロファイルを優先するため、プレビューは固定のサンプルなので、実際の撮影情報や最終名とは異なります。関連ファイルを正常に読み取っても対応する値が得られない場合は、推測せず `{FilmSim}` を空欄にします。[取得元と対応範囲](docs/metadata-resolution.md#フィルムシミュレーションfilmsim)

## ドキュメント・開発

- [利用ガイド](docs/user-guide.md)：インストール、設定、トラブル対処
- [ドキュメント一覧](docs/README.md)：仕様、設計、開発・検証手順
- [変更履歴](CHANGELOG.md)
- [Issues](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/issues)：不具合、機能提案

不具合の報告には使用OS、Lightroom Classic・プラグインのバージョン、設定、再現手順を添えてください。写真やログに個人情報が含まれる場合は公開前に取り除いてください。

## ライセンス

[MIT License](LICENSE)で配布します。本プロジェクトはAdobeおよび富士フイルムの公式製品ではありません。
