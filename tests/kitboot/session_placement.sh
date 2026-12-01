#!/usr/bin/env bash
# The session placements of docs/kit/boot.md ("Where the session can live"),
# run on copies of examples/hello_net. Usage: session_placement.sh MODE PORT
#
# Both modes move the game's network stack onto a node of its own, the
# Session node (session_node.odin.txt, copied to scripts/session.odin), and
# give the level a script that reaches it through a typed pointer
# (session_game.odin.txt, copied to scripts/hello.odin):
#
#   child     The Session node is a child of the level in hello.tscn, with
#             the Session group's values and Player Scene moved onto it.
#   autoload  The Session node is the root of session.tscn, together with
#             the spawn markers (an autoload is ready before any level is
#             loaded, so it cannot find the level's nodes), and project.godot
#             registers it: [autoload] Session="*res://session.tscn".
#             hello.tscn keeps only the level, which reaches the session at
#             /root/Session.
#
# A host and a guest then play (session_placement.gd); with the autoload the
# guest changes scene mid-game first. Prints KIT_SESSION_PLACEMENT_OK.
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
mode="${1:?child or autoload}"
port="${2:?port}"
case "$mode" in child|autoload) ;; *) echo "unknown mode $mode"; exit 2 ;; esac
work="$ROOT/tests/.logs/hello_net_session_$mode"
project="$work/project"
rm -rf "$work"
mkdir -p "$work"
trap 'printf "Session placement artifacts: %s\n" "$work" >&2' EXIT

python3 - "$ROOT" "$project" "$mode" <<'PY'
import re, shutil, sys
from pathlib import Path

root, project, mode = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
shutil.copytree(root/'examples/hello_net', project,
                ignore=shutil.ignore_patterns('.godot', 'bin', '*.gen.odin', '*.uid', '*.import', '.runlogs'))
fixtures = root/'tests/kitboot'
(project/'scripts/session.odin').write_text((fixtures/'session_node.odin.txt').read_text())
game = (fixtures/'session_game.odin.txt').read_text()
tag = '`gd:"onready=SESSION_PATH"`'
assert game.count(tag) == 1
path = 'Session' if mode == 'child' else '/root/Session'
(project/'scripts/hello.odin').write_text(game.replace(tag, f'`gd:"onready={path}"`'))

# hello.tscn's sections: the header, the ext_resource lines, the nodes.
sections = [s.strip() for s in re.split(r'\n(?=\[)', (project/'hello.tscn').read_text()) if s.strip()]
resources = [s for s in sections if s.startswith('[ext_resource ')]
nodes = [s for s in sections if s.startswith('[node ')]
root_node = nodes[0]
assert root_node.startswith('[node name="HelloNet" type="Node2D"]'), root_node
# The root's Session group values and Player Scene move to the Session node.
rows = [l for l in root_node.splitlines()[1:] if l.startswith(('session_', 'player_scene ='))]
assert any(l.startswith('player_scene =') for l in rows) and len(rows) >= 2, rows
level_root = '\n'.join(l for l in root_node.splitlines() if l not in rows)
spawns = [s for s in nodes[1:] if re.match(r'\[node name="Spawn', s)]
assert spawns and spawns[0].startswith('[node name="Spawns" type="Node2D" parent="."]'), spawns
spawns[0] = spawns[0].replace('parent="."]', 'parent="."]\nunique_name_in_owner = true', 1)
others = [s for s in nodes[1:] if not re.match(r'\[node name="Spawn', s)]
player = '[ext_resource type="PackedScene" path="res://player.tscn" id="2_player"]'
assert player in resources, resources
session_node = '\n'.join(['script = ExtResource("3_session")', *rows])
session_script = '[ext_resource type="Script" path="res://scripts/session.odin" id="3_session"]'

def scene(steps, resources, nodes):
    return '\n\n'.join([f'[gd_scene load_steps={steps} format=3]', '\n'.join(resources), *nodes]) + '\n'

if mode == 'child':
    child = '[node name="Session" type="Node" parent="."]\n' + session_node
    level = scene(4, [*resources, session_script], [level_root, child, *others, *spawns])
