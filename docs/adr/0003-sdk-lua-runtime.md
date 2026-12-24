# ADR 0003：Lightroom SDK・Luaで処理し、配布ZIPを一本化する

- 対象版：0.12.0
- 状態：採用
- 関連：[ADR 0001](0001-c2pa-private-output.md) の安全原則を継承し、[ADR 0002](0002-bundled-exiftool.md) を廃止する。

## 背景

旧版ではExifTool、macOS用Perl、JSONライブラリを同梱し、OS別ZIPを配布していました。プラグインの実行にネイティブバイナリとその保守・起動が必要でした。

本プラグインが必要とするメタデータは限定されます。カタログ情報とSDKが生成したJPEGを適切に使用すれば、追加ツールを実行せずに命名・限定的なメタデータ処理を行えるか検証しました。

## 決定

- 実行時はLightroom SDKとLua 5.1を使用します。ExifTool、Perl、dkjsonの同梱、外部コマンドによるメタデータ取得・除去を廃止します。
- 対応形式ごとの対象タグはLuaで解析し、XMPのXML DOMとMD5はSDKを使用します。カタログ取得の選択と書き出しJPEGの既知のFilmSimを区別します。
- C2PA除去では今回生成したJPEGを照合し、JUMBFを除いた新規作業コピーを作成して検証します。[ADR 0001](0001-c2pa-private-output.md) の原本・既存出力の保護は維持します。
- macOS Apple Silicon・Windows x64で同じLuaソースを使用するため、1つの配布ZIPに統合します。CIでは同じ成果物・SHA-256を両OSで検証し、Releaseへ渡します。

## 制約と検証

汎用EXIF編集ツールを再実装するものではありません。対応タグ、入力形式、構造・読取量の上限を限定し、曖昧な値と破損を保守的に扱います。

移行検証では旧ExifTool 13.70との比較で104件の入力の8項目、採用タグ、2種類の命名結果が一致しました。比較時の限定されたファイル読取処理は短縮しましたが、書き出し全体の速度差を測定したものではありません。公開C2PA JPEGのJUMBF除去では対象外の全バイト・復号画素の一致を確認しました。

詳細は[移行記録](../archive/sdk-lua-migration.md)。現行の[メタデータ取得仕様](../metadata-resolution.md)、[C2PA除去](../c2pa.md)、[テスト](../testing.md)を参照してください。WindowsのLightroom Classic実機は未検証です。
