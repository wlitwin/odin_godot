"""Run two dedicated matches through independent, identically configured UDP proxies."""

import hashlib
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import time
import threading
from report import summarize
from traffic import in_play_traffic

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(sys.argv[1]).resolve()
EXT = sys.argv[2]
PROXY = ROOT / "tests/replay_network_faults/proxy.py"


def udp_port():
    with socket.socket(type=socket.SOCK_DGRAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def wait_for(path, marker, child, seconds=20):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if path.exists() and marker in path.read_text(errors="replace"):
            return
        if child.poll() is not None:
            break
        time.sleep(0.05)
    raise RuntimeError(f"{path}: did not see {marker!r} before exit/timeout")


def monitor_peers(actors, observations, stopped):
    """Sample resident memory from launch through exit, including initial seating."""
    while not stopped.wait(0.25):
        current = actors.copy()
        if not current:
            continue
        listing = subprocess.run(
            [
                "ps",
                "-o",
                "pid=,rss=",
                "-p",
                ",".join(str(p.pid) for p in current.values()),
            ],
            text=True,
            capture_output=True,
        )
        rss = {
            int(row.split()[0]): int(row.split()[1]) * 1024
            for row in listing.stdout.splitlines()
            if len(row.split()) == 2
        }
        now = time.monotonic()
        for name, process in current.items():
            if process.pid in rss:
                observations.append((name, now, rss[process.pid]))


def play(project, kit, course):
    case = OUT / (project + "-" + course)
    case.mkdir()
    port = udp_port()
    prefix = "QD_" if kit else "RQ_"
    binary = OUT / project / "bin" / ("libodinscripts." + EXT)
    game = [
        os.environ["GODOT"],
        "--headless",
        "--max-fps",
        "60",
        "--path",
        str(OUT / project),
    ]
    children = []

    def launch(command, name, env):
        with (case / (name + ".log")).open("w") as stream:
            p = subprocess.Popen(
                command, stdout=stream, stderr=subprocess.STDOUT, env=env
            )
        children.append(p)
        return p

    def start_game(name, role, bot, link):
        settings = dict(
            ROLE=role,
            PORT=str(link),
            BOT=bot,
            PEERS="2",
            NAME=name,
            TOKEN=name,
            NOLOB="1",
            CAPTURE="1",
            COURSE=course,
        )
        env = {k: v for k, v in os.environ.items() if not k.startswith(("QD_", "RQ_"))}
        env["ODIN_SCRIPTS_DLL"] = str(binary)
        env.update({prefix + k: v for k, v in settings.items()})
        # Use process frame limits for a normal engine shutdown. The authority outlives both clients.
        return launch(
            game
            + [
                "--quit-after",
                "2500"
                if name == "authority"
                else ("2050" if name == "watcher" else "1800"),
            ],
            name,
            env,
        )

    proxies = []
    actors, launched, seated = {}, {}, {}
    observations = []
    stopped = threading.Event()
    monitor = threading.Thread(
        target=monitor_peers, args=(actors, observations, stopped), daemon=True
    )
    monitor.start()
    try:
        launched["authority"] = time.monotonic()
        host = actors["authority"] = start_game(
            "authority", "serve" if kit else "server", "", port
        )
        wait_for(
            case / "authority.log",
            "QD_SERVING" if kit else "REPLAY_QUICKDRAW_READY",
            host,
        )
        for role, bot, delay, seed in [
            ("watcher", "strafer", 20, 771),
            ("shooter", "deadeye", 65, 882),
        ]:
            folder = case / (role + "-link")
            cfg = dict(
                latency_ms=delay,
                jitter_ms=6,
                loss=0.01,
                duplicate=0,
                bytes_per_second=0,
                rate_burst_bytes=65536,
                queue_packets=1024,
                queue_bytes=4194304,
            )
            config = case / (role + "-link.json")
            config.write_text(json.dumps(cfg) + "\n")
            proxy = launch(
                [
                    sys.executable,
                    str(PROXY),
                    "--listen",
                    "0",
                    "--host",
                    str(port),
                    "--config",
                    str(config),
                    "--out",
                    str(folder),
                    "--seed",
                    str(seed),
                ],
                role + "-proxy",
                os.environ.copy(),
            )
            proxies.append(proxy)
            wait_for(folder / "ready.json", "listen", proxy)
            launched[role] = time.monotonic()
            peer = actors[role] = start_game(
                role,
                "join" if kit else "client",
                bot,
                json.loads((folder / "ready.json").read_text())["listen"],
            )
            wait_for(case / (role + ".log"), "QD_SEATED" if kit else "RQ_SEATED", peer)
            seated[role] = time.monotonic()
        for child in children:
            if child not in proxies and child.wait(timeout=65):
                raise RuntimeError(f"match process failed in {case}")
    finally:
        stopped.set()
        monitor.join(timeout=2)
        for child in children:
            if child.poll() is None:
                child.send_signal(signal.SIGTERM)
        for child in children:
            try:
                child.wait(timeout=4)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
    for role in ("authority", "shooter", "watcher"):
        log = (case / (role + ".log")).read_text(errors="replace")
        if any(
            marker in log
            for marker in ("SCRIPT ERROR", "ERROR:", "instances were leaked")
        ):
            raise RuntimeError(f"{role} reported an engine error; see {case}")
    report = summarize(
        *(case / (n + ".log") for n in ("authority", "shooter", "watcher"))
    )
    report["binary_sha256"] = hashlib.sha256(binary.read_bytes()).hexdigest()
    report["memory"] = {}
    for name in actors:
        rows = [(t, size) for actor, t, size in observations if actor == name]
        if not rows:
            raise RuntimeError(f"no RSS samples for {name}")
        before = [size for t, size in rows if name in seated and t <= seated[name]]
        report["memory"][name] = dict(
            samples=len(rows),
            peak_rss_bytes=max(v for _, v in rows),
            peak_through_seating_bytes=max(before, default=None),
            launch_to_seated_ms=round((seated[name] - launched[name]) * 1000)
            if name in seated
            else None,
        )
    report["links"] = {}
    for name in ("watcher", "shooter"):
        folder = case / (name + "-link")
        stats = json.loads((folder / "receipt.json").read_text())
        if sum(d["loss_dropped_packets"] for d in stats["directions"].values()) == 0:
            raise RuntimeError(f"{name}: no raw packet loss observed")
        stats["delivered_payload_Bps_seconds_10_to_20"] = in_play_traffic(
            folder / "packets.jsonl"
        )
        report["links"][name] = stats
    (case / "shots.json").write_text(json.dumps(report, indent=2) + "\n")
    if (
        report["decisions"] < 5
        or report["complete"] < 4
        or report["reasons"].get("hit", 0) < 1
    ):
        raise RuntimeError(
            f"insufficient joined shots in {case}: {report['reasons']} complete={report['complete']}"
        )
    explained = {
        row["reason"]
        for row in report["shots"]
        if row["input"]
        and row["judged_targets"]
        and row["feedback"]["shooter"]
        and row["feedback"]["watcher"]
    }
    required = {"hit", "blocked_by_cover"} if course == "cover" else {"hit"}
    if not required.issubset(explained):
        raise RuntimeError(
            f"{case} lacks a fully attributed shot for {required - explained}"
        )
    print(
        project, course, report["reasons"], "complete", report["complete"], flush=True
    )


for course in ("open", "cover"):
    for project in ("quickdraw", "replay_quickdraw"):
        play(project, project == "quickdraw", course)
print("QUICKDRAW_CAPTURE_OK")
