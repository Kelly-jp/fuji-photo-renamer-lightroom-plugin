import * as fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { root, parseOptions, targets, copyFile, inventory, hashFile, run } from './packaging.mjs';

const runtime = new Set([
    'Info.lua', 'ExportServiceProvider.lua', 'MetadataLoader.lua',
    'Phase2Diagnostic.lua', 'Phase2MetadataDiagnostic.lua', 'Phase3Diagnostic.lua', 'Phase4Diagnostic.lua',
    'core/CollisionResolver.lua', 'core/FilenameExclusions.lua', 'core/FilenameSanitizer.lua',
    'core/JpegIntegrity.lua', 'core/ManufacturerNormalizer.lua', 'core/MetadataResolver.lua',
    'core/MetadataTags.lua', 'core/TemplateParser.lua', 'core/TokenResolver.lua',
    'infrastructure/ExportArtifact.lua', 'infrastructure/ExportPostProcessing.lua', 'infrastructure/FileMetadata.lua',
    'infrastructure/FileSystem.lua', 'infrastructure/JpegMetadata.lua', 'infrastructure/MetadataReader.lua',
    'infrastructure/MetadataSourceResolver.lua', 'infrastructure/TiffReader.lua', 'infrastructure/XmpReader.lua',
    'lightroom/ExportServiceProvider.lua', 'ui/ExportDialog.lua',
]);

export function runtimeFile(filename) {
    return runtime.has(filename);
}

export function pluginVersion(info) {
    const match = info.match(/VERSION\s*=\s*\{\s*major\s*=\s*(\d+),\s*minor\s*=\s*(\d+),\s*revision\s*=\s*(\d+),\s*build\s*=\s*(\d+)\s*\}/);
    if (!match) throw new Error('Cannot read the plugin version from Info.lua');
    return { version: match.slice(1, 4).join('.'), build: Number(match[4]) };
}

export async function packageTarget(platform, options) {
    if (!['macos', 'windows'].includes(platform)) throw new Error('Unknown package target');
    const source = path.join(root, 'src/FujiPhotoRenamer.lrplugin');
    const version = pluginVersion(await fs.readFile(path.join(source, 'Info.lua'), 'utf8'));
    const target = platform;
    const filename = `fuji-photo-renamer-lightroom-plugin-${version.version}-${target}.zip`;
    const dist = options.output;
    await fs.mkdir(dist, { recursive: true });
    for (const name of [filename, `${filename}.sha256`]) {
        try { await fs.access(path.join(dist, name)); throw new Error(`Refusing to replace existing distribution: ${name}`); }
        catch (error) { if (error.code !== 'ENOENT') throw error; }
    }
    // Keep staging on the output filesystem so exclusive publication can use a hard link.
    const workspace = await fs.mkdtemp(path.join(dist, '.package-'));
    const plugin = path.join(workspace, 'FujiPhotoRenamer.lrplugin');
    await fs.mkdir(plugin);
    try {
        const entries = await inventory(source);
        const included = entries.filter(entry => runtimeFile(entry.path));
        if (included.length !== runtime.size) throw new Error('Missing required plugin source');
        for (const entry of included) {
            const src = path.join(source, entry.path);
            const code = await fs.readFile(src, 'utf8');
            if (code.includes('\0') || /(?:LrTasks|tasks)\.execute\b|\b(?:os\.execute|io\.popen)\b|ExifTool|dkjson/i.test(code)) {
                throw new Error('Unexpected executable or external dependency: ' + entry.path);
            }
            await copyFile(src, path.join(plugin, entry.path));
        }
        await copyFile(path.join(root, 'LICENSE'), path.join(plugin, 'LICENSE'));
        await fs.writeFile(path.join(plugin, 'INSTALL.md'), `# インストール

対象は${platform === 'windows' ? 'Windows x64' : 'macOS Apple Silicon'} の Lightroom Classic です。

1. ZIPを新しいフォルダーへ解凍し、FujiPhotoRenamer.lrpluginを配置します。
2. Lightroom Classicの「ファイル → プラグインマネージャー」で旧版の登録を確認し、新しいフォルダーを選びます。
3. 書き出し先「Fuji Photo Renamer」でテンプレートと保存先を設定し、複製素材で確認します。

プラグインはLightroom SDKとLuaだけで動作します。追加ツールのインストールは不要です。
カタログ情報を使う設定とC2PA削除は既定OFFです。C2PA削除は今回生成したJPEGのJUMBF全体を除去します。
旧版に重ねて展開すると古いファイルが残ります。過去の実行ファイルパスは参照しません。
詳細: https://github.com/Kelly-jp/fuji-photo-renamer-lightroom-plugin
`);
        const files = await inventory(plugin);
        if (files.some(file => file.executable)) throw new Error('Executable payloads are prohibited');
        const manifest = { schemaVersion: 2, ...version, platform,
            arch: platform === 'macos' ? 'arm64' : 'x64', files };
        await fs.writeFile(path.join(plugin, 'PACKAGE_MANIFEST.json'), JSON.stringify(manifest, null, 2) + '\n');
        const archive = path.join(workspace, filename);
        await run(options.python, [path.join(root, 'scripts/archive.py'), 'zip', plugin, archive]);
        const digest = await hashFile(archive);
        const checksum = path.join(workspace, `${filename}.sha256`);
        await fs.writeFile(checksum, `${digest}  ${filename}\n`);
        await fs.link(archive, path.join(dist, filename));
        await fs.link(checksum, path.join(dist, `${filename}.sha256`));
        await fs.rm(workspace, { recursive: true });
        console.log(`Packaged: ${path.join(dist, filename)}\nSHA-256: ${digest}`);
        return path.join(dist, filename);
    } catch (error) {
        throw new Error(`${error.message}\nUnpublished build retained for inspection: ${workspace}`);
    }
}

async function main() {
    const options = parseOptions(process.argv.slice(2));
    if (options.help) {
        console.log('node scripts/package.mjs --platform macos|windows|all [--python python3] [--output dist]');
        return;
    }
    for (const platform of targets(options)) await packageTarget(platform, options);
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
    main().catch(error => { console.error(error.message); process.exitCode = 1; });
}
