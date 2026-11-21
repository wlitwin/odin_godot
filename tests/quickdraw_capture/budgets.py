"""Collect optimized Kit scale and Replay cold-restore observations in the dev shell."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess

ROOT = Path(__file__).resolve().parents[2]
KINDS = {"KIT_REPAIR", "KIT_RECOVERY", "REPLAY_RESTORE"}


def measure(out, odin, suite, expected):
    binary = out / suite
    args = [
        odin,
        "test",
        str(ROOT / "tests" / suite),
        f"-collection:godot={ROOT}",
        "-o:speed",
        "-define:ODIN_TEST_THREADS=1",
        f"-out:{binary}",
        "-keep-executable",
    ]
    proc = subprocess.run(
        args, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
    )
    (out / f"{suite}.log").write_text(proc.stdout)
    proc.check_returncode()
    records = []
    for line in proc.stdout.splitlines():
        fields = line.split()
        if not fields or fields[0] not in KINDS:
            continue
        row = {"kind": fields[0]}
        for pair in fields[1:]:
            name, value = pair.split("=", 1)
            row[name] = float(value) if "." in value else int(value)
        records.append(row)
    if {row["kind"] for row in records} != expected:
        raise ValueError(f"incomplete {suite} output")
    return {
        "records": records,
        "binary_sha256": hashlib.sha256(binary.read_bytes()).hexdigest(),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path, help="new output directory")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=False)
    odin = os.environ.get("ODIN", "odin")
    result = {
        "system": platform.platform(),
        "machine": platform.machine(),
        "compiler": subprocess.check_output([odin, "version"], text=True).strip(),
        "flags": ["-o:speed", "-define:ODIN_TEST_THREADS=1"],
    }
    result["kit"] = measure(args.out, odin, "kitstress", {"KIT_REPAIR", "KIT_RECOVERY"})
    result["replay"] = measure(args.out, odin, "replay_quickdraw", {"REPLAY_RESTORE"})
    (args.out / "budgets.json").write_text(json.dumps(result, indent=2) + "\n")
    print("SHIPPING_BUDGETS_OK", args.out)
