"""Verify the shipped starter's launch settings and setup failure reporting.

An intact copy of the starter runs one host/join pair configured through
environment variables and one configured through arguments after `--`, the
form the editor's Customize Run Instances dialog passes. A third pair takes
its role and port from the Session group saved in the scene: the host has no
launch settings at all, and the joining peer's `--role` and `--port` win over
its scene's Host role and wrong port. All pairs must reach the same shared
state. The Session group must list Role, Port and Address with their initial
values, stored under the property names a Kit game's Session group uses
(`session_role`, `session_port`, `session_address`). Refused roles (an unknown
word, and `client`, which is not a role word) and ports, from launch settings or from the scene, must
appear in the status label and Output. A copy with a removed model callback
must show that setup failure in its status label.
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


def scene_with(path, name, rows):
    """Save a copy of main.tscn whose root sets `rows` of the Session group."""
    text = (path / "main.tscn").read_text()
    anchor = 'pickup_sound = ExtResource("sound")\n'
    assert text.count(anchor) == 1
    (path / name).write_text(text.replace(anchor, anchor + "".join(f"{k} = {v}\n" for k, v in rows.items())))
    return "res://" + name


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
# The build generates model() from the package unless the package writes its own;
# this one leaves control validation out of the generated callback table.
assert text.startswith("//gd:replay_model\n") and "\nmodel :: proc" not in text
game.write_text(text + "\nmodel :: proc() -> Model {\n    m := model_callbacks()\n    m.control_valid = nil\n    return m\n}\n")
for path in (intact, broken):
    run(f"{path.name} build", ["bash", str(root / "build/build_scripts.sh"), str(path)], marker="Built:")
    run(f"{path.name} import", [godot, "--headless", "--editor", "--path", str(path), "--quit-after", "60"])

run("setup failure", [godot, "--headless", "--path", str(broken), "--script", "driver.gd"],
    {"REPLAY_STARTER_ROLE": "solo"}, "REPLAY_SETUP_UI_OK")

output = run("inspector rows", play(intact, []), {"REPLAY_SETUP_CASE": "inspector"})
for expected in ("REPLAY_SETUP_SESSION prefix=session_ first=session_role\n",
                 "REPLAY_SETUP_ROW session_role|Lobby,Solo,Host,Join,Watch,Serve|1\n",
                 "REPLAY_SETUP_ROW session_port|0,65535|49480\n", "REPLAY_SETUP_ROW session_address||127.0.0.1\n"):
    if expected not in output:
        print(output[-5000:])
        raise RuntimeError(f"inspector rows: missing {expected!r}; {work}")

for name, extra, arguments, problem in (
    ("unknown role argument", {}, ["--role=hots"],
     'role "hots" is not solo, host, join, watch or serve (REPLAY_STARTER_ROLE or --role)'),
    ("unknown role environment", {"REPLAY_STARTER_ROLE": "hots"}, [],
     'role "hots" is not solo, host, join, watch or serve (REPLAY_STARTER_ROLE or --role)'),
    ("client role argument", {}, ["--role=client"],
     'role "client" is not solo, host, join, watch or serve (REPLAY_STARTER_ROLE or --role)'),
    ("port argument", {}, ["--role=host", "--port=70000"],
     'port "70000" is not a number from 1 to 65535 (REPLAY_STARTER_PORT or --port)'),
    ("inspector port", {"REPLAY_SETUP_SCENE": scene_with(intact, "inspector_port.tscn", {"session_port": 70000})}, [],
     'port "70000" is not a number from 1 to 65535 (the Inspector\'s Port)'),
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
inspector_port, wrong_port = free_port(), free_port()
by_inspector = pair("inspector pair", intact, {
    "host": ({"REPLAY_SETUP_SCENE": scene_with(intact, "inspector_host.tscn", {"session_role": 2, "session_port": inspector_port})}, []),
    "join": ({"REPLAY_SETUP_SCENE": scene_with(intact, "inspector_join.tscn", {"session_role": 2, "session_port": wrong_port})},
             ["--role=join", f"--port={inspector_port}"]),
})
expected = {"host": "seat=1 coin=0 bag1=0 bag2=1", "join": "seat=2 coin=0 bag1=0 bag2=1"}
if by_environment != expected or by_arguments != by_environment or by_inspector != by_environment:
    raise RuntimeError(f"pair states differ: environment {by_environment}, arguments {by_arguments}, "
                       f"inspector {by_inspector}; {work}")
print("pairs agree:", by_arguments, flush=True)
print("REPLAY_SETUP_GODOT_OK", work)
