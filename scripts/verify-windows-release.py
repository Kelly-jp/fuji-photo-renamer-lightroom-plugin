#!/usr/bin/env python3
"""Run the extracted Windows bundle with the CI-built, UTF-8 enabled Lua 5.1 x64."""
from pathlib import Path
import platform
import sys
from verify_package import smoke


def main():
    if sys.platform != 'win32' or platform.machine().upper() not in ('AMD64', 'X86_64'):
        raise ValueError('Run this smoke test on Windows x64')
    if len(sys.argv) != 3:
        raise ValueError('Pass the Windows release ZIP and the test Lua 5.1 executable')
    archive, lua = (Path(value).resolve() for value in sys.argv[1:])
    with lua.open('rb') as f:
        f.seek(0x3c)
        f.seek(int.from_bytes(f.read(4), 'little'))
        if f.read(6) != b'PE\0\0\x64\x86':
            raise ValueError('Expected an x64 PE test interpreter')
    smoke(archive, 'windows', lua)


if __name__ == '__main__':
    main()
