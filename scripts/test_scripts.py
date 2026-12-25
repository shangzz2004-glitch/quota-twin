import importlib.util
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
import errno
import os
import shutil
import io
from contextlib import ExitStack
from unittest.mock import patch


def load(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(name.replace('_', '-') + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


migration = load('migrate_install')
scanner = load('check_public')


class MigrationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.old = self.bundle('AI额度监控.app')
        self.bundle('QuotaTwin.app')
        self.agent = self.home / 'Library/LaunchAgents/local.ai.quotabar.plist'
        self.agent.parent.mkdir(parents=True)
        self.original = plistlib.dumps({'Label': 'local.ai.quotabar', 'ProgramArguments': [str(self.old / 'Contents/MacOS/AIQuotaBar')], 'RunAtLoad': True})
        self.agent.write_bytes(self.original)
        self.calls = []

    def bundle(self, name):
        bundle = self.home / 'Applications' / name
        exe = bundle / 'Contents/MacOS/AIQuotaBar'
        exe.parent.mkdir(parents=True)
        exe.write_bytes(b'executable fixture')
        exe.chmod(0o755)
        (bundle / 'Contents/Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'local.ai.quotabar', 'CFBundleExecutable': 'AIQuotaBar', 'CFBundlePackageType': 'APPL'}))
        return bundle

    def command(self, args, **kwargs):
        self.calls.append(args)
        return subprocess.CompletedProcess(args, 0)

    def test_fake_directory_preserved(self):
        (self.old / 'Contents/MacOS/AIQuotaBar').unlink()
        with self.assertRaises(FileNotFoundError):
            migration.migrate(self.home, self.command)
        self.assertTrue(self.old.exists())
        self.assertEqual(self.agent.read_bytes(), self.original)

    def test_symlink_executable_preserved(self):
        exe = self.old / 'Contents/MacOS/AIQuotaBar'
        exe.unlink()
        exe.symlink_to('/bin/true')
        with self.assertRaises(ValueError):
            migration.migrate(self.home, self.command)
        self.assertTrue(self.old.exists())

    def test_bootstrap_failure_restores_original(self):
        def command(args, **kwargs):
            self.calls.append(args)
            if args[1] == 'bootstrap' and kwargs.get('check'):
                raise subprocess.CalledProcessError(1, args)
            return subprocess.CompletedProcess(args, 0)
        with self.assertRaises(subprocess.CalledProcessError):
            migration.migrate(self.home, command)
        self.assertEqual(self.agent.read_bytes(), self.original)
        self.assertEqual(sum(c[1] == 'bootstrap' for c in self.calls), 2)
        self.assertTrue(self.old.exists())

    def test_write_failure_restores_original(self):
        def fail(*args):
            raise OSError(errno.ENOSPC, 'disk full')
        with patch.object(migration.os, 'fsync', side_effect=fail):
            with self.assertRaises(OSError):
                migration.migrate(self.home, self.command)
        self.assertEqual(self.agent.read_bytes(), self.original)
        self.assertFalse(any(c[1] in ('bootout', 'bootstrap') for c in self.calls))
        self.assertEqual(list(self.agent.parent.glob('.quota-migrate-*')), [])
        self.assertTrue(self.old.exists())

    def test_backup_write_full_before_bootout(self):
        real = migration.stage
        count = 0
        def stage(path, data):
            nonlocal count
            count += 1
            if count == 2:
                raise OSError(errno.ENOSPC, 'disk full')
            return real(path, data)
        with patch.object(migration, 'stage', side_effect=stage):
            with self.assertRaises(OSError):
                migration.migrate(self.home, self.command)
        self.assertEqual(self.agent.read_bytes(), self.original)
        self.assertFalse(any(c[1] == 'bootout' for c in self.calls))
        self.assertEqual(list(self.agent.parent.glob('.quota-migrate-*')), [])

    def test_bootstrap_failure_full_disk_atomic_restore(self):
        original_open, original_io, original_os = open, io.open, os.open
        with ExitStack() as full:
            def guard_open(original):
                def guarded(file, mode='r', *args, **kwargs):
                    if any(flag in mode for flag in ('w', 'a', 'x', '+')):
                        raise OSError(errno.ENOSPC, 'disk full')
                    return original(file, mode, *args, **kwargs)
                return guarded
            def guard_os(file, flags, *args, **kwargs):
                if flags & (os.O_WRONLY | os.O_RDWR | os.O_CREAT):
                    raise OSError(errno.ENOSPC, 'disk full')
                return original_os(file, flags, *args, **kwargs)
            def command(args, **kwargs):
                self.calls.append(args)
                if args[1] == 'bootstrap' and kwargs.get('check'):
                    full.enter_context(patch('builtins.open', side_effect=guard_open(original_open)))
                    full.enter_context(patch('io.open', side_effect=guard_open(original_io)))
                    full.enter_context(patch('os.open', side_effect=guard_os))
                    with self.assertRaises(OSError):
                        self.agent.write_bytes(b'impossible')
                    raise subprocess.CalledProcessError(1, args)
                return subprocess.CompletedProcess(args, 0)
            with self.assertRaises(subprocess.CalledProcessError):
                migration.migrate(self.home, command)
        self.assertEqual(self.agent.read_bytes(), self.original)
        self.assertEqual(sum(c[1] == 'bootstrap' for c in self.calls), 2)
        self.assertEqual(list(self.agent.parent.glob('.quota-migrate-*')), [])
        self.assertTrue(self.old.exists())

    def test_failed_replace_restarts_original_without_rollback(self):
        with patch.object(migration.os, 'replace', side_effect=OSError(errno.ENOSPC, 'disk full')) as replace:
            with self.assertRaises(OSError):
                migration.migrate(self.home, self.command)
        self.assertEqual(replace.call_count, 1)
        self.assertEqual(self.agent.read_bytes(), self.original)
        self.assertEqual(sum(c[1] == 'bootstrap' for c in self.calls), 1)
        self.assertEqual(list(self.agent.parent.glob('.quota-migrate-*')), [])
        self.assertTrue(self.old.exists())

    def test_failed_rollback_preserves_backup(self):
        real_replace = migration.os.replace
        def replace(source, target):
            if Path(source).read_bytes() == self.original:
                raise OSError(errno.ENOSPC, 'rollback disk full')
            return real_replace(source, target)
        def command(args, **kwargs):
            self.calls.append(args)
            if args[1] == 'bootstrap':
                raise subprocess.CalledProcessError(1, args)
            return subprocess.CompletedProcess(args, 0)
        with patch.object(migration.os, 'replace', side_effect=replace):
            with patch('sys.stderr', new_callable=io.StringIO) as errors:
                with self.assertRaises(OSError) as raised:
                    migration.migrate(self.home, command)
        self.assertEqual(raised.exception.errno, errno.ENOSPC)
        backups = list(self.agent.parent.glob('.quota-migrate-*'))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), self.original)
        self.assertIn(str(backups[0]), errors.getvalue())
        self.assertTrue(self.old.exists())

    def test_valid_migration(self):
        migration.migrate(self.home, self.command)
        self.assertFalse(self.old.exists())
        self.assertIn('QuotaTwin.app', plistlib.loads(self.agent.read_bytes())['ProgramArguments'][0])

    def test_signature_failure_preserves_old(self):
        def command(args, **kwargs):
            if args[0] == 'codesign' and str(self.old) == args[-1]:
                raise subprocess.CalledProcessError(1, args)
            return self.command(args, **kwargs)
        with self.assertRaises(subprocess.CalledProcessError):
            migration.migrate(self.home, command)
        self.assertTrue(self.old.exists())
        self.assertEqual(self.agent.read_bytes(), self.original)


class ScannerTests(unittest.TestCase):
    def test_generic_sensitive_patterns(self):
        samples = ['/' + 'Users/' + 'example/', 'demo' + '@' + 'example.com', '/' + 'a' * 32 + '/', '/' + 'b' * 64 + '/', 'Bearer ' + 'x' * 24, 'sk-' + 'z' * 24, '-----BEGIN ' + 'PRIVATE KEY-----']
        for sample in samples:
            with self.subTest(sample=sample[:5]):
                self.assertTrue(scanner.violations('example.txt', sample.encode()))

    def test_ignored_paths(self):
        for name in ['.build/file', '.runtime/file', 'design/logos/file']:
            self.assertTrue(scanner.violations(name, b''))

    def test_scanner_self_passes(self):
        self.assertFalse(scanner.violations('scripts/check-public.py', Path(scanner.__file__).read_bytes()))


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home = self.root / 'home'
        self.home.mkdir()
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for name, body in [('pgrep', 'exit 1'), ('open', 'exit 0'), ('curl', 'exit 99')]:
            command = self.bin / name
            command.write_text('#!/bin/bash\n' + body + '\n')
            command.chmod(0o755)
        release = Path(__file__).resolve().parents[1] / '.build/release'
        self.archive = self.root / 'QuotaTwin-v1.0.0-macos-universal.zip'
        shutil.copyfile(release / self.archive.name, self.archive)
        shutil.copyfile(release / 'SHA256SUMS.txt', self.root / 'SHA256SUMS.txt')
        self.env = dict(os.environ, HOME=str(self.home), PATH=str(self.bin) + ':' + os.environ['PATH'], QUOTATWIN_LOCAL_ARCHIVE=str(self.archive))
        for name in ['QUOTATWIN_LOCAL_SUMS', 'QUOTATWIN_INSTALL_DIR']:
            self.env.pop(name, None)

    def install(self, *args):
        return subprocess.run(['bash', str(Path(__file__).resolve().parents[1] / 'install.sh'), *args], env=self.env, cwd=self.root, capture_output=True)

    def test_hash_success(self):
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        link = self.home / '.local/bin/quotatwin'
        self.assertTrue(link.is_symlink())
        self.assertEqual(subprocess.check_output([str(link), '--version']).decode().strip(), 'QuotaTwin 1.0.0')

    def test_hash_tamper(self):
        with self.archive.open('ab') as stream:
            stream.write(b'tampered')
        self.assertNotEqual(self.install().returncode, 0)
        self.assertFalse((self.home / 'Applications/QuotaTwin.app').exists())

    def test_unrelated_command_preserved(self):
        link = self.home / '.local/bin/quotatwin'
        link.parent.mkdir(parents=True)
        link.write_text('user command')
        self.assertEqual(self.install().returncode, 0)
        self.assertFalse(link.is_symlink())
        self.assertEqual(link.read_text(), 'user command')

    def test_third_party_symlink_preserved_by_both_scripts(self):
        link = self.home / '.local/bin/quotatwin'
        link.parent.mkdir(parents=True)
        third = '/tmp/third-party/QuotaTwin.app/Contents/MacOS/quotatwin'
        link.symlink_to(third)
        self.assertEqual(self.install().returncode, 0)
        self.assertEqual(os.readlink(link), third)
        result = subprocess.run(['bash', str(Path(__file__).resolve().parents[1] / 'scripts/link-cli.sh'), 'home/Applications/QuotaTwin.app'], env=self.env, cwd=self.root, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(os.readlink(link), third)

    def test_relative_install_path_and_link_script(self):
        result = self.install('--install-dir', './rel-apps')
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        link = self.home / '.local/bin/quotatwin'
        target = os.readlink(link)
        self.assertTrue(Path(target).is_absolute())
        self.assertEqual(Path(target), self.root.resolve() / 'rel-apps/QuotaTwin.app/Contents/MacOS/quotatwin')
        self.assertEqual(subprocess.run([str(link), '--version'], capture_output=True).returncode, 0)
        link.unlink()
        result = subprocess.run(['bash', str(Path(__file__).resolve().parents[1] / 'scripts/link-cli.sh'), './rel-apps/QuotaTwin.app'], env=self.env, cwd=self.root, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(os.readlink(link), target)
        self.assertEqual(subprocess.run([str(link), '--version'], capture_output=True).returncode, 0)


if __name__ == '__main__':
    unittest.main()
