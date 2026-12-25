#!/usr/bin/env python3
"""Scan tracked files for personal paths and common credential formats."""
import re
import subprocess
from pathlib import Path

PATTERNS = [
    r'/Users/[A-Za-z0-9._-]+/',
    r'[A-Za-z0-9._%+-]+@(?!users\.noreply\.github\.com\b)[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
    r'(?:/|\\)[0-9a-fA-F]{32}(?:[0-9a-fA-F]{32})?(?=/|\\|["\s]|$)',
    r'(?:sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|AIza[A-Za-z0-9_-]{30,})',
    r'Bearer\s+[A-Za-z0-9._~+/=-]{20,}',
    r'eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',
    r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----',
]


def violations(name, data):
    path = Path(name)
    if any(p in {'.build', '.runtime', '.DS_Store'} or p.endswith('.iconset') for p in path.parts) or name.startswith('design/logos/'):
        return True
    try:
        text = data.decode('utf-8')
    except UnicodeDecodeError:
        return False
    return any(re.search(pattern, text, re.IGNORECASE) for pattern in PATTERNS)


def main():
    paths = list(filter(None, subprocess.check_output(['git', 'ls-files', '-z']).decode().split('\0')))
    failed = [name for name in paths if violations(name, Path(name).read_bytes())]
    if failed:
        print('FAIL:', ', '.join(failed))
        raise SystemExit(1)
    print(f'PASS: {len(paths)} tracked files scanned')


if __name__ == '__main__':
    main()