else:
    level = scene(2, ['[ext_resource type="Script" path="res://scripts/hello.odin" id="1_hello"]'],
                  [level_root, *others])
    (project/'session.tscn').write_text(
        scene(3, [player, session_script], ['[node name="Session" type="Node"]\n' + session_node, *spawns]))
    with open(project/'project.godot', 'a') as f:
        f.write('\n[autoload]\n\nSession="*res://session.tscn"\n')
(project/'hello.tscn').write_text(level)
PY

case "$(uname -s)" in Darwin) ext=dylib ;; Linux) ext=so ;; *) ext=dll ;; esac
bash "$ROOT/build/build_scripts.sh" "$project" >"$work/build.log" 2>&1 || { tail -30 "$work/build.log"; exit 1; }
export ODIN_SCRIPTS_DLL="$project/bin/libodinscripts.$ext"
"$GODOT" --headless --path "$project" --editor --quit-after 120 >"$work/import.log" 2>&1

driver="$ROOT/tests/kitboot/session_placement.gd"
hlog="$work/host.log" glog="$work/guest.log"
PLACEMENT="$mode" ROLE=host HELLO_ROLE=host HELLO_PORT="$port" HELLO_TOKEN="$mode-host" \
	"$GODOT" --headless --path "$project" --script "$driver" >"$hlog" 2>&1 &
hp=$!
for _ in $(seq 1 150); do
	grep -q '^PLACEMENT_HOSTING' "$hlog" && break
	kill -0 "$hp" 2>/dev/null || break
	sleep 0.1
done
PLACEMENT="$mode" ROLE=guest HELLO_ROLE=join HELLO_PORT="$port" HELLO_TOKEN="$mode-guest" \
	"$GODOT" --headless --path "$project" --script "$driver" >"$glog" 2>&1 &
gp=$!
deadline=$((SECONDS + 45))
while kill -0 "$hp" 2>/dev/null || kill -0 "$gp" 2>/dev/null; do
	if ((SECONDS > deadline)); then
		kill "$hp" "$gp" 2>/dev/null || true
		break
	fi
	sleep 0.2
done
wait "$hp" "$gp" 2>/dev/null || true

ok=1
expect() { grep -qE "$2" "$1" || { echo "  FAIL: $3"; ok=0; }; }
expect "$hlog" '^PLACEMENT_TWO_UP me=1' "the host never saw both squares"
expect "$glog" '^PLACEMENT_TWO_UP me=2' "the guest never saw both squares"
expect "$hlog" '^PLACEMENT_SPAWNS_OK' "the host's squares did not start at the spawn points under the Session node"
expect "$glog" '^PLACEMENT_SPAWNS_OK' "the guest's squares did not start at the spawn points under the Session node"
if [[ "$mode" == autoload ]]; then
	expect "$glog" '^PLACEMENT_SCENE_CHANGED_OK me=2' "the session did not survive the guest's scene change"
fi
expect "$glog" '^PLACEMENT_GUEST_WALKED' "the level's script did not move the guest's square"
expect "$hlog" '^PLACEMENT_SAW_WALK d=([6-9][0-9]|[0-9]{3,})' "the guest's walk never reached the host"
expect "$hlog" '^PLACEMENT_SIGNALS_OK started=1' "the host's Session node did not signal one start"
expect "$glog" '^PLACEMENT_SIGNALS_OK started=1' "the guest's Session node did not signal one start"
expect "$hlog" '^HOST_DONE' "host did not finish"
expect "$glog" '^GUEST_DONE' "guest did not finish"
if grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$work/import.log" "$hlog" "$glog"; then
	echo "  FAIL: errors or retained resources"
	ok=0
fi
if ((!ok)); then
	for log in "$work/import.log" "$hlog" "$glog"; do
		echo "  --- $(basename "$log") ---"
		tail -n 12 "$log" | sed 's/^/    /'
	done
	exit 1
fi
echo "KIT_SESSION_PLACEMENT_OK mode=$mode"
