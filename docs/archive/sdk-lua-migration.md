# Lightroom SDKとLua 5.1への移行

> **履歴資料**：当時の実装・検証記録です。旧版の設定やコマンドは現行手順ではありません。[現在の利用・開発手順](../README.md)・[整理前の文書原本](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/sdk-lua-migration.md)。

0.12.0では、ファイルのメタデータ取得、命名、プレビュー、診断、書き出しJPEGのJUMBF除去をLightroom SDKと自作Luaで実行します。ExifTool 13.70は移行検証の比較に使用しました。現在の配布物はmacOS Apple Silicon・Windows x64共通のZIPで、追加のランタイムは不要です。

## 取得元と処理

| 項目 | 既定 | カタログ設定ON |
| --- | --- | --- |
| 固定文字・`{Original}` | テンプレートとカタログ元パス | 同左 |
| `{Date}`、`{Time}`、`{DateTime}` | ファイル | `getRawMetadata('dateTimeOriginalISO8601')` |
| `{CameraMaker}`、`{Camera}`、`{Lens}` | ファイル | `getFormattedMetadata` の `cameraMake`、`cameraModel`、`lens` |
| `{LensMaker}`、`{FilmSim}` | ファイル | 同左 |

- ファイル取得は項目ごとに XMP → RAW → JPG の順。今回のJPEGに既知の現像プロファイルがあれば、書き出し名のFilmSimへ優先する。同一XMP内では認識済みのLookName、CameraProfile、単独のCameraProfilesProfileNameの順。
- カタログ設定は旧プリセットでOFF。ONでは対象項目の取得元を固定する。撮影日時の欠落はその写真の書き出しエラー、任意の文字列項目の欠落は空欄になる。タイムゾーンが記録されていても命名時に壁時計時刻を変換しない。
- ファイル由来の項目が不要な場合もファイル候補の探索、曖昧候補の検査、入力パスの保護は行う。候補の内容は読み取らない。プレビューは選択写真の値を表示し、最終名は各renditionの完了後に決める。
- 旧プリセットの `fprExifToolPath` は使用しない。書き出しの進捗には予定件数を表示する。

## 対応形式と制限

| 入力 | 対象 |
| --- | --- |
| XMP | SDKのXML DOMによる名前空間付き属性・要素・RDF構造。UTF-8とUTF-16系のパケット、16 MiB以下。DTD・実体宣言・曖昧な対象値は拒否。 |
| JPEG | SOS前のEXIF・標準XMP・分割拡張XMP。分割XMPはAdobeの識別子と全範囲を照合。画像のデコードやトレーラーのメタデータ探索は対象外。 |
| DNG | TIFFのIFD0、ExifIFD、XMP、FujiFilm MakerNotes、Adobe形式のMakN。BigTIFFやメーカー独自のDNGPrivateData全般は対象外。 |
| RAF | RAFヘッダーで指定されたプレビューJPEGからEXIFとFujiFilm MakerNotesを取得。RAW画素は読まない。 |
| C2PA | 今回のSDK生成JPEGの分割APP11 JUMBFを新規作業出力で除去。上限64 MiB。破損・未対応の箱は失敗。検証済みのファイルだけを保存する。 |

