import test from 'node:test';
import assert from 'node:assert/strict';
import * as fs from 'node:fs/promises';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { inventory, parseOptions, run } from '../scripts/packaging.mjs';
import { runtimeFile, pluginVersion } from '../scripts/package.mjs';
async function temporary(callback) {
    const directory = await fs.mkdtemp(path.join(os.tmpdir(), 'fuji-packaging-test-'));
    try { await callback(directory); }
    finally { await fs.rm(directory, { recursive: true, force: true }); }
}
test('source inventory refuses symlinks', () => temporary(async directory => {
    await fs.writeFile(path.join(directory, 'original'), 'original');
    await fs.symlink('original', path.join(directory, 'alias')); await assert.rejects(inventory(directory), /Symlink/);
}));
test('runtime allowlist contains all and only the production Lua files', async () => {
    const source = new URL('../src/FujiPhotoRenamer.lrplugin/', import.meta.url);
    const entries = await inventory(fileURLToPath(source));
    for (const entry of entries.filter(e => e.path.endsWith('.lua'))) assert.equal(runtimeFile(entry.path), true, entry.path);
    for (const name of ['Info.lua', 'core/TokenResolver.lua', 'MetadataLoader.lua', 'infrastructure/TiffReader.lua']) {
        assert.equal(runtimeFile(name), true);
    }
    for (const name of ['tests/private.lua', 'fixtures/private/photo.jpg', 'core/Other.lua', '../secret.lua',
        'vendor/macos/exiftool', 'dkjson.lua', 'ExifToolLoader.lua', 'infrastructure/ExifTool.lua',
        'infrastructure/ExifToolRead.sh', 'infrastructure/ExifToolRead.ps1', '.DS_Store', 'README.md']) {
        assert.equal(runtimeFile(name), false);
    }
});
test('plugin version is taken from Info.lua and invalid declarations fail', () => {
    assert.deepEqual(pluginVersion('VERSION = { major = 0, minor = 9, revision = 1, build = 22 }'), { version: '0.9.1', build: 22 });
    assert.throws(() => pluginVersion('VERSION = {}'), /Cannot read/);
});
test('invalid target, architecture, build parallelism and incomplete options fail', () => {
    for (const args of [['--platform', 'linux'], ['--arch', 'other'], ['--arch', 'x64'], ['--arch', 'universal'], ['--jobs', '0'], ['--jobs', '17'], ['--platform'], ['--unknown']]) assert.throws(() => parseOptions(args));
    assert.equal(parseOptions(['--platform', 'all', '--output', 'trial']).output, path.resolve('trial'));
});
test('subprocess failure cannot be mistaken for success', async () => {
    await assert.rejects(run(process.execPath, ['-e', 'process.exit(7)']), /failed \(7\)/);
    await assert.rejects(run('/nonexistent/fuji-tool', []), /ENOENT/);
});
