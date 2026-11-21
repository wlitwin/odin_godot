"""Prepare, test and measure independent conversions of an ordinary Godot/Odin shop."""

import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import difflib
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import stat
import sys
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
TRIAL_VERSION = 1
PROXY = ROOT / "tests/replay_network_faults/proxy.py"


def now():
    return datetime.now(timezone.utc).isoformat()


def save(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def load(path):
    return json.loads(path.read_text())


def sources(project):
    result = {}
    for folder, dirs, files in os.walk(project):
        base = Path(folder)
        dirs[:] = [
            d
            for d in dirs
            if not d.startswith(".")
            and d not in {"bin", "out"}
            and (base / d).relative_to(project).parts[:2]
            not in {("addons", "odin_godot"), ("addons", "replay_authoring")}
        ]
        for filename in files:
            p = base / filename
            if (
                filename.endswith((".uid", ".import", ".gen.odin"))
                or filename == "odin_godot_web_wasm32.odin"
            ):
                continue
            if p.is_symlink():
                data = os.readlink(p).encode()
            elif p.is_file():
                data = p.read_bytes()
            else:
                continue
            try:
                lines = None if b"\x00" in data else data.decode().splitlines()
            except UnicodeDecodeError:
                lines = None
            result[p.relative_to(project).as_posix()] = dict(
                sha256=hashlib.sha256(data).hexdigest(), lines=lines
            )
    return result


def source_id(project):
    hashes = {k: v["sha256"] for k, v in sources(project).items()}
    return hashlib.sha256(json.dumps(hashes, sort_keys=True).encode()).hexdigest()


def install_tree(source, destination):
    shutil.copytree(source, destination, dirs_exist_ok=True)
    # An immutable SDK (such as a Nix output) is a valid installation source.
    # Godot writes import sidecars next to assets in the local working copy.
    for folder, _, files in os.walk(source):
        local = destination / Path(folder).relative_to(source)
        for path in [local, *(local / f for f in files)]:
            path.chmod(path.stat().st_mode | stat.S_IWUSR)


def start(args, project, meta):
    if project.is_relative_to(HERE / "solo"):
        raise ValueError("destination is inside the solo template")
    if args.sdk:
        sdk = args.sdk.resolve(strict=True)
        if not (sdk / "build/build_scripts.sh").is_file() or project.is_relative_to(
            sdk
        ):
            raise ValueError("use an installed addon directory outside the new project")
    project.mkdir(parents=True, exist_ok=False)
    install_tree(HERE / "solo", project)
    shutil.copyfile(
        ROOT / "build/template/replay/effects/pickup.wav", project / "purchase.wav"
    )
    if args.sdk:
        install_tree(args.sdk.resolve(strict=True), project / "addons/odin_godot")
    else:
        shutil.copyfile(
            ROOT / "examples/survivors/odin_godot.gdextension",
            project / "odin_godot.gdextension",
        )
    meta.mkdir()
    save(meta / "baseline.json", sources(project))
    save(
        meta / "session.json",
        dict(
            trial_version=TRIAL_VERSION,
            framework=args.framework,
            participant=args.participant,
            created=now(),
            baseline_passed=False,
            started=None,
            reference=False,
        ),
    )
    save(
        meta / "observations.json",
        dict(
            active_minutes=None,
            rewritten_gameplay_rules=None,
            networking_concepts_learned=None,
            maintainer_help=None,
            defects_encountered=None,
            explanation_of_losing_request=None,
        ),
    )
    print("Prepared playable solo shop:", project)


def changed(project, meta):
    old = load(meta / "baseline.json")
    new = sources(project)
    delta = []
    for name in sorted(old.keys() | new.keys()):
        a = old.get(name, {})
        b = new.get(name, {})
        if a.get("sha256") == b.get("sha256"):
            continue
        added = removed = 0
        ops = difflib.SequenceMatcher(
            None, a.get("lines") or [], b.get("lines") or [], autojunk=False
        ).get_opcodes()
        for kind, lo, hi, start, end in ops:
            if kind != "equal":
                added += end - start
                removed += hi - lo
        area = (
            "purchase rule"
            if name == "shared/shop/rule.odin"
            else "simulation adapter"
            if name.startswith("shared/sim/")
            else "game scripts"
            if name.endswith(".odin")
            else "scene, input or project"
        )
        delta.append(
            dict(
                file=name,
                area=area,
                kind="add" if not a else "delete" if not b else "edit",
                added_lines=added,
                removed_lines=removed,
            )
        )
    return delta


def build(project, work):
    sdk = project / "addons/odin_godot"
    root = sdk if sdk.is_dir() else ROOT
    env = dict(os.environ, ODIN_GODOT_ROOT=str(root))
    env.pop("ODIN_SCRIPTS_DLL", None)
    if sdk.is_dir():
        env["SKIP_CORE"] = "1"
    with (work / "build.log").open("w") as log:
        for script in ("build_scripts.sh", "import_project.sh"):
            subprocess.run(
                ["bash", str(root / "build" / script), str(project)],
                check=True,
                env=env,
                stdout=log,
                stderr=subprocess.STDOUT,
                timeout=180,
            )
    return env


@contextmanager
def delayed_link(folder, host_port, enabled):
    if not enabled:
        yield host_port
        return
    link = folder / "link"
    link.mkdir()
    config = link / "config.json"
    save(
        config,
        dict(
            latency_ms=100,
            jitter_ms=0,
            loss=0,
            duplicate=0,
            bytes_per_second=0,
            rate_burst_bytes=65536,
            queue_packets=1024,
            queue_bytes=4194304,
        ),
    )
    with (link / "proxy.log").open("w") as log:
        proc = subprocess.Popen(
            [
                sys.executable,
                str(PROXY),
                "--listen",
                "0",
                "--host",
                str(host_port),
                "--out",
                str(link),
                "--config",
                str(config),
                "--seed",
                "97",
            ],
            stdout=log,
            stderr=subprocess.STDOUT,
        )
    try:
        deadline = time.monotonic() + 8
        while not (link / "ready.json").exists():
            if proc.poll() is not None or time.monotonic() > deadline:
                raise RuntimeError(f"proxy startup failed: {link}")
            time.sleep(0.025)
        yield load(link / "ready.json")["listen"]
    finally:
        if proc.poll() is None:
            proc.terminate()
        try:
            proc.wait(timeout=4)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
    stats = load(link / "receipt.json")
    for direction in ("up", "down"):
        observed = stats["directions"][direction]
        if not observed["forwarded_packets"] or observed["delay_p50_ms"] < 99:
            raise ValueError(f"{link}: missing delayed {direction} traffic")


def run_case(project, work, scenario, env):
    folder = work / scenario
    folder.mkdir()
    with socket.socket(type=socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with delayed_link(folder, port, scenario != "solo") as client_port:
        return run_peers(project, folder, scenario, env, port, client_port)


def assess_scenario(scenario, reports):
    roles = {"solo"} if scenario == "solo" else {"host", "client"}
    if {row["role"] for row in reports} != roles or len(reports) != len(roles):
        raise ValueError(f"{scenario}: missing or duplicate role")
    for row in reports:
        if row["scenario"] != scenario or row["error"] or row["frames"] <= 0:
            raise ValueError(f"{scenario}: incomplete {row['role']} observation")
        if row["partial_frames"] or row["sound_starts"] != 1 or not row["audible_pcm"]:
            raise ValueError(
                f"{scenario}: partial purchase or incorrect audible feedback on {row['role']}"
            )
        stock, cash1, bag1, cash2, bag2 = row["final"]
        if (
            stock != 0
            or min(row["final"]) < 0
            or bag1 + bag2 != 1
            or cash1 + bag1 != 1
            or cash2 + bag2 != int(scenario != "solo")
            or (scenario == "guest" and bag2 != 1)
        ):
            raise ValueError(f"{scenario}: incorrect terminal stock, wallet or buyer")
    if len({tuple(row["final"]) for row in reports}) != 1:
        raise ValueError(f"{scenario}: peers disagree on the winning buyer")


def run_peers(project, folder, scenario, env, port, client_port):
    roles = ["solo"] if scenario == "solo" else ["host", "client"]
    children = {}
    try:
        for role in roles:
            log = folder / (role + ".log")
            with log.open("w") as stream:
                cfg = dict(
                    {k: v for k, v in env.items() if not k.startswith("SHOP_")},
                    SHOP_ROLE=role,
                    SHOP_PORT=str(client_port if role == "client" else port),
                    SHOP_LATENCY="0",
                    SHOP_CASE=scenario,
                    SHOP_BARRIER=str(folder),
                )
                children[role] = subprocess.Popen(
                    [
                        cfg["GODOT"],
                        "--headless",
                        "--audio-driver",
                        "Dummy",
                        "--max-fps",
                        "60",
                        "--path",
                        str(project),
                        "--script",
                        str(HERE / "driver.gd"),
                    ],
                    env=cfg,
                    stdout=stream,
                    stderr=subprocess.STDOUT,
                )
            if role == "host":
                deadline = time.monotonic() + 10
                while (
                    not (folder / "host-ready").exists()
                    and time.monotonic() < deadline
                    and children[role].poll() is None
                ):
                    time.sleep(0.03)
        for role, child in children.items():
            rc = child.wait(timeout=30)
            log = (folder / (role + ".log")).read_text(errors="replace")
            if rc or any(
                x in log for x in ("ERROR:", "SCRIPT ERROR", "instances were leaked")
            ):
                raise ValueError(f"{scenario}/{role} failed; see {folder}/{role}.log")
        reports = [load(folder / (role + ".json")) for role in roles]
        assess_scenario(scenario, reports)
        return reports
    finally:
        for child in children.values():
            if child.poll() is None:
                child.terminate()
        for child in children.values():
            try:
                child.wait(timeout=3)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()


def report(project):
    meta = project / ".trial"
    session = load(meta / "session.json")
    if session.get("trial_version") != TRIAL_VERSION:
        raise ValueError("incompatible trial baseline")
    trials = []
    for run in sorted((meta / "checks").glob("*/result.json")):
        record = load(run)
        # Keep completed peer observations even if a different process failed.
        record["cases"] = {}
        record["links"] = {}
        for receipt in sorted(run.parent.glob("*/link/receipt.json")):
            info = load(receipt)
            record["links"][receipt.parent.parent.name] = {
                d: {
                    "packets": row["forwarded_packets"],
                    "delay_p50_ms": row["delay_p50_ms"],
                }
                for d, row in info["directions"].items()
            }
        for peer in sorted(run.parent.glob("*/*.json")):
            record["cases"].setdefault(peer.parent.name, []).append(load(peer))
        trials.append(record)
    changes = changed(project, meta)
    result = dict(
        session=session,
        current_source=source_id(project),
        files_changed=len(changes),
        changes=changes,
        rule_edited=any(r["file"] == "shared/shop/rule.odin" for r in changes),
        checks=sorted(trials, key=lambda x: x["started"]),
        human_observations=load(meta / "observations.json"),
    )
    if session["started"] and "first_pass" in session:
        result["elapsed_to_first_pair_check_seconds"] = (
            datetime.fromisoformat(session["first_pass"])
            - datetime.fromisoformat(session["started"])
        ).total_seconds()
    save(meta / "result.json", result)
    return result


def compare(left, right, out):
    projects = [left.resolve(), right.resolve()]
    reports = [report(p) for p in projects]
    sessions = [r["session"] for r in reports]
    if {s["framework"] for s in sessions} != {"kit", "replay"} or any(
        not s["started"] for s in sessions
    ):
        raise ValueError("compare requires a started Kit arm and Replay arm")
    if (
        sessions[0]["reference"] != sessions[1]["reference"]
        or sessions[0]["participant"] != sessions[1]["participant"]
    ):
        raise ValueError("both arms must belong to the same participant and study mode")
    if not sessions[0]["reference"] and not sessions[0]["participant"]:
        raise ValueError("use the same anonymous participant ID for both human arms")
    baselines = [
        {k: v["sha256"] for k, v in load(p / ".trial/baseline.json").items()}
        for p in projects
    ]
    if baselines[0] != baselines[1]:
        raise ValueError("the two solo baselines differ")
    arms = {}
    checker_ids = set()
    for r in reports:
        attempts = [c for c in r["checks"] if c["converted"]]
        if attempts:
            checker_ids.add(attempts[-1]["checker_sha256"])
        samples = [
            peer
            for c in attempts
            for case, peers in c["cases"].items()
            if case in ("guest", "race")
            for peer in peers
        ]
        arms[r["session"]["framework"]] = dict(
            changes=r["changes"],
            files_changed=r["files_changed"],
            rule_edited=r["rule_edited"],
            attempts=len(attempts),
            passed=bool(
                attempts
                and attempts[-1]["passed"]
                and attempts[-1].get("source") == r["current_source"]
            ),
            source_sha256=r["current_source"],
            last_check_links=attempts[-1].get("links") if attempts else None,
            last_check_engine=attempts[-1].get("engine") if attempts else None,
            last_check_binaries=attempts[-1].get("script_binaries")
            if attempts
            else None,
            last_check_cases=attempts[-1].get("cases") if attempts else None,
            failed_attempts=sum(not c["passed"] for c in attempts),
            observed_peer_runs=len(samples),
            partial_frames=sum(p["partial_frames"] for p in samples),
            duplicate_sound_starts=sum(max(0, p["sound_starts"] - 1) for p in samples),
            race_winner_histories=[
                p["visible_winners"]
                for p in samples
                if p["scenario"] == "race" and p["role"] == "client"
            ],
            wall_seconds_to_first_passing_check=r.get(
                "elapsed_to_first_pair_check_seconds"
            ),
            human_observations=r["human_observations"],
        )
    if len(checker_ids) > 1:
        raise ValueError("the two arms used different acceptance drivers")
    result = dict(
        trial_version=TRIAL_VERSION,
        checker_sha256=next(iter(checker_ids), None),
        mode="automated reference"
        if sessions[0]["reference"]
        else "independent participant",
        participant=sessions[0]["participant"],
        baseline_hashes=baselines,
        order=[s["framework"] for s in sorted(sessions, key=lambda s: s["started"])],
        arms=arms,
    )
    save(out, result)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="operation", required=True)
    p = sub.add_parser("start")
    p.add_argument("framework", choices=["kit", "replay"])
    p.add_argument("project", type=Path)
    p.add_argument("--participant", default=None)
    p.add_argument("--sdk", type=Path)
    p = sub.add_parser("begin")
    p.add_argument("project", type=Path)
    p.add_argument("--reference", action="store_true")
    p = sub.add_parser("check")
    p.add_argument("project", type=Path)
    p = sub.add_parser("report")
    p.add_argument("project", type=Path)
    p = sub.add_parser("compare")
    p.add_argument("left", type=Path)
    p.add_argument("right", type=Path)
    p.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    if args.operation == "compare":
        compare(args.left, args.right, args.out)
        print(args.out)
        return
    project = args.project.resolve()
    meta = project / ".trial"
    if args.operation == "start":
        start(args, project, meta)
        return
    session = load(meta / "session.json")
    if args.operation == "begin":
        if (
            session["started"]
            or not session["baseline_passed"]
            or changed(project, meta)
        ):
            parser.error(
                "begin requires the checked, unmodified solo project and a fresh conversion"
            )
        session.update(started=now(), reference=args.reference)
        if args.reference:
            install_tree(HERE / "reference" / session["framework"], project)
        save(meta / "session.json", session)
        return
    if args.operation == "check":
        parent = meta / "checks"
        parent.mkdir(exist_ok=True)
        work = Path(tempfile.mkdtemp(prefix="check-", dir=parent))
        outcome = dict(
            started=now(), converted=bool(session["started"]), passed=False, cases={}
        )
        try:
            outcome["source"] = source_id(project)
            checker = hashlib.sha256()
            for script in (Path(__file__), HERE / "driver.gd", PROXY):
                checker.update(hashlib.sha256(script.read_bytes()).digest())
            outcome["checker_sha256"] = checker.hexdigest()
            env = build(project, work)
            outcome["engine"] = subprocess.check_output(
                [env["GODOT"], "--version"], text=True
            ).strip()
            libs = [
                p
                for p in (project / "bin").iterdir()
                if p.is_file()
                and p.name
                in {
                    "libodinscripts.dylib",
                    "libodinscripts.so",
                    "odinscripts.dll",
                    "libodinscripts.dll",
                }
            ]
            outcome["script_binaries"] = {
                p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in libs
            }
            for scenario in (
                ["solo", "guest", "race"] if outcome["converted"] else ["solo"]
            ):
                outcome["cases"][scenario] = run_case(project, work, scenario, env)
            if outcome["source"] != source_id(project):
                raise ValueError("authored sources changed during this check")
            outcome["passed"] = True
            if not outcome["converted"] and not changed(project, meta):
                session["baseline_passed"] = True
            if outcome["converted"] and "first_pass" not in session:
                session["first_pass"] = now()
            save(meta / "session.json", session)
        except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
            outcome["error"] = str(error)
            raise
        finally:
            outcome["ended"] = now()
            save(work / "result.json", outcome)
            print("Check artifacts:", work, flush=True)
        return
    report(project)
    print(meta / "result.json")


if __name__ == "__main__":
    main()
