# ファイル名トークン

テンプレートは固定文字と `{Name}` 形式のトークンを組み合わせて指定します。拡張子は、プラグインが実際の出力形式から付けます。

## 対応トークン

v0.12.0では以下の9種類に対応しています。大文字・小文字は区別します。

| トークン | 内容 | 出力例 | 値がない場合 |
| --- | --- | --- | --- |
| `{Date}` | 撮影日 | `20261008` | エラー |
| `{Time}` | 撮影時刻 | `123456` | エラー |
| `{DateTime}` | 撮影日時 | `20261008_123456` | エラー |
| `{Original}` | 元名（拡張子なし、除外設定適用後） | `DSCF1234` | エラー |
| `{CameraMaker}` | カメラメーカー | `FUJIFILM` | 空欄 |
| `{Camera}` | カメラ機種 | `X-H2S` | 空欄 |
| `{LensMaker}` | レンズメーカー | `FUJIFILM` | 空欄 |
| `{Lens}` | レンズ名 | `XF100-400mm` | 空欄 |
| `{FilmSim}` | フィルムシミュレーション名 | `PROVIA` | 空欄 |

日時は記録された撮影時刻を使用し、タイムゾーン変換やファイル更新時刻への置換は行いません。Date / Time / DateTimeを使う場合は、有効な撮影日時が必要です。[取得元の選択](metadata-resolution.md)

## テンプレートの書き方

```text
{DateTime}_{CameraMaker}_{Camera}_{LensMaker}_{Lens}_{FilmSim}_{Original}
```

カメラ・レンズが同じメーカーの場合にレンズメーカーを省略する設定をONにすると、例えば次の名前になります。

```text
20261008_123456_FUJIFILM_X-H2S_XF100-400mm_PROVIA_DSCF1234.jpg
```

- `{{` と `}}` は文字の波括弧を出力するエスケープです。
- 未知トークン、閉じない括弧、入れ子、パス区切り、制御文字はエラーです。
- 条件式、任意書式指定、スクリプト評価、フォルダーの指定には対応しません。
- `{Original}` は[元名の除外文字列](user-guide.md#元名から不要な文字列を除外する)を適用した後の値です。

## メーカーの省略と表示

メーカー名は既知の別名とASCIIの大小文字・空白を使って比較します。例えば `FUJI FILM` と `FUJIFILM CORPORATION` は `FUJIFILM` として扱います。

カメラ・レンズ両方のメーカーが存在し、比較キーが一致し、テンプレートに両方のトークンがあるときだけ、重複省略ONでレンズメーカーを空欄にします。カメラメーカーを残します。`{LensMaker}` だけを使う場合は省略しません。未知メーカーは非空の比較キーが一致するときに限り同一とみなし、欠落同士は同一とはみなしません。

トークン値の前後空白を除き、連続するASCII空白類を1個のハイフンに変換します。英字の大文字・小文字は保持し、テンプレートに直接書いた区切りや値に元から含まれる記号は一括変換しません。

空欄トークンに隣接する `_`、`-`、空白の区切りだけを整理します。その区切りが名前の端に来る場合は取り除きます。空欄トークンと無関係な区切りは残します。

## フィルムシミュレーションの表記

| 内部ID | ファイル名での表記 |
| --- | --- |
| PROVIA / VELVIA / ASTIA | PROVIA / Velvia / ASTIA |
| PRO_NEG_STD / PRO_NEG_HI | PRO-Neg-Std / PRO-Neg-Hi |
| CLASSIC_CHROME / CLASSIC_NEGATIVE | CLASSIC-CHROME / CLASSIC-Neg |
| ETERNA / ETERNA_BLEACH_BYPASS | ETERNA / ETERNA-BLEACH-BYPASS |
| FORTE_CHROME | FORTE-CHROME |
| NOSTALGIC_NEG / REALA_ACE | NOSTALGIC-Neg / REALA-ACE |
| MONOCHROME / ACROS / SEPIA | MONOCHROME / ACROS / SEPIA |
| MONOCHROME_R / MONOCHROME_Y / MONOCHROME_G | MONOCHROME+-R-FILTER / MONOCHROME+-Ye-FILTER / MONOCHROME+-G-FILTER |
| ACROS_R / ACROS_Y / ACROS_G | ACROS+-R-FILTER / ACROS+-Ye-FILTER / ACROS+-G-FILTER |

未知のコードや任意の現像プロファイル名を既知FilmSimへ推測変換しません。最終ファイル名には今回のJPEGに記録された既知の現像プロファイルを優先します。

## ファイル名の整形と衝突

- 無効なUTF-8、空名、先頭ドット名、Windowsの予約名（CON、PRN、AUX、NUL、COM1〜9、LPT1〜9、COM¹〜³、LPT¹〜³）は拒否します。
- 展開後の最終候補に含まれる禁止文字 `< > : " / \\ | ? *` はアンダースコアに置き換え、制御文字や末尾の空白・ドットを除去します。ただし、テンプレート自体に含まれるパス区切り・制御文字は展開前にエラーとなります。
- 同名の既存ファイルに対しては `name.jpg` → `name_001.jpg` → `name_002.jpg` と別の名前で保存します。候補を実際の保存先で確認し、保存に失敗した場合は写真単位のエラーにします。

保存先のファイルシステム上の制約も適用されます。OSごとの名前・パス長の限界は実機検証項目です。名前を強制的に短縮しません。

## 旧版のプリセット

`{Extension}` と `{Sequence}` は現在のトークンではありません。旧プリセットでは末尾の `.{Extension}` と末尾の `{Sequence}`（直前の区切り1文字を含む）を移行時に取り除きます。他の位置で使う場合はエラーです。`{ISO}` と `{FocalLength}` も命名トークンとしては使えません。拡張子は自動で付き、番号はファイル名の衝突時にだけ付加されます。

詳細な旧版の変遷は[履歴資料](archive/README.md)を参照してください。