対象タグは撮影日時・カメラメーカー・機種・レンズメーカー・レンズ名・FilmSim・ISO・焦点距離。後者2つは診断に表示します。対象外のメタデータに対する汎用検査は行いません。参照したSDKはAdobe作成の14.3で、LrPhoto、LrXml、LrMD5、LrExportContext、LrExportSession、LrFileUtilsの仕様を使用しています。[SDK出典](phase1-lightroom.md#参照資料の出典)・[Adobe XMP仕様](https://developer.adobe.com/xmp/docs/xmp-specifications/)・[RAFの構造](https://wiki.freedesktop.org/libopenraw/Fuji_RAF/)

## 段階ごとの結果

| 段階 | 変更と検証 |
| --- | --- |
| 1 | カタログ取得元を追加。実機で日時・機種・レンズの命名を確認。 |
| 2・3 | XMP・JPEG・RAF・DNGをLua経由で取得。名前空間・分割・UTF-16・破損・範囲外参照・循環を自動検証。ExifTool 13.70と104件を比較し、8項目・採用タグ・2種類の命名結果は全件一致。警告だけ5件異なり、うち2件はIPTCダイジェスト、残りは対象外のMakerNotesとGainMapの診断。 |
| 4 | SDK生成物の所有を照合し、JUMBFをLuaで除去。公開C2PA JPEGの2断片を削除し、ExifTool版と全バイト一致、ImageIOで1024×683の復号画素一致、入力ハッシュ不変を確認。作業コピーを差し替えた場合、途中失敗、キャンセルも自動検証。 |
| 5 | 提供済みX-T6の複製12件と20機種のRAFを比較に含めた。macOS実機で同じ3ファイルを交互に読み、各7回のうち初回を除いた中央値は、ExifTool 13.70が247.2 ms、Luaが9.4 ms。現像・保存を含む通しの速度差は測っていない。 |
| 6 | 実行依存を廃止。OS別ZIPとマニフェスト、リリース前の自動テストを更新。ZIPを展開してSHA-256・ソース一致・追加ツールなしの動作を確認。容量はmacOSが53,809バイト、Windowsが53,806バイト。再ビルドで一致。 |

## 移行時の自動検証（ZIP共通化前）

Lua 5.1.5で20ファイル733件、Node.jsで23件、Pythonで41件（配布ZIPの4件を含む）が成功。公開C2PA JPEGを加えた任意テスト、Actions定義の静的検査、リリース資産5ファイルの整合性とSHA-256の照合も成功した。WindowsのZIPはファイル構造と解凍後のLua動作をmacOS上で検証した。

## Lightroom Classic 実機

macOS 27.3.1 Apple Silicon、Lightroom Classic 16.1。専用カタログにX-T6の複製RAWを読み込み、仮想コピーだけをETERNAへ変更しました。フィルムシミュレーション名・JPEGのタグを照合し、初回の書き出しと「前回の設定で書き出し」で次を確認しました。

- 元写真は `X-T6_FORTE-CHROME_CameraForte.jpg`。JPEGのLookNameは `Camera FORTE CHROME` で、基底は `Camera PROVIA/Standard`。
- 仮想コピーは `X-T6_ETERNA_CameraForte.jpg`。JPEGのCameraProfileは `Camera ETERNA/Cinema`。
- 再書き出しは両ファイル名に `_001` が付き、初回出力のSHA-256は一致。余分な元名のJPEGも出力されなかった。
- カタログ取得、C2PA削除ONでの書き出し、レンダリング完了直後の取消しで最終出力0件を確認。署名付きJPEGのJUMBF除去そのものは、上記の独立したファイル検証で確認した。
- 複製11ファイルと提供済み入力12ファイルはSHA-256不変。試験用プラグインの登録を解除して元の現像画面へ復帰し、既存カタログの写真、現像設定、履歴、スナップショットと既存プラグインの登録状態を照合した。Lightroomが試験版の無効化と画面設定の履歴を保持した。

同じ仮想コピーに古いLookが残っていると、CameraProfile欄だけを変更してもLightroomがFORTE CHROMEのLookNameを埋め込むことを実機で確認しました。上記の試行では、試験用コピーで古いLookを解除して出力タグを確認しています。

Windows x64のLightroom Classicでの書き出し・C2PA・日本語パス・速度は未検証です。ZIPの内容と解凍済みLuaの動作を確認したmacOS上の検証に加え、Windows x64のCI用にテストを用意しました。[テスト手順](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/development.md)・[配布検査](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/656545a864af5ec0c31ef66d7e6cbcf846ad1d48/docs/packaging.md)

公開のC2PA検証素材はローカルの検証にのみ使用しました。[CA.jpg](https://github.com/contentauth/c2pa-rs/blob/main/sdk/tests/fixtures/CA.jpg)
