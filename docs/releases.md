# GitHub Release

タグから配布ZIPを生成して検証し、Releaseを下書きとして作成します。公開は下書きの内容・検証結果を確認した後に手動で行います。

## 仕組み

`.github/workflows/release.yml` は `vMAJOR.MINOR.PATCH` 形式のタグpushで起動します。タグのコミットがmainに含まれ、Info.luaの版とタグ名が一致し、CHANGELOG.mdに該当版の説明があることを確認します。

1. macOS Apple Silicon（`macos-15`）で公式ソースのSHA-256を検証し、テスト用Lua 5.1.5をビルドする。
2. Lua・Node.js・Pythonのテスト後、共通ZIPを1つ生成し、展開後の動作と内容・ハッシュを確認する。
3. Windows x64（`windows-2022`）へ同じ成果物を渡して、内容・SHA-256、固定ソースからビルドしたLuaでの動作を確認する。
4. 両OS成功後、Ubuntu上で添付予定のファイルとリリースノートを再確認し、Release下書きを作成する。

成果物はWindows検証とRelease作成へそのまま渡し、公開前の再ビルドは行いません。ZIP・チェックサム・リリースノート以外のファイルがある場合は停止します。

main向けPRとmainへのpushでは、`Release preflight` が版別ノート・macOS配布物・Windowsで同じZIPを検証します。Actionは確認した完全コミットSHA、ランナーは具体的なOS版に固定します。検証用のNode.jsは26.15.1、Pythonは3.15.3で、Action自体のランタイムとは別です。

Release作成ジョブだけ組み込み `GITHUB_TOKEN` の `contents: write` 権限を使用します。PATやDeveloper ID証明書の登録は不要です。リポジトリまたは組織のポリシーでActionsと使用する公式Actionが許可されている必要があります。

## リリースの準備

1. `src/FujiPhotoRenamer.lrplugin/Info.lua` の `major`、`minor`、`revision` を決めます。タグとZIP名にはこの3つの値を使用し、`build` は含めません。同じ3値の版に別の配布物を出さないでください。
2. `CHANGELOG.md` のUnreleasedから対象の変更点を版別の見出しへ移します。例えば次の版が0.12.1だった場合：

   ```markdown
   ## Unreleased

   ## [0.12.1] - YYYY-MM-DD

   ### Fixed

   - リリースに含まれる変更内容。
   ```

   `## 0.12.1` 形式も使用できます。対象見出しは1個、本文は必須です。Releaseノートにはこの本文だけを使用します。

3. ローカルで版・ノート・配布資産を確認します。以下はv0.12.1の例です。実際のタグとInfo.luaの版が一致する場合だけ実行します。

   ```sh
   node --test tests/release_test.mjs tests/packaging_test.mjs
   node scripts/release.mjs prepare v0.12.1 build/release-preview
   node scripts/package.mjs --output build/release-preview
   node scripts/release.mjs verify v0.12.1 build/release-preview
   ```

   出力先は新規の空きディレクトリにします。既存のノートやZIPを上書きしません。

4. PRの検証結果を確認してmainへマージします。
5. mainに含まれる対象コミットを確認し、同じタグ・Releaseが存在しないことを確認した後、タグを作成・pushします。以下はv0.12.1の例です。

   ```sh
   git switch main
   git pull --ff-only origin main
   git tag -a v0.12.1 -m 'Fuji Photo Renamer v0.12.1'
   git push origin v0.12.1
   ```

   タグは `v数字.数字.数字` の形式のみ対応し、先頭ゼロ、`-beta` 等の接尾辞、Info.luaとの不一致を拒否します。既存タグを付け替えないでください。

## 下書きの確認と公開

`Release draft` の全ジョブ成功後、Releasesに以下の2ファイルを添付した下書きができます。

```text
fuji-photo-renamer-lightroom-plugin-<version>.zip
fuji-photo-renamer-lightroom-plugin-<version>.zip.sha256
```

1. タグのコミット・版、リリースノート、添付2ファイル、両OSのCI結果を照合する。
2. ZIPをダウンロードし、SHA-256を確認してから展開してLightroom Classicで確認する。[配布物検査](packaging.md#zipの動作確認)
3. Windowsの実機確認など未検証の範囲をノートに明記する。[テスト結果](testing.md)
4. 公開の可否を確認し、GitHub画面で下書きを手動公開する。検証扱いにする場合は公開時にPre-releaseを選択する。

ワークフローはReleaseを自動公開せず、Latest扱い・リポジトリ設定を変更しません。

## 失敗した場合

- タグ・版・版別ノートの不一致はビルド前に停止します。必要な修正をmainへマージし、原則として新しい版・タグで実行してください。
- ビルド・Windows検証が失敗すると下書きを作成しません。原因の解消と検証を先に行います。
- 通信やランナー割り当てなど一時的な基盤障害の場合は同じタグで再実行できます。コード変更が必要な不具合は同じタグでは取り込めません。既存タグを強制移動しないでください。
- 既存Releaseがあれば `gh release create` は失敗します。アップロード途中の未公開下書きは添付内容を確認し、管理者が不要と確認したものだけ手動削除して再実行します。公開済みRelease、タグは自動削除しません。
- 中間成果物の保持期間は14日です。期限後に必要な場合は全ジョブを再実行します。同一タグのRelease実行は並行しない設定です。

## 参照

- [GitHubホストランナーの仕様](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- [GitHub CLIのRelease作成](https://cli.github.com/manual/gh_release_create)
- [Releaseの管理](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)

過去のv0.10系タグ実行、旧ExifTool/Perl依存、CIの障害対応の記録は[v0.12.0時点の文書原本](https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin/blob/v0.12.0/docs/releases.md#初回タグでの停止と修正2026-10-24)に保存しています。
