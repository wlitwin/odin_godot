#!/usr/bin/env python3
"""Run the Odin compiler for the test suite and retry it once after a compiler crash.

The pinned compiler occasionally crashes with SIGSEGV or SIGBUS inside its own
worker threads (parser, checker and code generator), most often on a loaded
machine. run_all.sh puts a small `odin` command first on PATH that calls this
script with the real compiler's path. When the compiler process itself ends
with one of those signals during `build`, `check` or `test`, this script prints
a warning, appends a line to ODIN_GODOT_COMPILER_CRASH_LOG and runs the same
command once more. Every other outcome, including an ordinary compile error,
is returned unchanged. A check that exists to catch compiler crashes sets
ODIN_GODOT_COMPILER_RETRY=0 so that every crash fails it.

`run` is never retried: the compiler re-raises the signal that ended the
program it ran, so a signal there may come from the program. A test program's
own crash is caught by the test runner and reported as a failed test (exit
code 1), so a signal from `odin test` comes from the compiler or its linker.
"""
import os
import signal
import subprocess
import sys
import time

RETRIED_COMMANDS = {'build', 'check', 'test'}
CRASH_SIGNALS = {signal.SIGSEGV, signal.SIGBUS}


def note_crash(signal_name, args):
    command = 'odin ' + ' '.join(args)
    print('compiler_retry: WARNING: the Odin compiler was killed by ' + signal_name +
          ' (a compiler crash, not a compile error); running it once more: ' + command,
          file=sys.stderr, flush=True)
    log = os.environ.get('ODIN_GODOT_COMPILER_CRASH_LOG')
    if log:
        with open(log, 'a') as crashes:
            crashes.write('%s %s cwd=%s %s\n' % (time.strftime('%Y-%m-%d %H:%M:%S'), signal_name,
                                                 os.getcwd(), command))


def main():
    compiler, *args = sys.argv[1:]
    retry = (bool(args) and args[0] in RETRIED_COMMANDS and
             os.environ.get('ODIN_GODOT_COMPILER_RETRY', '1') != '0')
    while True:
        code = subprocess.run([compiler, *args]).returncode
        if not retry or code >= 0 or -code not in CRASH_SIGNALS:
            break
        note_crash(signal.Signals(-code).name, args)
        retry = False
    if code < 0:
        # End with the compiler's signal so callers see the same status.
        signal.signal(-code, signal.SIG_DFL)
        os.kill(os.getpid(), -code)
    sys.exit(code)


if __name__ == '__main__':
    main()
