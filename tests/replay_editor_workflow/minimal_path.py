"""Make a PATH directory with the system's ordinary tools and no Python.

Editors in the Replay authoring checks run with only this directory on PATH, so
the dock's built-in actions prove they start no Python. The project's build
entry point may still run the interpreter its first build recorded.

Usage: python3 minimal_path.py DIRECTORY   (prints the PATH value)
"""
from pathlib import Path
import os
import re
import shutil
import sys

SYSTEM = ('/usr/bin', '/bin', '/usr/sbin', '/sbin')
PYTHON = re.compile(r'(python|pydoc|pip|idle|2to3)', re.IGNORECASE)


def without_python(directory):
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    for folder in SYSTEM:
        if not os.path.isdir(folder):
            continue
        for name in sorted(os.listdir(folder)):
            source = os.path.join(folder, name)
            target = directory / name
            if PYTHON.match(name) or target.is_symlink() or os.path.isdir(source) or not os.access(source, os.X_OK):
                continue
            target.symlink_to(source)
    path = str(directory)
    assert shutil.which('python3', path=path) is None and shutil.which('python', path=path) is None, path
    return path


if __name__ == '__main__':
    print(without_python(sys.argv[1]))
