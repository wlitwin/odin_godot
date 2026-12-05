"""Move a level node in a copy of a project's scene and show the game follows.

Usage: level.py slopball|replay_hello|starter PROJECT WORK

PROJECT is a built project (its bin/ holds the extension and the scripts
library). Each case copies it into WORK: an intact copy, and copies whose scene
has level nodes moved or added by editing the .tscn text (each anchor must
match exactly once). Every copy runs headless from the same build, and the case
checks that the intact copy plays the level as authored and each edited copy
plays the edited level, with no code edit between them:

  slopball      Kit: the Kickoff marker and the first left spawn marker move;
                the ball rests on the new kickoff spot and the host's kicker
                starts at the new spawn point.
  replay_hello  Replay: the crate in walls.tscn moves left, and a player walking
                right stops at the crate's new left face. A StaticBody2D wall
                added in front of the crate stops the player there. A ninth wall,
                or a Marker2D among the walls, stops the game at ready with a
                report naming that node.
  starter       Replay starter: the Coin moves from x = 320 to x = 500; a
                player standing at 320 can no longer take it, and one standing
                at 500 can. The pickup flash's anchor stays at the Coin node.
"""

import os
import platform
import re
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
GODOT = os.environ.get("GODOT", "godot")
EXT = {"Darwin": "dylib", "Linux": "so"}.get(platform.system(), "dll")
ERRORS = ("SCRIPT ERROR", "ERROR:", "ODIN_SCRIPT_PANIC", "ODIN_GODOT_CRASH", "signal 11", "leaked at exit")


def fail(message):
    print(f"LEVEL_DATA_FAIL {message}", flush=True)
    sys.exit(1)


def move(header, old, new):
    """An edit that replaces `old` with `new` inside the node section starting with `header`."""

    def apply(name, text):
        if text.count(header) != 1:
            fail(f"{name}: the node header {header!r} matched {text.count(header)} times, not once")
        start = text.index(header)
        end = text.find("\n[", start)
        end = len(text) if end < 0 else end
        section = text[start:end]
        if section.count(old) != 1:
            fail(f"{name}: {old!r} matched {section.count(old)} times in {header!r}, not once")
        return text[:start] + section.replace(old, new) + text[end:]

    return apply


def append(sections):
    """An edit that adds node sections at the end of the scene."""
    return lambda name, text: text.rstrip("\n") + "\n\n" + sections.strip("\n") + "\n"


def environment(project):
    env = {key: value for key, value in os.environ.items()
           if not key.startswith(("REPLAY_", "SLOP_", "ODIN_SCRIPTS_DLL"))}
    env["ODIN_GODOT_ROOT"] = str(ROOT)
    env["ODIN_SCRIPTS_DLL"] = str(project / "bin" / f"libodinscripts.{EXT}")
    return env


def checked(name, output, allowed=None):
    """The log, failing on any error report other than the one line `allowed` names."""
    lines = output.splitlines()
    for i, line in enumerate(lines):
        if allowed and allowed in line:
            continue
        # The source location Godot prints under an allowed error belongs to it.
        if allowed and line.lstrip().startswith("at:") and i > 0 and allowed in lines[i - 1]:
            continue
        for error in ERRORS:
            if error in line:
                print(output[-6000:])
                fail(f"{name}: the log reports {line.strip()!r}")
    return output


def prepare(source, work, name, drivers=(), edits=()):
    """A copy of the built project with `drivers` added and scene `edits` applied, imported."""
    project = work / name
    shutil.copytree(source, project, ignore=shutil.ignore_patterns(".godot", "*.uid", ".sloplogs", ".runlogs"))
    for driver in drivers:
        shutil.copyfile(HERE / driver, project / driver)
    for scene, edit in edits:
        path = project / scene
        path.write_text(edit(scene, path.read_text()))
    log = work / f"{name}-import.log"
    result = subprocess.run(["bash", str(ROOT / "build/import_project.sh"), str(project), str(log)],
                            env=environment(project) | {"GODOT": GODOT}, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=300)
    if result.returncode != 0:
        print(result.stdout[-6000:])
        fail(f"{name}: import failed ({log})")
    return project


