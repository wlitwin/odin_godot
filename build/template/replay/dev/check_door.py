"""Run the shared-key door exercise against a built Replay starter."""

import argparse
from contextlib import ExitStack
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--godot", default=os.getenv("GODOT") or shutil.which("godot"))
args = parser.parse_args()
if not args.godot:
    parser.error("set GODOT or pass --godot /path/to/godot")
project = Path(__file__).resolve().parents[1]
logs = Path(tempfile.mkdtemp(prefix="replay-door-"))
print(f"Peer logs: {logs}", flush=True)
with socket.socket(type=socket.SOCK_DGRAM) as sock:
    sock.bind(("127.0.0.1", 0))
    port = str(sock.getsockname()[1])

peers = {}
try:
    with ExitStack() as files:
        for role in ("host", "client", "observer"):
            output = files.enter_context((logs / f"{role}.log").open("w"))
            env = dict(
                os.environ,
                REPLAY_STARTER_ROLE=role,
                REPLAY_STARTER_PORT=port,
                REPLAY_DOOR_BARRIER=str(logs),
            )
            peers[role] = subprocess.Popen(
                [
                    args.godot,
                    "--headless",
                    "--audio-driver",
                    "Dummy",
                    "--max-fps",
                    "60",
                    "--path",
                    str(project),
                    "--script",
                    "res://dev/check_door.gd",
                ],
                stdout=output,
                stderr=subprocess.STDOUT,
                env=env,
            )
            if role == "host":
                until = time.monotonic() + 15
                while (
                    not (logs / "host-ready").exists()
                    and time.monotonic() < until
                    and peers[role].poll() is None
                ):
                    time.sleep(0.05)
        deadline = time.monotonic() + 40
        waiting = peers.copy()
        while waiting and time.monotonic() < deadline:
            for role, process in list(waiting.items()):
                if process.poll() is None:
                    continue
                result = (logs / f"{role}.log").read_text(errors="replace")
                if (
                    process.returncode
                    or f"DOOR_OK {role} " not in result
                    or any(
                        word in result
                        for word in ("SCRIPT ERROR", "ERROR:", "REPLAY_STARTER_ERROR")
                    )
                ):
                    raise SystemExit(
                        f"{role} failed. See {logs / (role + '.log')}\n{result[-1500:]}"
                    )
                del waiting[role]
            time.sleep(0.05)
        if waiting:
            raise SystemExit(f"Timed out waiting for {', '.join(waiting)}. See {logs}")
        winners = {(logs / f"{role}-settled").read_text() for role in peers}
        if len(winners) != 1 or not winners <= {"1", "2"}:
            raise SystemExit(f"Peer winners differ: {winners}")
        print(f"REPLAY_LOCKED_DOOR_OK opener={winners.pop()}")
finally:
    for p in peers.values():
        if p.poll() is None:
            p.terminate()
    for p in peers.values():
        try:
            p.wait(timeout=3)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
