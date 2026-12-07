<!-- howto: base=examples/hello_net -->
# Test your game with two windows

One command starts two copies of your game without windows, lets one host
and the other join over a slow simulated connection, has the guest walk, and
checks that the host saw it. It takes a few seconds and can run after every
change.

Starts from [the Kit core](core.md). You add two files; the game is not
changed.

## How such a test works

| Part | File | Job |
| --- | --- | --- |
| The driver | `tests/two_windows.gd` | Runs inside each copy of the game. Presses keys, reads the game, prints one line per fact. |
| The script | `tests/run.sh` | Starts the copies, waits for them, and decides from the printed lines. |
| The harness | shipped with the addon | Starting, waiting, retrying on a busy port, and the `expect` checks. |

A window never asserts anything itself. It prints what it sees, and the
script compares the logs. That is how a test can say "the host saw what the
guest did".

## The driver

**New file `tests/two_windows.gd`**

```gdscript
extends SceneTree

# One window of the test. run.sh starts this script twice: ROLE says which
# window this is, and the game's own launch settings (HELLO_ROLE, HELLO_PORT)
# make it host or join. The script plays the way a player would, by holding
# input actions, reads the game through its test probes, and prints one line
# per fact. run.sh decides pass or fail from those lines.

const PLAYING := 3 # kboot.Boot_Phase.Playing
const TIMEOUT_MS := 20000
const LINGER_MS := 1500

var game: Node
var role := OS.get_environment("ROLE")
var started := Time.get_ticks_msec()
var finished := -1
var first_x := -1.0
var announced := false

func _initialize() -> void:
	# The real main scene, as the player gets it.
	game = (load("res://hello.tscn") as PackedScene).instantiate()
	get_root().add_child(game)

func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec() - started

	# A window that has seen everything stays a moment before it quits: what
	# it sent last is still on its way to the other window.
	if finished >= 0:
		if now - finished > LINGER_MS:
			quit(0)
			return true
		return false

	if now > TIMEOUT_MS:
		print(role.to_upper(), "_FAIL timed out")
		quit(1)
		return true

	# Generated probes: the phase, how many squares this window has, and the
	# fields of a square (0 means this window's own).
	if int(game.call("probe_phase")) != PLAYING:
		return false

	# run.sh waits for this line before it starts the guest.
	if not announced:
		announced = true
		print(role.to_upper(), "_PLAYING")

	if int(game.call("probe_player_count")) < 2:
		return false

	if role == "guest":
		# Hold the key down, as a player would.
		Input.action_press("move_right")
		if float(game.call("probe_player_x", 0)) > 600.0:
			done("GUEST_WALKED_RIGHT")
		return false

	# The host watches the guest's square.
	var guest_x := other_square_x()
	if first_x < 0.0:
		first_x = guest_x
	if guest_x > first_x + 60.0:
		done("HOST_SAW_GUEST_WALK from=%d to=%d" % [first_x, guest_x])
	return false

func done(fact: String) -> void:
	print(fact)
	print(role.to_upper(), "_DONE")
	finished = Time.get_ticks_msec() - started

# The x of the square that is not this window's own, read from its node.
func other_square_x() -> float:
	var mine := float(game.call("probe_player_x", 0))
	for node in game.find_children("*", "Node2D", true, false):
		var script: Script = node.get_script()
		if script != null and script.resource_path.ends_with("player.odin") and abs(node.position.x - mine) > 1.0:
			return node.position.x
	return mine
```

| The driver can | With |
| --- | --- |
| Hold or tap a key | `Input.action_press("move_right")`, `Input.action_release(...)` |
| Call what a button calls | `game.call("on_host")`, `game.call("on_join")`, `game.call("on_start")` |
| Read the session | `game.call("probe_phase")`, `game.call("probe_me")`, `game.call("roster")` |
| Read an entity's field | `game.call("probe_player_x", 0)`: one probe per replicated number of each entity kind; `0` means this window's own |
| Count entities | `game.call("probe_player_count")` |
| Look at what is on screen | the scene tree: labels, positions, colours |

The probes are generated for test and development builds and left out of an
exported game.

## The script

**New file `tests/run.sh`**

```bash
#!/usr/bin/env bash
# Two headless windows of the game: the guest walks right and the host must
# see its square move. Prints HELLO_TEST_OK or HELLO_TEST_FAIL.
#
#   bash tests/run.sh
set -uo pipefail
cd "$(dirname "$0")/.."

HARNESS_DRIVER="tests/two_windows.gd"
source "${HARNESS:-addons/odin_godot/template/test/harness.sh}"

# Build the scripts and let Godot find the extension once.
[[ -n "${SKIP_BUILD:-}" ]] || harness_build || exit 1

walk() {
	local port="$1" host_log="$HARNESS_LOGS/host.log" guest_log="$HARNESS_LOGS/guest.log"
	local host guest

	# The host first; the guest once the host's log says it is up. Both behind
	# 120 ms of simulated latency, because a perfect connection hides mistakes.
	host=$(harness_launch host "$host_log" HELLO_ROLE=host HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_ready "$host_log" "^HOST_PLAYING" 10 "$host" || return 1
	guest=$(harness_launch guest "$guest_log" HELLO_ROLE=join HELLO_PORT="$port" HELLO_LATENCY=120)
	harness_wait_all 40 "$host" "$guest"

	expect "$guest_log" "^GUEST_WALKED_RIGHT" "the guest's square did not walk"
	expect "$host_log" "^HOST_SAW_GUEST_WALK" "the host did not see the guest's square move"
	expect_absent "$host_log" "_FAIL|SCRIPT ERROR" "the host reported an error"
	expect_absent "$guest_log" "_FAIL|SCRIPT ERROR" "the guest reported an error"
}

# Up to three tries, each on a fresh port, in case a port is taken.
harness_act "the guest walks and the host sees it" 3 walk
harness_verdict HELLO_TEST
```

| Check | Passes when |
| --- | --- |
| `expect LOG PATTERN MESSAGE` | a line of the log matches |
| `expect_absent LOG PATTERN MESSAGE` | no line matches |
| `expect_same LOG1 LOG2 PATTERN MESSAGE` | the first match in one log appears word for word in the other |
| `expect_count LOG PATTERN N MESSAGE` | at least N lines match |

## Run it

```sh
bash tests/run.sh
```

```text
==> act the guest walks and the host sees it (try 1, port 31257)
  PASS: the guest walks and the host sees it
HELLO_TEST_OK
```

The logs of both windows are in `.runlogs/`.

## Pitfalls

- **Let a window linger before it quits.** What it sent last is still in
  flight. A guest that quits on the frame it reaches its goal leaves the host
  looking at a square that stopped short.
- **Test with latency.** Without `HELLO_LATENCY` both windows are on a
  perfect connection, and code that reads a result on the line after asking
  for it passes the test and fails for players.
- **Check each fact on every window that should see it.** "The guest did it"
  and "the host saw it" are two different facts.
- **Use ranges for values that are still changing.** A position or a timer
  read over the network is a moment old; compare with a margin.
- **Read verdicts from the logs.** The script cannot wait on a window's exit
  code, so a window prints `..._DONE` or `..._FAIL` and the script looks for
  those.

## Related

- The harness in full, with tests of saving, kicking and a crashing host:
  [integration-test your game](../../kit/testing.md).
- The settings for a bad connection:
  [test under bad network conditions](network-conditions.md).
- Testing rules without any window (Replay):
  [test the rules](../replay/rules-test.md).
