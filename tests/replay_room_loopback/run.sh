#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# The room service and the Duel service listen on both loopback addresses by default,
# so a game that dials `localhost` reaches them whichever address its resolver returns
# first (a Godot client tries only that one). This machine has IPv6 loopback, so both
# addresses are required here.
#
#   1. Room service, plain WebSocket (REPLAY_ROOM_LOCAL_DEVELOPMENT=1), default bind
#      address: a WebSocket handshake to 127.0.0.1 and one to ::1 both complete.
#   2. Room service, TLS, default bind address: verified TLS and WebSocket handshakes
#      to 127.0.0.1 and to ::1 both complete (the certificate names localhost and both
#      addresses).
#   3. REPLAY_ROOM_BIND=127.0.0.1 listens on that address only: 127.0.0.1 completes
#      the handshake and ::1 refuses the connection.
#   4. Duel service, plain WebSocket (DUEL_SERVICE_LOCAL=1) and TLS, default bind
#      address: handshakes to 127.0.0.1 and to ::1 complete.
#   5. websocket_host itself (probe/): an optional address the host lacks is skipped
#      with one printed line while the bind address listens, standing in for a host
#      without IPv6 loopback (2001:db8::1, a documentation address no host is given,
#      takes the place of ::1); a port in use on ::1 or on 127.0.0.1 fails the host;
#      with both free, localhost listens on both.
#
# Prints REPLAY_ROOM_LOOPBACK_OK. Run inside the Nix dev shell:
#   nix develop --command bash tests/replay_room_loopback/run.sh
# ----------------------------------------------------------------------------
set -euo pipefail
umask 077
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
source "$ROOT/tests/import_project.sh"
HERE="$ROOT/tests/replay_room_loopback"
ROOM="$ROOT/examples/replay_room_service"
DUEL="$ROOT/examples/replay_duel_service"
PROBE="$HERE/probe"
work="${REPLAY_ROOM_LOOPBACK_OUT:-$(mktemp -d)}"
mkdir -p "$work"
server=""
passed=0

# Logs stay after a failure or in a directory REPLAY_ROOM_LOOPBACK_OUT names.
cleanup() {
    if [[ -n "$server" ]]; then
        kill "$server" 2>/dev/null || true
        wait "$server" 2>/dev/null || true
    fi
    if [[ "$passed" == 1 && -z "${REPLAY_ROOM_LOOPBACK_OUT:-}" ]]; then
        rm -rf "$work"
    else
        echo "Room loopback logs: $work"
    fi
}
trap cleanup EXIT

fail() {
    echo "REPLAY_ROOM_LOOPBACK_FAIL: $*"
    exit 1
}

case "$(uname -s)" in
    Darwin) ext=dylib ;;
    Linux) ext=so ;;
    *) fail "the bundled SQLite services support macOS and Linux" ;;
esac

# prepare PROJECT NAME — build, import, wait out editor builds, rebuild.
prepare() {
    local project="$1" name="$2" library="$1/bin/libodinscripts.$ext"
    bash "$ROOT/build/build_scripts.sh" "$project" >"$work/$name-build.log" 2>&1 ||
        fail "$name build failed (log: $work/$name-build.log)"
    odin_godot_test_import "$project" "$library" "$work/$name-import.log"
    python3 "$ROOT/tests/replay_comparison/wait_builds.py" "$project" "$work/$name-wait.json"
    bash "$ROOT/build/build_scripts.sh" "$project" >"$work/$name-final-build.log" 2>&1 ||
        fail "$name rebuild failed (log: $work/$name-final-build.log)"
}

prepare "$ROOM" room
prepare "$DUEL" duel
prepare "$PROBE" probe
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$work/key.pem" -out "$work/cert.pem" -days 1 -subj /CN=localhost \
    -addext subjectAltName=DNS:localhost,IP:127.0.0.1,IP:::1 >"$work/certificate.log" 2>&1

# start PROJECT READY_MARKER LABEL [VAR=VALUE...] — start a service and wait for its
# ready line.
start() {
    local project="$1" marker="$2" label="$3"
    shift 3
    env "$@" ODIN_SCRIPTS_DLL="$project/bin/libodinscripts.$ext" \
        "$GODOT" --headless --max-fps 60 --path "$project" >"$work/$label.log" 2>&1 &
    server=$!

    for _ in {1..150}; do
        if grep -q "$marker" "$work/$label.log"; then
            return 0
        fi
        if ! kill -0 "$server" 2>/dev/null; then
            cat "$work/$label.log"
            fail "$label: the service exited before it was ready"
        fi
        sleep 0.1
    done

    fail "$label: the service was not ready within 15 seconds (log: $work/$label.log)"
}

# start_room LABEL [VAR=VALUE...] — the room service on a random port, with an
# admission-only content ID and a fresh database.
start_room() {
    local label="$1"
    shift
    port=$((30000 + RANDOM % 10000))
    start "$ROOM" REPLAY_ROOM_SERVICE_READY "$label" "$@" REPLAY_ROOM_CONTENT=0x524f4f4d4c4f4f50 \
        REPLAY_ROOM_CHECKPOINT_MODEL=disabled REPLAY_ROOM_PORT="$port" REPLAY_ROOM_DB="$work/$label.sqlite3" \
        REPLAY_ROOM_CREATE_DB=1
}

