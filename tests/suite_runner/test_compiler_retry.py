from pathlib import Path
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
RETRY = ROOT / 'tests/compiler_retry.py'

# A stand-in compiler. Each call appends its arguments to calls.txt, then ends as
# the next word of plan.txt says: a signal name ends it with that signal, a number
# is its exit code. Once the plan is used up it exits 0.
FAKE = '''#!/bin/sh
here="$(dirname "$0")"
echo "$*" >>"$here/calls.txt"
step="$(head -n 1 "$here/plan.txt")"
tail -n +2 "$here/plan.txt" >"$here/plan.next"; mv "$here/plan.next" "$here/plan.txt"
case "$step" in
    SEGV|BUS|ABRT) kill -s "$step" $$ ;;
    '') exit 0 ;;
    *) exit "$step" ;;
esac
'''


class CompilerRetryTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='odin-compiler-retry-')
        self.root = Path(self.temporary.name)
        self.compiler = self.root / 'odin'
        self.compiler.write_text(FAKE)
        self.compiler.chmod(0o755)
        self.crashes = self.root / 'crashes.log'

    def tearDown(self):
        self.temporary.cleanup()

    def run_compiler(self, plan, *args, **environment):
        (self.root / 'plan.txt').write_text(''.join(step + '\n' for step in plan))
        env = dict(os.environ)
        env.pop('ODIN_GODOT_COMPILER_RETRY', None)
        env['ODIN_GODOT_COMPILER_CRASH_LOG'] = str(self.crashes)
        env.update(environment)
        return subprocess.run([sys.executable, str(RETRY), str(self.compiler), *args],
                              env=env, capture_output=True, text=True, timeout=20)

    def calls(self):
        path = self.root / 'calls.txt'
        return path.read_text().splitlines() if path.exists() else []

    def crash_lines(self):
        return self.crashes.read_text().splitlines() if self.crashes.exists() else []

    def test_crashed_compile_runs_once_more_with_a_warning(self):
        for command in ('build', 'check', 'test'):
            with self.subTest(command=command):
                (self.root / 'calls.txt').unlink(missing_ok=True)
                self.crashes.unlink(missing_ok=True)
                result = self.run_compiler(['SEGV'], command, 'pkg', '-out:x')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(self.calls(), [command + ' pkg -out:x'] * 2)
                self.assertIn('killed by SIGSEGV', result.stderr)
                self.assertIn('not a compile error', result.stderr)
                self.assertEqual(len(self.crash_lines()), 1)
                self.assertIn('SIGSEGV', self.crash_lines()[0])

    def test_bus_error_is_a_crash_too(self):
        result = self.run_compiler(['BUS'], 'build', 'pkg')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.calls()), 2)

    def test_compile_error_is_returned_unchanged(self):
        result = self.run_compiler(['1'], 'build', 'pkg')
        self.assertEqual(result.returncode, 1)
        self.assertEqual(len(self.calls()), 1)
        self.assertEqual(result.stderr, '')
        self.assertEqual(self.crash_lines(), [])

    def test_second_crash_ends_with_the_compiler_signal(self):
        result = self.run_compiler(['SEGV', 'SEGV'], 'check', 'pkg')
        self.assertEqual(result.returncode, -signal.SIGSEGV)
        self.assertEqual(len(self.calls()), 2)
        self.assertEqual(len(self.crash_lines()), 1)

    def test_other_signals_and_run_are_not_retried(self):
        for plan, args in ((['ABRT'], ('build', 'pkg')), (['SEGV'], ('run', 'pkg'))):
            with self.subTest(args=args):
                (self.root / 'calls.txt').unlink(missing_ok=True)
                result = self.run_compiler(plan, *args)
                self.assertLess(result.returncode, 0)
                self.assertEqual(len(self.calls()), 1)
                self.assertEqual(self.crash_lines(), [])

    def test_a_check_can_turn_the_retry_off(self):
        result = self.run_compiler(['SEGV'], 'build', 'pkg', ODIN_GODOT_COMPILER_RETRY='0')
        self.assertEqual(result.returncode, -signal.SIGSEGV)
        self.assertEqual(len(self.calls()), 1)

    def test_other_commands_pass_through(self):
        result = self.run_compiler(['0'], 'version')
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.calls(), ['version'])


