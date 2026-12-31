# 確認方法と性能計測

同じ条件で標準書き出しとプラグインを比較するため、書き出し画面の「性能計測ログを記録する（診断用）」を使います。既定はOFFです。ONにすると、1回の書き出しについて工程別の計測回数と経過秒数、選択・成功・失敗・スキップ枚数、キャンセル、C2PA削除の有無を1行に記録します。写真名、パス、メタデータの値は性能計測行に含めません。従来の警告・エラーのログは別です。

ログは `FPR performance:` から始まり、SDKのログファイルに記録されます。macOSは `~/Library/Logs/Adobe/Lightroom/LrClassicLogs`、Windowsは `%LOCALAPPDATA%\Adobe\Lightroom\Logs\LrClassicLogs`。ログ名は `FujiPhotoRenamer` です。

| 項目 | 測る範囲 |
| --- | --- |
| `render_wait` | 各renditionの `waitForRender` 呼び出しから復帰まで |
| `source_search` | 関連ファイル候補の探索 |
| `source_xmp` / `source_raw` / `source_jpeg` | 取得元別の読み取り・解析 |
| `catalog` | カタログからの情報取得 |
| `render_metadata` | 今回生成したJPEGのメタデータ取得 |
| `name_prepare` / `naming` | 除外処理、テンプレート展開、ファイル名の整形 |
| `c2pa` | 生成物の確認、JUMBF除去、検証と転送準備 |
| `save` | 保存先検査、衝突回避、最終名への移動 |
| `name_search` / `move` | 保存の内訳。候補探索、SDK移動 |
| `post_processing` | 任意の後処理 |
| `total` | 設定確定後の書き出しループから後処理完了まで |

`name_search` と `move` は `save` の内数です。各項目の合計は全体の時間と一致するとは限りません。早期失敗や取消を含め、途中で処理を終了した未完了の工程や、例外が発生して復帰しなかった呼び出し、時計が異常な区間は工程別の計測回数が0になる場合があります。レンダリング待ちには、既にLightroomが処理した時間は含まれません。時計は `LrDate.currentTime()`（壁時計）を使用し、時計の差分が負の区間を除外します。計測結果は実際に書き出しが始まったセッションから取得します。

## Lightroom Classic実機の測定手順

1. 実運用のカタログや写真とは別のテストカタログ、複製または公開可能な画像、新規の空の保存先を用意します。
2. 100枚と500枚を基本に、標準JPEG書き出しとプラグインを書き出し設定（解像度、品質、透かし、メタデータなど）を同一にして各3回ずつ実行します。開始から終了までを別の時計でも計測し、中央値を比較します。
3. プラグインで `{Original}`、`{DateTime}_{Original}`、`{FilmSim}_{Original}`、同名が多い固定テンプレート、C2PA ON/OFFを比較します。候補探索に影響するRAW・JPG・XMPの配置、既存出力の連番数も記録します。
4. 内蔵SSDと外部保存先を分け、実機のレンダリング・I/Oも含む経過時間と工程別ログを比較します。仮想コピーのプロファイルが異なる場合や既存ファイルのあるケースは、速度だけでなく出力名と入力不変も確認します。
5. 測定後はチェックをOFFにします。

本調査では合成ファイルやSDKダブルによる自動テストを実施します。Lightroom Classic本体を使う測定は未実施です。実機検証には利用中のカタログを変更しない独立した環境が必要です。

SDK APIの参照元は [SDK 14.3の固定参照スナップショット](https://github.com/mingchuno/lightroom-classic-sdk/tree/b3cbd46b716523eb2eb9cf230d440fbecc52e0e5/API%20Reference/modules) の `LrDate.currentTime`（SDK 1.3以降）と `LrLogger.info`（同1.3以降）。Adobe公式配布ZIPとの同一性は未確認です。
