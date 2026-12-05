#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Kit's unreliable ENet traffic arrives. A host and a client process
# (scripts/probe.odin) stream one numbered packet per frame to each other with
# netgd.send_stream for six seconds, beside one reliable packet per frame, as
# a Kit session sends its snapshots or inputs beside its reliable messages.
# Each end checks that it received every stream packet the other end sent,
# that ENet's packet throttle for the connection stayed at full scale on every
# frame, and that its throttle deceleration is 0 (docs/kit/netgd.md, "ENet's
# packet throttle"). The pair runs at the headless frame rate and at 60 frames
# per second. Prints KIT_ENET_OK.
#   nix develop --command bash -c 'bash tests/kit_enet/run.sh'
# ----------------------------------------------------------------------------
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/tests/kit_enet"
LOGDIR="$PROJ/.runlogs"
mkdir -p "$LOGDIR"

bash "$ROOT/build/build_scripts.sh" "$PROJ" || { echo "KIT_ENET_FAIL (scripts build)"; exit 1; }
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"
GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

pids=()
cleanup() {
	for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null; done
}
trap cleanup EXIT

# pair <label> <max fps, 0 = the headless default> <port>
pair() {
	local label="$1" fps="$2" port="$3"
	local hlog="$LOGDIR/$label-host.log" clog="$LOGDIR/$label-client.log"
	local fps_args=()
	((fps > 0)) && fps_args=(--max-fps "$fps")
	: >"$hlog"; : >"$clog"

	KIT_ENET_ROLE=host KIT_ENET_PORT="$port" "$GODOT" --headless "${fps_args[@]}" --path "$PROJ" >"$hlog" 2>&1 &
	local hp=$!
	pids=("$hp")
	local deadline=$((SECONDS + 10))
	until grep -q 'KIT_ENET_HOST_READY' "$hlog"; do
		if ((SECONDS >= deadline)) || ! kill -0 "$hp" 2>/dev/null; then
			echo "[$label] the host did not open port $port"; cat "$hlog"
			return 2
		fi
		sleep 0.1
	done

	KIT_ENET_ROLE=client KIT_ENET_PORT="$port" "$GODOT" --headless "${fps_args[@]}" --path "$PROJ" >"$clog" 2>&1 &
	local cp=$!
	pids+=("$cp")
	deadline=$((SECONDS + 30))
	while kill -0 "$hp" 2>/dev/null || kill -0 "$cp" 2>/dev/null; do
		if ((SECONDS >= deadline)); then
			echo "[$label] the pair did not finish"
			break
		fi
		sleep 0.1
	done
	cleanup
	pids=()

	grep -h '^KIT_ENET_STREAM\|^KIT_ENET_FAIL' "$hlog" "$clog" | sed "s/^/[$label] /"
	if ! grep -q '^KIT_ENET_HOST_OK' "$hlog" || ! grep -q '^KIT_ENET_CLIENT_OK' "$clog" ||
		grep -Eq 'SCRIPT ERROR|ERROR:|KIT_ENET_FAIL' "$hlog" "$clog"; then
		echo "  --- host ---"; tail -n 15 "$hlog" | sed 's/^/    /'
		echo "  --- client ---"; tail -n 15 "$clog" | sed 's/^/    /'
		return 1
	fi
}

base=$((30000 + RANDOM % 20000))
for round in "headless 0" "60fps 60"; do
	read -r label fps <<<"$round"
	for try in 1 2 3; do
		pair "$label" "$fps" $((base + try))
		rc=$?
		((rc == 2)) && continue # the port was taken: try another
		((rc == 0)) && break
		echo "KIT_ENET_FAIL ($label)"
		exit 1
	done
	((rc == 0)) || { echo "KIT_ENET_FAIL ($label: no free port)"; exit 1; }
	base=$((base + 8))
done
echo "KIT_ENET_OK"