# start_duel LABEL [VAR=VALUE...] — the Duel service on a random port, with a fresh
# database.
start_duel() {
    local label="$1"
    shift
    port=$((30000 + RANDOM % 10000))
    start "$DUEL" REPLAY_DUEL_SERVICE_READY "$label" "$@" DUEL_SERVICE_PORT="$port" \
        DUEL_SERVICE_DB="$work/$label.sqlite3" DUEL_SERVICE_CREATE=1
}

stop_service() {
    kill "$server" 2>/dev/null || true
    wait "$server" 2>/dev/null || true
    server=""
}

dial() {
    python3 "$HERE/dial.py" "$@" | tee -a "$work/dial.log"
}

# ---- 1: room service, plain WebSocket on the default bind address ----
start_room room-plain REPLAY_ROOM_LOCAL_DEVELOPMENT=1
dial ws 127.0.0.1 "$port" || fail "room-plain: no WebSocket handshake at 127.0.0.1"
dial ws ::1 "$port" || fail "room-plain: no WebSocket handshake at ::1"
stop_service
echo "  ok  the room service's default bind address accepts plain WebSocket clients at 127.0.0.1 and ::1"

# ---- 2: room service, TLS on the default bind address ----
start_room room-tls REPLAY_ROOM_CERT="$work/cert.pem" REPLAY_ROOM_KEY="$work/key.pem"
grep -q "REPLAY_ROOM_SERVICE_READY.* tls=true " "$work/room-tls.log" || fail "room-tls: the service did not start with TLS"
dial wss 127.0.0.1 "$port" --ca "$work/cert.pem" || fail "room-tls: no TLS WebSocket handshake at 127.0.0.1"
dial wss ::1 "$port" --ca "$work/cert.pem" || fail "room-tls: no TLS WebSocket handshake at ::1"
stop_service
echo "  ok  the room service's default bind address accepts TLS WebSocket clients at 127.0.0.1 and ::1"

# ---- 3: one explicit address is that address only ----
start_room room-ipv4 REPLAY_ROOM_LOCAL_DEVELOPMENT=1 REPLAY_ROOM_BIND=127.0.0.1
dial ws 127.0.0.1 "$port" || fail "room-ipv4: no WebSocket handshake at 127.0.0.1"
dial ws ::1 "$port" --refused || fail "room-ipv4: REPLAY_ROOM_BIND=127.0.0.1 also listened on ::1"
stop_service
echo "  ok  REPLAY_ROOM_BIND=127.0.0.1 listens on 127.0.0.1 only"

# ---- 4: Duel service, plain WebSocket and TLS on the default bind address ----
start_duel duel-plain DUEL_SERVICE_LOCAL=1
dial ws 127.0.0.1 "$port" || fail "duel-plain: no WebSocket handshake at 127.0.0.1"
dial ws ::1 "$port" || fail "duel-plain: no WebSocket handshake at ::1"
stop_service
start_duel duel-tls DUEL_SERVICE_LOCAL=0 DUEL_SERVICE_CERT="$work/cert.pem" DUEL_SERVICE_KEY="$work/key.pem"
grep -q "REPLAY_DUEL_SERVICE_READY.* tls=true" "$work/duel-tls.log" || fail "duel-tls: the service did not start with TLS"
dial wss 127.0.0.1 "$port" --ca "$work/cert.pem" || fail "duel-tls: no TLS WebSocket handshake at 127.0.0.1"
dial wss ::1 "$port" --ca "$work/cert.pem" || fail "duel-tls: no TLS WebSocket handshake at ::1"
stop_service
echo "  ok  the Duel service's default bind address accepts plain and TLS WebSocket clients at 127.0.0.1 and ::1"

for log in "$work"/room-*.log "$work"/duel-*.log; do
    if grep -q 'websocket_host: .* is unavailable' "$log"; then
        fail "$(basename "$log" .log): listened on one address although this machine has IPv6 loopback"
    fi
done

# ---- 5: websocket_host's choice of addresses ----
probe_port=$((40000 + RANDOM % 9000))
LOOPBACK_PROBE_PORT="$probe_port" ODIN_SCRIPTS_DLL="$PROBE/bin/libodinscripts.$ext" \
    "$GODOT" --headless --path "$PROBE" >"$work/probe.log" 2>&1 || true
grep -q "LOOPBACK_PROBE_OK" "$work/probe.log" || {
    grep "LOOPBACK_PROBE" "$work/probe.log" || tail -n 20 "$work/probe.log"
    fail "the websocket_host probe failed (log: $work/probe.log)"
}
expected="websocket_host: 2001:db8::1 is unavailable on this host; listening on 127.0.0.1 port $probe_port only"
[[ "$(grep -c 'is unavailable on this host' "$work/probe.log")" == 1 ]] && grep -qxF "$expected" "$work/probe.log" ||
    fail "the probe must print exactly one line for the unavailable address: $(grep 'is unavailable' "$work/probe.log")"
echo "  ok  websocket_host skips an unavailable optional address with one line, and fails on a port in use"

if grep -q 'REPLAY_ROOM_SERVICE_FAIL\|REPLAY_DUEL_SERVICE_FAIL\|SCRIPT ERROR\|ERROR:\|instances were leaked\|resources still in use' \
    "$work"/room-*.log "$work"/duel-*.log "$work"/probe.log; then
    grep 'REPLAY_ROOM_SERVICE_FAIL\|REPLAY_DUEL_SERVICE_FAIL\|SCRIPT ERROR\|ERROR:\|instances were leaked\|resources still in use' \
        "$work"/room-*.log "$work"/duel-*.log "$work"/probe.log
    fail "a service or probe run reported errors"
fi

passed=1
echo REPLAY_ROOM_LOOPBACK_OK
