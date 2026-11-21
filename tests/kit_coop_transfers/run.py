"""Drive a released seat through a fresh process with the same connection token."""

import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import time

work = Path(sys.argv[1])
barrier = work / "barrier"
with socket.socket(type=socket.SOCK_DGRAM) as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
procs = {}


def launch(role, seat=""):
    player = "a" if role == "back" else role
    env = dict(
        os.environ,
        ROLE=role,
        TRANSFER_BARRIER=str(barrier),
        OLD_SEAT=seat,
        CAVE_PORT=str(port),
        CAVE_NAME=player,
        CAVE_TOKEN="transfer-" + player,
        CAVE_LATENCY="90",
        CAVE_SAVE=str(work / "save"),
    )
    with (work / f"{role}.log").open("w") as output:
        procs[role] = subprocess.Popen(
            [
                env["GODOT"],
                "--headless",
                "--path",
                str(work / "project"),
                "--script",
                "res://drive.gd",
            ],
            stdout=output,
            stderr=subprocess.STDOUT,
            env=env,
        )


def finish(role):
    rc = procs[role].wait(timeout=55)
    log = (work / f"{role}.log").read_text()
    if (
        rc
        or f"TRANSFER_OK {role} frames=" not in log
        or "SCRIPT ERROR" in log
        or "ERROR:" in log
    ):
        raise RuntimeError(f"{role} failed\n{log[-3500:]}")
    return log


try:
    launch("host")
    for _ in range(200):
        if (barrier / "listening").exists():
            break
        if procs["host"].poll() is not None:
            finish("host")
        time.sleep(0.05)
    else:
        raise RuntimeError("host did not listen")
    launch("a")
    launch("b")
    a = finish("a")
    launch("back", re.search(r"TRANSFER_SEAT (\d+)", a)[1])
    back = finish("back")
    b = finish("b")
    host = finish("host")
    verdicts = re.findall(r"CAVE_BUY_RESULT state=(\w+) reason=(\w+)", a + "\n" + b)
    assert sorted(verdicts) == [("Accepted", "None"), ("Rejected", "Predicate")], verdicts
    # Two distinct requests per peer per transfer or rescue. Only one can win each race.
    for cmd in ("chest_take", "spelunker_revive", "chest_buy"):
        gen = (work / "project/scripts/odin_godot_scripts.gen.odin").read_text()
        constant = cmd.replace("_", "_CMD_", 1).upper()
        value = int(
            re.search(constant + r" :: knet.Cmd_Id\((0x[0-9a-f]+)\)", gen)[1], 16
        )
        receipts = re.findall(
            r"CAVE_EXEC ok=(true|false) reason=\w+ entity=\d+ cmd="
            + str(value)
            + r" by=\d+ seq=[1-9]\d*\b",
            host,
        )
        assert receipts.count("true") == 1 and receipts.count("false") == (1 if cmd == "chest_buy" else 4), (
            cmd,
            receipts,
        )
        if cmd == "chest_buy":
            continue
        assert re.search(
            r"CAVE_REJECT reason=Predicate entity=\d+ cmd=" + str(value) + r"\b", back
        ), back
    print("KIT_COOP_TRANSFERS_OK")
finally:
    for p in procs.values():
        if p.poll() is None:
            p.terminate()
    for p in procs.values():
        try:
            p.wait(timeout=3)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
