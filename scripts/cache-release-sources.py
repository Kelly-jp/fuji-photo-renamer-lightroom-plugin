#!/usr/bin/env python3
"""Cache pinned release sources via standard HTTPS, independent of Node's HTTP parser."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import urllib.request

ROOT = Path(__file__).resolve().parents[1]


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            result.update(chunk)
    return result.hexdigest()


def cache_source(source, directory):
    name = source['filename']
    if (not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]*', name)
            or not re.fullmatch(r'[a-f0-9]{64}', source['sha256'])
            or not source['url'].startswith('https://')):
        raise ValueError('Invalid pinned source')
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / name
    if target.is_symlink():
        raise ValueError('Cache must be a regular file')
    if target.exists():
        if not target.is_file() or digest(target) != source['sha256']:
            raise ValueError('Cached SHA-256 mismatch: ' + name)
        return target
    partial = directory / f'{name}.{os.getpid()}.partial'
    created = False
    try:
        with partial.open('xb') as output:
            created = True
            with urllib.request.urlopen(source['url'], timeout=120) as response:
                shutil.copyfileobj(response, output)
        if digest(partial) != source['sha256']:
            raise ValueError('Downloaded SHA-256 mismatch: ' + name)
        # Link publication preserves an existing file from another process instead of replacing it.
        os.link(partial, target)
        return target
    finally:
        if created:
            partial.unlink()


def main():
    # Only the CI test interpreter uses this source. No downloads occur during packaging.
    cached = cache_source({
        'filename': 'lua-5.1.5.tar.gz',
        'url': 'https://www.lua.org/ftp/lua-5.1.5.tar.gz',
        'sha256': '2640fc56a795f29d28ef15e13c34a47e223960b0240e8cb0a82d9b0738695333',
    }, ROOT / '.cache/downloads')
    print('Verified test source: ' + cached.name)


if __name__ == '__main__':
    main()
