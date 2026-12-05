"""Format Replay Scrapyard's handwritten Odin, or check it with --check.

Runs the repository formatter, tools/format/format.sh, over scripts/, shared/ and tools/.
"""

import argparse
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[1]
FORMATTER = ROOT.parents[1] / "tools" / "format" / "format.sh"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    command = ["bash", str(FORMATTER)] + (["--check"] if args.check else [])
    command += [str(ROOT / directory) for directory in ("scripts", "shared", "tools")]
    raise SystemExit(subprocess.run(command, cwd=ROOT).returncode)


if __name__ == "__main__":
    main()
