"""Verify the shipped starter's launch settings and setup failure reporting.

An intact copy of the starter runs one host/join pair configured through
environment variables and one configured through arguments after `--`, the
form the editor's Customize Run Instances dialog passes. Both pairs must reach
the same shared state. Refused roles (an unknown word, and `client`, which is
not one of the starter's roles) and ports must appear in the status label and
Output. A copy with a removed model callback must show that setup failure in
its status label.
"""
from pathlib import Path
import os
import re
import shutil
import socket
import subprocess
import tempfile
import time

root = Path(__file__).resolve().parents[2]
work = Path(tempfile.mkdtemp(prefix="replay-setup-ui-")).resolve()
env = {key: value for key, value in os.environ.items()
       if key not in ("ODIN_GODOT_ROOT", "ODIN_SCRIPTS_DLL")
       and not key.startswith(("BOX3D_", "REPLAY_STARTER_", "REPLAY_SETUP_"))}
godot = env.get("GODOT", "/Applications/Godot.app/Contents/MacOS/Godot")
ERRORS = ("SCRIPT ERROR:", "\nERROR:", "ODIN_SCRIPT_PANIC", "ODIN_GODOT_CRASH", "leaked at exit")
print("Replay setup UI evidence:", work, flush=True)


def project(name):
    path = work / name
    shutil.copytree(root / "build/template/replay", path,
                    ignore=shutil.ignore_patterns("*.gen.odin", "*.uid", "bin", ".godot"))
    shutil.copyfile(root / "examples/survivors/odin_godot.gdextension", path / "odin_godot.gdextension")
    for driver in ("driver.gd", "launch.gd"):
        shutil.copyfile(Path(__file__).parent / driver, path / driver)
    return path


def checked(name, result, output, marker):
    if result or (marker and marker not in output) or any(error in output for error in ERRORS):
        print(output[-5000:])
        raise RuntimeError(f"{name} failed ({result}); {work}")
    print(name, "PASS", flush=True)
    return output


def run(name, command, extra=None, marker=None):
    log = work / (name.replace(" ", "-") + ".log")
    with log.open("w") as stream:
        result = subprocess.run(command, env=env | (extra or {}), stdout=stream,
                                stderr=subprocess.STDOUT, timeout=120)
    return checked(name, result.returncode, log.read_text(errors="replace"), marker)


def play(path, arguments):
    """Command line for launch.gd; `arguments` go after `--` like Launch Arguments."""
    command = [godot, "--headless", "--audio-driver", "Dummy", "--max-fps", "60",
               "--path", str(path), "--script", "launch.gd"]
    return command + (["--", *arguments] if arguments else [])


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def pair(name, path, peers):
    """Start the host, wait until it serves, start the joining peer, return both states."""
    directory = work / name.replace(" ", "-")
    directory.mkdir()
    processes, logs, streams = {}, {}, []
    try:
        for peer in ("host", "join"):
            extra, arguments = peers[peer]
            logs[peer] = directory.with_name(f"{directory.name}-{peer}.log")
            streams.append(logs[peer].open("w"))
            processes[peer] = subprocess.Popen(
                play(path, arguments), env=env | extra | {"REPLAY_SETUP_CASE": peer, "REPLAY_SETUP_DIR": str(directory)},
                stdout=streams[-1], stderr=subprocess.STDOUT)
            deadline = time.monotonic() + 30
            while peer == "host" and "REPLAY_SETUP_HOST_READY" not in logs[peer].read_text(errors="replace"):
                if processes[peer].poll() is not None or time.monotonic() > deadline:
                    break
                time.sleep(0.1)
        states = {}
        for peer, process in processes.items():
            result = process.wait(timeout=60)
            output = checked(f"{name} {peer}", result, logs[peer].read_text(errors="replace"), "REPLAY_SETUP_PEER")
            states[peer] = re.search(r"REPLAY_SETUP_PEER (.*)", output).group(1)
        return states
    finally:
        for process in processes.values():
            if process.poll() is None:
                process.kill()
                process.wait()
        for stream in streams:
            stream.close()


intact = project("intact")
broken = project("broken")
game = broken / "shared/game/game.odin"
text = game.read_text()
assert "control_valid = control_valid," in text
game.write_text(text.replace("control_valid = control_valid,", "control_valid = nil,"))
for path in (intact, broken):
    run(f"{path.name} build", ["bash", str(root / "build/build_scripts.sh"), str(path)], marker="Built:")
    run(f"{path.name} import", [godot, "--headless", "--editor", "--path", str(path), "--quit-after", "60"])

run("setup failure", [godot, "--headless", "--path", str(broken), "--script", "driver.gd"],
    {"REPLAY_STARTER_ROLE": "solo"}, "REPLAY_SETUP_UI_OK")

for name, extra, arguments, problem in (
    ("unknown role argument", {}, ["--role=hots"],
     'role "hots" is not solo, host, join or watch (REPLAY_STARTER_ROLE or --role)'),
    ("unknown role environment", {"REPLAY_STARTER_ROLE": "hots"}, [],
     'role "hots" is not solo, host, join or watch (REPLAY_STARTER_ROLE or --role)'),
    ("client role argument", {}, ["--role=client"],
     'role "client" is not solo, host, join or watch (REPLAY_STARTER_ROLE or --role)'),
    ("port argument", {}, ["--role=host", "--port=70000"],
     'port "70000" is not a number from 1 to 65535 (REPLAY_STARTER_PORT or --port)'),
):
    output = run(name, play(intact, arguments), extra | {"REPLAY_SETUP_CASE": "rejected"})
    for expected in (f"REPLAY_STARTER_ERROR {problem}\n", f"REPLAY_SETUP_STATUS Cannot start: {problem}.\n"):
        if expected not in output:
            print(output[-5000:])
            raise RuntimeError(f"{name}: missing {expected!r}; {work}")

environment_port, argument_port = free_port(), free_port()
by_environment = pair("environment pair", intact, {
    "host": ({"REPLAY_STARTER_ROLE": "host", "REPLAY_STARTER_PORT": str(environment_port)}, []),
    "join": ({"REPLAY_STARTER_ROLE": "join", "REPLAY_STARTER_PORT": str(environment_port)}, []),
})
by_arguments = pair("argument pair", intact, {
    "host": ({}, ["--role=host", f"--port={argument_port}"]),
    "join": ({}, ["--role=join", f"--port={argument_port}", "--address=127.0.0.1"]),
})
expected = {"host": "seat=1 coin=0 bag1=0 bag2=1", "join": "seat=2 coin=0 bag1=0 bag2=1"}
if by_environment != expected or by_arguments != by_environment:
    raise RuntimeError(f"pair states differ: environment {by_environment}, arguments {by_arguments}; {work}")
print("pairs agree:", by_arguments, flush=True)
print("REPLAY_SETUP_GODOT_OK", work)