class SuiteCompilerTests(unittest.TestCase):
    """run_all.sh sends a check's plain `odin` command through the retry."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='odin-suite-compiler-')
        self.root = Path(self.temporary.name)
        tests = self.root / 'tests'
        tests.mkdir()
        for name in ('suite_report.py', 'compiler_retry.py'):
            shutil.copy2(ROOT / 'tests' / name, tests / name)
        source = (ROOT / 'tests/run_all.sh').read_text()
        start = source.index('TESTS=(')
        end = source.index('\n)\n', start) + len('\n)\n')
        source = source[:start] + 'TESTS=(\n    "compile|COMPILE_OK|tests/compile.sh||native"\n)\n' + source[end:]
        start = source.index('TESTS+=(')
        end = source.index('\n)\n', start) + len('\n)\n')
        (tests / 'run_all.sh').write_text(source[:start] + source[end:])
        (tests / 'compile.sh').write_text('#!/usr/bin/env bash\nset -eu\nodin build pkg -out:pkg.bin\necho COMPILE_OK\n')
        compilers = self.root / 'compilers'
        compilers.mkdir()
        self.compiler = compilers / 'odin'
        self.compiler.write_text(FAKE)
        self.compiler.chmod(0o755)
        self.environment = {key: value for key, value in os.environ.items()
                            if not key.startswith(('SUITE_', 'ODIN_GODOT_COMPILER'))}
        self.environment.update(ODIN_GODOT_ROOT=str(self.root), GODOT=shutil.which('true'),
                                PATH=str(compilers) + os.pathsep + os.environ['PATH'])
        self.environment.pop('ODIN', None)

    def tearDown(self):
        self.temporary.cleanup()

    def run_suite(self, plan):
        (self.compiler.parent / 'plan.txt').write_text(''.join(step + '\n' for step in plan))
        return subprocess.run(['bash', str(self.root / 'tests/run_all.sh'), 'compile'],
                              env=self.environment, capture_output=True, text=True, timeout=30)

    def test_crashed_compile_in_a_check_runs_once_more(self):
        # The runner's own scriptgen build is the first compile; the check's is next.
        result = self.run_suite(['0', 'SEGV'])
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        log = (self.root / 'tests/.logs/compile.log').read_text()
        self.assertIn('killed by SIGSEGV', log)
        crashes = (self.root / 'tests/.logs/compiler-crashes.log').read_text().splitlines()
        self.assertEqual(len(crashes), 1)
        self.assertIn('build pkg -out:pkg.bin', crashes[0])
        self.assertIn('Odin compiler crashes retried: 1', result.stdout)

    def test_compile_error_still_fails_the_check(self):
        result = self.run_suite(['0', '1'])
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertNotIn('killed by', (self.root / 'tests/.logs/compile.log').read_text())
        self.assertNotIn('compiler crashes', result.stdout)


@unittest.skipUnless(shutil.which('odin'), 'needs the Odin compiler (run inside nix develop)')
class SuiteRecordedCompilerTests(unittest.TestCase):
    """A project built through the suite's wrapper remembers the real compiler."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='odin-suite-recorded-')
        self.root = Path(self.temporary.name)
        tests = self.root / 'tests'
        tests.mkdir()
        for name in ('suite_report.py', 'compiler_retry.py'):
            shutil.copy2(ROOT / 'tests' / name, tests / name)
        source = (ROOT / 'tests/run_all.sh').read_text()
        start = source.index('TESTS=(')
        end = source.index('\n)\n', start) + len('\n)\n')
        source = source[:start] + 'TESTS=(\n    "record|RECORD_OK|tests/record.sh||native"\n)\n' + source[end:]
        start = source.index('TESTS+=(')
        end = source.index('\n)\n', start) + len('\n)\n')
        (tests / 'run_all.sh').write_text(source[:start] + source[end:])
        # An engine-free entry, so the fixture needs no Godot and no scriptgen tree.
        (tests / 'core.tsv').write_text('utilities\trecord\t0\n')
        (tests / 'record.sh').write_text(
            '#!/usr/bin/env bash\nset -eu\n'
            'ODIN_GODOT_ROOT="$RECORD_REPO" SKIP_CORE=1 bash "$RECORD_REPO/build/build_scripts.sh" "$RECORD_PROJECT"\n'
            'echo RECORD_OK\n')
        self.project = self.root / 'project'
        (self.project / 'scripts').mkdir(parents=True)
        for name in ('project.godot', 'odin_godot.gdextension'):
            shutil.copy2(ROOT / 'tests/phase35' / name, self.project / name)
        for script in (ROOT / 'tests/phase35/scripts').glob('*.odin'):
            if not script.name.endswith('.gen.odin'):
                shutil.copy2(script, self.project / 'scripts' / script.name)
        self.real = str(Path(shutil.which('odin')).absolute())
        base = {key: value for key, value in os.environ.items()
                if not key.startswith(('SUITE_', 'ODIN_GODOT', 'SGEN_')) and key not in ('ODIN', 'ODIN_SHARE')}
        self.environment = dict(base, ODIN_GODOT_TOOL_CACHE_DIR=str(self.root / 'tool-cache'))

    def tearDown(self):
        self.temporary.cleanup()

    def test_project_remembers_the_real_compiler_and_builds_without_the_wrapper(self):
        suite = dict(self.environment, ODIN_GODOT_ROOT=str(self.root), RECORD_REPO=str(ROOT),
                     RECORD_PROJECT=str(self.project))
        result = subprocess.run(['bash', str(self.root / 'tests/run_all.sh'), 'record'], env=suite,
                                capture_output=True, text=True, timeout=300)
        log = (self.root / 'tests/.logs/record.log').read_text()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr + log)
        wrapper = self.root / 'tests/.logs/compiler'
        self.assertTrue((wrapper / 'bin/odin').is_file())
        recorded = (self.project / '.godot/odin_godot/toolchain/odin').read_text().strip()
        self.assertEqual(recorded, self.real)
        for path in self.project.rglob('*'):
            if path.is_file() and path.stat().st_size < 1 << 20:
                self.assertNotIn(str(wrapper), path.read_text(errors='replace'), path)

        # A later build outside the suite, as a launcher without the shell's PATH
        # would run it, uses the remembered compiler after the suite's logs are gone.
        shutil.rmtree(wrapper)
        outside = dict(self.environment, ODIN_GODOT_ROOT=str(ROOT), SKIP_CORE='1',
                       PATH='/usr/bin:/bin:/usr/sbin:/sbin')
        result = subprocess.run(['bash', str(ROOT / 'build/build_scripts.sh'), str(self.project)], env=outside,
                                capture_output=True, text=True, timeout=300)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.project / '.godot/odin_godot/toolchain/odin').read_text().strip(), self.real)


if __name__ == '__main__':
    unittest.main()
