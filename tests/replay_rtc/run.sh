#!/usr/bin/env bash
set -euo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
PROJ="$ROOT/tests/replay_rtc"
export REPLAY_RTC_LOGS="${REPLAY_RTC_LOGS:-$(mktemp -d)}"
mkdir -p "$REPLAY_RTC_LOGS"
echo "Replay RTC logs: $REPLAY_RTC_LOGS"
if [[ "${REPLAY_PREBUILT:-0}" != 1 ]]; then
 if [[ "${SKIP_WEB:-0}" != 1 ]]; then bash "$ROOT/build/build_web.sh" "$PROJ" >"$REPLAY_RTC_LOGS/web-build.log" 2>&1; fi
 bash "$ROOT/build/build_scripts.sh" "$PROJ" >"$REPLAY_RTC_LOGS/native-build.log" 2>&1
fi
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.$([[ "$(uname -s)" == Darwin ]] && echo dylib || echo so)"
"$GODOT" --headless --path "$PROJ" --editor --quit-after 120 >"$REPLAY_RTC_LOGS/import.log" 2>&1
if rg -q 'SCRIPT ERROR|ERROR:' "$REPLAY_RTC_LOGS/import.log"; then cat "$REPLAY_RTC_LOGS/import.log"; exit 1; fi
python3 "$ROOT/tests/replay_comparison/wait_builds.py" "$PROJ" "$REPLAY_RTC_LOGS/wait-builds.json"
if [[ "${REPLAY_PREBUILT:-0}" != 1 ]];then bash "$ROOT/build/build_scripts.sh" "$PROJ" >"$REPLAY_RTC_LOGS/final-native-build.log" 2>&1;fi
if [[ ! -d "$PROJ/node_modules/ws" ]]; then
 [[ -d "$ROOT/tests/web/node_modules/ws" ]]
 ln -s "$ROOT/tests/web/node_modules" "$PROJ/node_modules"
fi
pids=()
trap 'for pid in ${pids[@]+"${pids[@]}"}; do kill "$pid" 2>/dev/null || true; done' EXIT
# Native: the ICE configuration's validation and messages, then the signaling
# server's refusals. The refusal server's rooms hold one peer, so a second
# member gets `full`; a code no room has gets `no_room`.
"$GODOT" --headless --path "$PROJ" --quit-after 600 res://ice.tscn >"$REPLAY_RTC_LOGS/ice.log" 2>&1 || { cat "$REPLAY_RTC_LOGS/ice.log"; exit 1; }
rg -q '^RTC_ICE_CONFIG_OK ' "$REPLAY_RTC_LOGS/ice.log" || { cat "$REPLAY_RTC_LOGS/ice.log"; exit 1; }
REFUSALPORT="${REFUSALPORT:-$((41000 + RANDOM % 10000))}"
node "$PROJ/signal_server.mjs" "$REFUSALPORT" 1 >"$REPLAY_RTC_LOGS/refusal-signal.log" 2>&1 &
pids+=("$!")
for _ in {1..60}; do rg -q REPLAY_SIGNAL_READY "$REPLAY_RTC_LOGS/refusal-signal.log" && break; sleep 0.1; done
rg -q REPLAY_SIGNAL_READY "$REPLAY_RTC_LOGS/refusal-signal.log" || { cat "$REPLAY_RTC_LOGS/refusal-signal.log"; exit 1; }
REPLAY_RTC_SIGNALING="ws://127.0.0.1:$REFUSALPORT/rtc" "$GODOT" --headless --max-fps 60 --quit-after 3600 --path "$PROJ" res://refusal.tscn >"$REPLAY_RTC_LOGS/refusal.log" 2>&1 || { cat "$REPLAY_RTC_LOGS/refusal.log"; exit 1; }
rg 'REPLAY_RTC_REFUS' "$REPLAY_RTC_LOGS/refusal.log" || true
rg -q '^REPLAY_RTC_REFUSALS_OK$' "$REPLAY_RTC_LOGS/refusal.log"
if rg -q 'SCRIPT ERROR|ERROR:|instances were leaked|resources still in use' "$REPLAY_RTC_LOGS/ice.log" "$REPLAY_RTC_LOGS/refusal.log"; then
 cat "$REPLAY_RTC_LOGS/ice.log" "$REPLAY_RTC_LOGS/refusal.log"; exit 1
fi
if [[ "${SKIP_WEB:-0}" == 1 ]]; then
 echo 'SUITE_NATIVE_ONLY_OK: native checks completed; browser checks omitted'
 exit 0
fi
mkdir -p "$PROJ/out"
touch "$PROJ/out/.gdignore"
"$GODOT" --headless --path "$PROJ" --export-release Web "$PROJ/out/index.html" >"$REPLAY_RTC_LOGS/export.log" 2>&1
[[ -f "$PROJ/out/libodin_godot.wasm" && -f "$PROJ/out/index.side.wasm" ]]
[[ -d "$PROJ/node_modules/puppeteer-core" ]]
PORT="${PORT:-$((20000 + RANDOM % 10000))}"
SIGPORT="${SIGPORT:-$((31000 + RANDOM % 10000))}"
node "$PROJ/signal_server.mjs" "$SIGPORT" >"$REPLAY_RTC_LOGS/signal.log" 2>&1 &
pids+=("$!")
bash "$ROOT/tests/web/serve.sh" "$PROJ/out" "$PORT" >"$REPLAY_RTC_LOGS/http.log" 2>&1 &
pids+=("$!")
for _ in {1..60}; do
 if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/index.html" 2>/dev/null && rg -q REPLAY_SIGNAL_READY "$REPLAY_RTC_LOGS/signal.log"; then break; fi
 sleep 0.1
done
node "$PROJ/drive.mjs" "http://127.0.0.1:$PORT/index.html" "ws://127.0.0.1:$SIGPORT/rtc" | tee "$REPLAY_RTC_LOGS/driver.log"
REPLAY_RTC_LOGS="$REPLAY_RTC_LOGS/game" node "$PROJ/drive.mjs" "http://127.0.0.1:$PORT/index.html" "ws://127.0.0.1:$SIGPORT/rtc" game | tee "$REPLAY_RTC_LOGS/game-driver.log"
for mode in no_control_offer no_control_answer; do
 REPLAY_RTC_LOGS="$REPLAY_RTC_LOGS/$mode" node "$PROJ/drive.mjs" "http://127.0.0.1:$PORT/index.html" "ws://127.0.0.1:$SIGPORT/rtc" "$mode" | tee "$REPLAY_RTC_LOGS/$mode-driver.log"
done
echo REPLAY_RTC_OK