def play(project, name, work, arguments, env=None, allowed=None):
    log = work / f"{name}.log"
    with log.open("w") as stream:
        result = subprocess.run([GODOT, "--headless", "--audio-driver", "Dummy", "--path", str(project), *arguments],
                                env=environment(project) | (env or {}), stdout=stream, stderr=subprocess.STDOUT,
                                timeout=60)
    output = checked(name, log.read_text(errors="replace"), allowed)
    if result.returncode != 0:
        print(output[-6000:])
        fail(f"{name}: Godot exited with {result.returncode} ({log})")
    return output


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


# ---- Kit: slopball ------------------------------------------------------------

SLOPBALL_MOVES = (
    ("slopball.tscn", move('[node name="Kickoff" type="Marker2D" parent="."',
                           "position = Vector2(320, 180)", "position = Vector2(300, 150)")),
    ("slopball.tscn", move('[node name="Left1" type="Marker2D" parent="LeftSpawns"',
                           "position = Vector2(200, 110)", "position = Vector2(150, 200)")),
)


def slopball_round(project, name, work):
    """A solo host with an idle bot: where its kicker starts and where the ball rests."""
    log = work / f"{name}.log"
    env = environment(project) | {"SLOP_ROLE": "solo", "SLOP_BOT": "idle", "SLOP_GOALS": "1",
                                  "SLOP_TOKEN": "901", "SLOP_PORT": str(free_port())}
    with log.open("w") as stream:
        process = subprocess.Popen([GODOT, "--headless", "--path", str(project)], env=env, stdout=stream,
                                   stderr=subprocess.STDOUT)
        deadline = time.monotonic() + 40
        try:
            while "SB_BALL tick=" not in log.read_text(errors="replace"):
                if process.poll() is not None or time.monotonic() > deadline:
                    print(log.read_text(errors="replace")[-6000:])
                    fail(f"{name}: no ball report ({log})")
                time.sleep(0.2)
        finally:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
    output = checked(name, log.read_text(errors="replace"))
    sent = re.search(r"SB_SENT id=\d+ frame=\d+ at=(-?\d+),(-?\d+)", output)
    ball = re.search(r"SB_BALL tick=\d+ x=(-?\d+) y=(-?\d+)", output)
    if not sent or not ball:
        fail(f"{name}: missing the kicker's spawn or the ball's report ({log})")
    return tuple(map(int, sent.groups())), tuple(map(int, ball.groups()))


def slopball(source, work):
    intact = slopball_round(prepare(source, work, "intact"), "intact", work)
    moved = slopball_round(prepare(source, work, "moved", edits=SLOPBALL_MOVES), "moved", work)
    print(f"slopball intact: kicker starts at {intact[0]}, ball rests at {intact[1]}")
    print(f"slopball moved:  kicker starts at {moved[0]}, ball rests at {moved[1]}")
    if intact != ((200, 110), (320, 180)):
        fail(f"the intact pitch played {intact}, not kicker (200, 110) and ball (320, 180)")
    if moved != ((150, 200), (300, 150)):
        fail(f"the moved pitch played {moved}, not kicker (150, 200) and ball (300, 150)")
    print("LEVEL_SLOPBALL_OK")


# ---- Replay: replay_hello -------------------------------------------------------

CRATE = '[node name="Crate" type="CollisionShape2D" parent="."'


def crate_shape(project):
    """The id of the crate's RectangleShape2D in walls.tscn."""
    text = (project / "walls.tscn").read_text()
    section = text[text.index(CRATE):].split("\n[", 1)[0]
    found = re.search(r'shape = SubResource\("([^"]+)"\)', section)
    if not found:
        fail("walls.tscn: the crate has no shape")
    return found.group(1)


def hello_walk(project, name, work, refused=None):
    """Where the walking player stops, or, when the arena is `refused`, that it was."""
    output = play(project, name, work, ["--fixed-fps", "60", "--script", "hello_walk.gd"], allowed=refused)
    if refused:
        if refused not in output or "LEVEL_HELLO_STATUS Cannot start: " not in output:
            print(output[-6000:])
            fail(f"{name}: the arena was not refused with {refused!r}")
        print(f"replay_hello {name}: refused at ready with {refused!r}")
        return None
    found = re.search(r"LEVEL_HELLO_WALK x=(-?[0-9.]+)", output)
    if not found:
        print(output[-6000:])
        fail(f"{name}: the walk printed no position")
    return float(found.group(1))


