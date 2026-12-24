import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import { createReadStream } from 'node:fs';
import * as fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const sha256 = data => createHash('sha256').update(data).digest('hex');

export async function hashFile(filename) {
    const hash = createHash('sha256');
    for await (const chunk of createReadStream(filename)) hash.update(chunk);
    return hash.digest('hex');
}

export function run(command, args, options = {}) {
    return new Promise((resolve, reject) => {
        const { log, timeout = 180000, ...spawnOptions } = options;
        const child = spawn(command, args, { cwd: root, stdio: log ? ['ignore', log, log] : 'pipe', ...spawnOptions });
        child.stdin?.end();
        const timer = setTimeout(() => child.kill('SIGTERM'), timeout);
        timer.unref();
        let stdout = '', stderr = '';
        child.stdout?.on('data', data => { stdout += data; });
        child.stderr?.on('data', data => { stderr += data; });
        child.on('error', error => { clearTimeout(timer); reject(error); });
        child.on('close', (code, signal) => {
            clearTimeout(timer);
            if (code !== 0) reject(new Error(`${command} failed (${signal ?? code}): ${stderr.slice(-4000)}`));
            else resolve(stdout.trim());
        });
    });
}

export function parseOptions(argv) {
    const result = { platform: process.platform === 'darwin' ? 'macos' : 'windows',
        python: 'python3', output: path.join(root, 'dist') };
    for (let index = 0; index < argv.length; index++) {
        const flag = argv[index];
        if (flag === '--help') result.help = true;
        else if (['--platform', '--python', '--output'].includes(flag) && argv[index + 1] && !argv[index + 1].startsWith('--')) {
            result[flag.slice(2)] = argv[++index];
        } else throw new Error(`Unknown or incomplete option: ${flag}`);
    }
    if (!['macos', 'windows', 'all'].includes(result.platform)) throw new Error('Use --platform macos, windows or all');
    result.output = path.resolve(result.output);
    return result;
}

export async function inventory(directory) {
    const files = [];
    async function walk(folder) {
        for (const entry of (await fs.readdir(folder, { withFileTypes: true })).sort((a, b) => a.name.localeCompare(b.name, 'en'))) {
            const filename = path.join(folder, entry.name);
            if (entry.isSymbolicLink()) throw new Error(`Symlink not allowed: ${filename}`);
            if (entry.isDirectory()) await walk(filename);
            else if (entry.isFile()) {
                const relative = path.relative(directory, filename).split(path.sep).join('/');
                if (relative.includes('\n') || relative.includes('\r')) throw new Error('Control characters in package path');
                files.push({ path: relative, sha256: await hashFile(filename), executable: Boolean((await fs.stat(filename)).mode & 0o111) });
            } else throw new Error(`Non-regular file: ${filename}`);
        }
    }
    await walk(directory);
    return files;
}

export async function copyFile(source, destination) {
    await fs.mkdir(path.dirname(destination), { recursive: true });
    await fs.copyFile(source, destination);
    await fs.chmod(destination, 0o644);
}

export function targets(options) {
    return options.platform === 'all' ? ['windows', 'macos'] : [options.platform];
}
