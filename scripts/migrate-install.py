#!/usr/bin/env python3
"""Validate bundles before cleanup; restore login configuration on failure."""
import os
from pathlib import Path
import plistlib
import shutil
import stat
import sys
import subprocess
import tempfile


def stage(path, content):
    fd, name = tempfile.mkstemp(prefix='.quota-migrate-', dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        return Path(name)
    except BaseException:
        os.unlink(name)
        raise


def atomic_write(path, content):
    name = stage(path, content)
    try:
        os.replace(name, path)
    finally:
        name.unlink(missing_ok=True)


def validate_bundle(bundle, run):
    contents = bundle / 'Contents'
    executable = contents / 'MacOS/AIQuotaBar'
    info = contents / 'Info.plist'
    for directory in [bundle, contents, contents / 'MacOS']:
        if directory.is_symlink() or not directory.is_dir():
            raise ValueError('包结构无效，保留旧包')
    for file in [info, executable]:
        if file.is_symlink() or not stat.S_ISREG(file.stat().st_mode):
            raise ValueError('包文件无效，保留旧包')
    metadata = plistlib.loads(info.read_bytes())
    if (bundle.suffix != '.app' or metadata.get('CFBundleIdentifier') != 'local.ai.quotabar'
            or metadata.get('CFBundlePackageType') != 'APPL'
            or metadata.get('CFBundleExecutable') != 'AIQuotaBar'
            or not os.access(executable, os.X_OK)):
        raise ValueError('包身份或执行权限无效，保留旧包')
    run(['codesign', '--verify', '--strict', str(bundle)], check=True)


def migrate(home, run=subprocess.run):
    old = home / 'Applications/AI额度监控.app'
    new = home / 'Applications/QuotaTwin.app'
    agent = home / 'Library/LaunchAgents/local.ai.quotabar.plist'
    validate_bundle(new, run)
    if old.exists() or old.is_symlink():
        validate_bundle(old, run)
    if agent.is_file() and not agent.is_symlink():
        original = agent.read_bytes()
        data = plistlib.loads(original)
        args = data.get('ProgramArguments', [])
        if data.get('Label') == 'local.ai.quotabar' and args and args[0] == str(old / 'Contents/MacOS/AIQuotaBar'):
            data['ProgramArguments'][0] = str(new / 'Contents/MacOS/AIQuotaBar')
            domain = f'gui/{os.getuid()}'
            loaded = run(['launchctl', 'print', domain + '/local.ai.quotabar'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
            new_tmp = bak_tmp = None
            preserve_backup = False
            try:
                # Both durable files must exist before disturbing the loaded agent.
                new_tmp = stage(agent, plistlib.dumps(data))
                bak_tmp = stage(agent, original)
                if loaded:
                    run(['launchctl', 'bootout', domain, str(agent)], check=True)
                replaced = False
                try:
                    os.replace(new_tmp, agent)
                    replaced = True
                    run(['launchctl', 'bootstrap', domain, str(agent)], check=True)
                except Exception:
                    if replaced:
                        try:
                            os.replace(bak_tmp, agent)
                        except Exception:
                            preserve_backup = True
                            print(f'回滚失败：原配置备份已保留，请人工恢复：{bak_tmp}', file=sys.stderr)
                            raise
                    run(['launchctl', 'bootstrap', domain, str(agent)], check=False)
                    raise
            finally:
                for temporary in (new_tmp, bak_tmp):
                    if temporary is not None and not (preserve_backup and temporary == bak_tmp):
                        temporary.unlink(missing_ok=True)
    if old.exists():
        # Repeat validation immediately before destructive cleanup.
        validate_bundle(old, run)
        shutil.rmtree(old)
        print('已清理已核验结构、身份和签名的旧包')


if __name__ == '__main__':
    migrate(Path.home())