def replay_hello(source, work):
    drivers = ("hello_walk.gd",)
    shape = crate_shape(source)
    intact = hello_walk(prepare(source, work, "intact", drivers), "intact", work)
    moved = hello_walk(prepare(source, work, "moved", drivers, [
        ("walls.tscn", move(CRATE, "position = Vector2(320, 180)", "position = Vector2(260, 180)")),
    ]), "moved", work)
    # A StaticBody2D holding one CollisionShape2D is a wall too: this one spans x 200 to 240.
    body = hello_walk(prepare(source, work, "body", drivers, [("walls.tscn", append(f'''
[node name="Block" type="StaticBody2D" parent="."]
position = Vector2(220, 180)

[node name="Shape" type="CollisionShape2D" parent="Block"]
shape = SubResource("{shape}")
'''))]), "body", work)
    print(f"replay_hello: the player stops at x={intact:g} with the crate at 320, x={moved:g} with it at 260, "
          f"x={body:g} before a StaticBody2D wall at 220")
    # The crate is 40 wide and a player 16, so a player stops 28 short of a wall's center.
    if (intact, moved, body) != (292, 232, 192):
        fail(f"the player stopped at {intact:g}, {moved:g} and {body:g}, not 292, 232 and 192")
    crowd = "\n".join(f'[node name="Extra{i}" type="CollisionShape2D" parent="."]\nposition = Vector2({60 * i}, 40)\n'
                      f'shape = SubResource("{shape}")\n' for i in range(1, 5))
    hello_walk(prepare(source, work, "crowded", drivers, [("walls.tscn", append(crowd))]), "crowded", work,
               "REPLAY_HELLO_FAIL Walls/Extra4: Walls holds more than 8 rectangles; the game reads at most 8")
    marker = '[node name="Mark" type="Marker2D" parent="."]\nposition = Vector2(10, 10)\n'
    hello_walk(prepare(source, work, "marker", drivers, [("walls.tscn", append(marker))]), "marker", work,
               "REPLAY_HELLO_FAIL Walls/Mark: expected a CollisionShape2D with a RectangleShape2D")
    print("LEVEL_REPLAY_HELLO_OK")


# ---- Replay: the starter ---------------------------------------------------------

STARTER_MOVES = (
    ("main.tscn", move('[node name="Coin" parent="." instance=ExtResource("2")]',
                       "position=Vector2(320,180)", "position=Vector2(500,180)")),
)


def starter_take(project, name, work, target):
    # Real-time frames, so the pickup sound's voice is released on a later audio
    # mix before the driver quits.
    output = play(project, name, work, ["--max-fps", "60", "--script", "starter_take.gd"],
                  {"LEVEL_TARGET": str(target)})
    found = re.search(r"LEVEL_STARTER x=(-?\d+) coin=(\d+) bag1=(\d+) flash_at=(-?\d+) coin_at=(-?\d+)", output)
    if not found:
        print(output[-6000:])
        fail(f"{name}: the pickup printed no board")
    x, coin, bag, flash_at, coin_at = map(int, found.groups())
    # The pickup flash is drawn where the scene places the coin.
    if flash_at != coin_at:
        fail(f"{name}: the flash anchor is at x={flash_at} but the Coin node is at x={coin_at}")
    # A frame can run two ticks, so the player may stop a step or two past the target.
    if abs(x - target) > 9:
        fail(f"{name}: the player stood at {x}, not near {target}")
    return coin == 0 and bag == 1


def starter(source, work):
    drivers = ("starter_take.gd",)
    intact = prepare(source, work, "intact", drivers)
    moved = prepare(source, work, "moved", drivers, STARTER_MOVES)
    results = {
        "intact, at 320": starter_take(intact, "intact-320", work, 320),
        "moved, at 320": starter_take(moved, "moved-320", work, 320),
        "moved, at 500": starter_take(moved, "moved-500", work, 500),
    }
    print("starter coin taken:", results)
    if results != {"intact, at 320": True, "moved, at 320": False, "moved, at 500": True}:
        fail(f"the coin followed the code, not the scene: {results}")
    print("LEVEL_STARTER_OK")


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("slopball", "replay_hello", "starter"):
        print(__doc__)
        sys.exit(2)
    work = Path(sys.argv[3]).resolve()
    work.mkdir(parents=True, exist_ok=True)
    print("Level data evidence:", work, flush=True)
    globals()[sys.argv[1]](Path(sys.argv[2]).resolve(), work)
