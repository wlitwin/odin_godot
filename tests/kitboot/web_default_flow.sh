#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# The default session flow in a browser. examples/hello_net writes no lobby
# handler and no web code, so everything here is Kit's own: with a signaling
# server configured, a browser build's Host opens a room on that server and
# prints its code, and Join takes the code. Two headless Chrome windows run the
# exported game: one hosts, the other joins by the code, both play with two
# squares, and the square the joiner walks moves in the host's window.
#
# The game is exported from a copy with two additions a test needs and a game
# does not: a Web export preset, and an autoload that reports what the game
# shows on the browser console (web_probe.gd; it reads the generated probes,
# kept in this export with ODIN_EXPORT_PROBES=1).
#
# Prints KITBOOT_WEB_OK on a verified two-browser run, or KITBOOT_WEB_BUNDLED
# when the build and export succeeded but the browser step was skipped (no
# node, Chrome or puppeteer). Run inside the Nix dev shell:
#   nix develop --command bash tests/kitboot/web_default_flow.sh
# ----------------------------------------------------------------------------
set -uo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
export ODIN_GODOT_ROOT="$ROOT"
: "${GODOT:=/Applications/Godot.app/Contents/MacOS/Godot}"
HERE="$ROOT/tests/kitboot"
PORT="${PORT:-$(( (RANDOM % 4000) + 9080 ))}"
SIGPORT="${SIGPORT:-$(( (RANDOM % 4000) + 13080 ))}"
work="$(mktemp -d)"
PROJ="$work/project"
echo "web default flow artifacts: $work"

python3 - "$ROOT" "$PROJ" <<'PY'
from pathlib import Path
import shutil, sys

root, project = Path(sys.argv[1]), Path(sys.argv[2])
shutil.copytree(root / "examples/hello_net", project,
                ignore=shutil.ignore_patterns(".godot", "bin", "*.gen.odin", "*.uid", "*.import", ".runlogs",
                                              "run.sh", "*_test.gd", "README.md", "out"))
shutil.copy2(root / "tests/kitboot/web_probe.gd", project / "web_probe.gd")
preset = (root / "examples/coop_arena/export_presets.cfg").read_text()
lines = ['export_path="out/index.html"' if line.startswith("export_path=") else line for line in preset.splitlines()]
(project / "export_presets.cfg").write_text("\n".join(lines) + "\n")
settings = (project / "project.godot").read_text()
assert "[autoload]" not in settings
(project / "project.godot").write_text(settings + '\n[autoload]\n\nWebProbe="*res://web_probe.gd"\n')
PY

set -e
export ODIN_EXPORT_PROBES=1
bash "$ROOT/build/build_web.sh" "$PROJ" >"$work/build_web.log" 2>&1 || { tail -20 "$work/build_web.log"; echo "KITBOOT_WEB_FAIL: the web build failed"; exit 1; }
bash "$ROOT/build/build_scripts.sh" "$PROJ" >"$work/build.log" 2>&1 || { tail -20 "$work/build.log"; echo "KITBOOT_WEB_FAIL: the native build failed"; exit 1; }
mkdir -p "$PROJ/out"
GODOT="$GODOT" bash "$ROOT/build/import_project.sh" "$PROJ" >"$work/import.log" 2>&1 || { tail -20 "$work/import.log"; echo "KITBOOT_WEB_FAIL: the import failed"; exit 1; }
"$GODOT" --headless --path "$PROJ" --export-release "Web" "$PROJ/out/index.html" >"$work/export.log" 2>&1 || true
if [[ ! -f "$PROJ/out/libodin_godot.wasm" || ! -f "$PROJ/out/index.side.wasm" ]]; then
	tail -20 "$work/export.log"
	echo "KITBOOT_WEB_FAIL: the export did not bundle the extension's wasm"
	exit 1
fi
echo "web export bundled: libodin_godot.wasm + index.side.wasm"
set +e

CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
if ! command -v node >/dev/null 2>&1 || [[ ! -x "$CHROME" ]]; then
	echo "KITBOOT_WEB_BUNDLED: browser step skipped (no node and/or Chrome at \$CHROME)."
	exit 0
fi
# Reuse tests/web's puppeteer-core + ws install; the driver resolves them from beside itself.
if [[ ! -d "$HERE/node_modules/puppeteer-core" || ! -d "$HERE/node_modules/ws" ]]; then
	if [[ -d "$ROOT/tests/web/node_modules/puppeteer-core" && -d "$ROOT/tests/web/node_modules/ws" ]]; then
		ln -sfn "$ROOT/tests/web/node_modules" "$HERE/node_modules"
	else
		echo "KITBOOT_WEB_BUNDLED: browser step skipped (no puppeteer-core + ws under tests/web/node_modules)."
		exit 0
	fi
fi

node "$ROOT/tests/webrtc/signal_server.mjs" "$SIGPORT" >"$work/signal.log" 2>&1 &
SIG=$!
bash "$ROOT/tests/web/serve.sh" "$PROJ/out" "$PORT" >/dev/null 2>&1 &
SRV=$!
trap 'kill $SIG $SRV 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -s -o /dev/null "http://127.0.0.1:$PORT/index.html" && break; sleep 0.5; done
for _ in $(seq 1 20); do grep -q "listening on" "$work/signal.log" 2>/dev/null && break; sleep 0.25; done

for try in 1 2; do
	echo "==> two browsers, attempt $try (signaling ws://127.0.0.1:$SIGPORT)"
	if CHROME="$CHROME" node "$HERE/web_default_flow.mjs" "http://127.0.0.1:$PORT/index.html" "ws://127.0.0.1:$SIGPORT" | tee "$work/drive_$try.log" | tail -60; then
		if grep -q "KITBOOT_WEB_BROWSER_VERDICT: GREEN" "$work/drive_$try.log"; then
			echo "KITBOOT_WEB_OK"
			exit 0
		fi
	fi
done
echo "KITBOOT_WEB_FAIL: the default session flow did not host and join in two browsers"
echo "  --- signaling log ---"; tail -n 20 "$work/signal.log" 2>/dev/null | sed 's/^/    /'
exit 1
