# パッケージング

macOS Apple SiliconとWindows x64で同じLuaソースが動作するため、両OS共通のZIPを配布します。ZIP生成はNode.jsとPython標準ライブラリで行います。収録するのはプラグインのLuaソース、MITライセンス、インストール説明、マニフェストです。Adobe SDK、テスト用Lua、ExifTool、Perl、dkjsonは収録対象外です。

```sh
node scripts/package.mjs
```

任意の空きディレクトリは `--output <directory>` で指定します。既定の出力先は `dist/` です。旧OS別ZIPは自動削除せず、同名のファイルは上書きしません。旧ZIPを残したまま新しい配布物だけを取り出すには、`node scripts/package.mjs --output dist/shared` のように空の出力先を指定してください。検査は両OSの対応アーキテクチャ、ファイル一覧、SHA-256、実行権限、ソースとの一致、想定外の実行コード・依存の有無を確認します。マニフェストはスキーマ3を使い、`targets` に `macos: arm64` と `windows: x64` を記録します。

配布試験では日本語と空白のある場所へZIPを展開し、テスト用Lua 5.1でJPEGとXMPの読取、命名・同名回避、分割JUMBF除去、入力の不変を確認します。Windows x64のCIでは固定LuaソースのSHA-256を検証してテスト用インタープリターをコンパイルします。このテスト用インタープリターにはUTF-8コードページを指定します。Lightroom ClassicのWindowsホストでの日本語パス対応は実機検証項目です。

旧版から更新する場合はZIPを新規フォルダーに展開します。旧版のパッケージ構成はPhase 12に記録しています。[開発・検証履歴](phase12-packaging.md)

リリース前検証とRelease下書きのどちらでも、macOSで生成したZIPとSHA-256をWindowsへ渡し、同じZIPを検証します。[リリース手順](releases.md)
