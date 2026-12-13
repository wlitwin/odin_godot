#!/usr/bin/env bash
# Build the FULL odin_godot extension (core + godot binding + the project's compiled
# scripts) into ONE Emscripten SIDE_MODULE wasm for the Godot web/wasm target.
#
# Unlike the native build (a stable core dll + a swappable scripts dll loaded via
# dlopen), the browser has no dynamic loader we control and no compiler: everything is
# linked AOT into a single side module. The build root is the project's `scripts`
# package; a generated wasm32-only file (`odin_godot_web_wasm32.odin`) force-imports the
# `core` package so its `@(export) odin_godot_init` entry + all registration code link
# in alongside the scripts. `-define:ODIN_GODOT_WEB=true` selects the in-module manifest
# path (no dlopen) and excludes the editor/export + hot-reload code.
#
# Usage: build_web.sh [PROJECT_DIR] [SCRIPTS_DIR] [OUT_WASM]
#   defaults: PROJECT_DIR=tests/web  SCRIPTS_DIR=<proj>/scripts  OUT=<proj>/bin/libodin_godot.wasm
#
# PROBES: the generated test probe methods (probe_<kind>_*) are left out of the wasm.
# ODIN_EXPORT_PROBES=1 (env) keeps them for a test that drives the web export; set it
# for the Godot export command too, because the export plugin rebuilds this wasm.
#
# Run inside the Nix dev shell:
#   nix develop --command bash -c 'bash build/build_web.sh'
#
# EMSCRIPTEN VERSION: Godot 4.8's web templates were built with emscripten 6.0.12.
# A module linked with the dev shell's emscripten (6.0.9) also loads and runs in the
# browser against that engine: with `-sSUPPORT_LONGJMP=wasm` the longjmp ABI is
# self-contained in the wasm and the dylink format is cross-compatible. 6.0.12 is the
# exact match (use `EMCC=/path/to/6.0.12/emcc bash build/build_web.sh` to pin it, e.g.
# an emsdk install). Emscripten 5 is too old: its module plays, but a threaded export
# hangs when the whole engine quits.
set -euo pipefail
# Toolchain binaries. Both are overridable so a caller that resolved absolute paths (the
# editor's export plugin, which can't rely on `odin`/`emcc` being on the editor's PATH when
# it's launched from Finder/Steam) can pass them through as `ODIN=...`/`EMCC=...`.
# (ODIN's default + the shared helpers come from build/common.sh, sourced below.)
EMCC="${EMCC:-emcc}"
# Odin optimization for the wasm object. Default none (fast dev/test builds); the editor's
# export plugin forwards `odin_godot/export_optimization` as ODIN_EXPORT_OPT (default speed)
# so a shipped web build is optimized. emcc's own -O2 (below) still runs regardless.
OPT="${ODIN_EXPORT_OPT:-none}"

# Repo/addon root: derive from THIS script's location (build/ -> root), overridable via
# ODIN_GODOT_ROOT. (Never hardcode a checkout path — this script ships inside the addon and
# runs on machines that have never seen the maintainer's filesystem.)
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
# Shared helpers (ODIN, ODIN_GD_ATTRS, build_scriptgen/run_scriptgen, cleanup registry).
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
PROJ="${1:-$ROOT/tests/web}"
SCRIPTS="${2:-$PROJ/scripts}"
OUT="${3:-$PROJ/bin/libodin_godot.wasm}"
# The wasm is only ever loaded by a web export, so this is an export build: generated
# test probes stay out unless ODIN_EXPORT_PROBES=1 (see odin_gd_export_probes in common.sh).
odin_gd_export_probes build_web.sh
odin_gd_toolchain_resolve "$PROJ" web "$SCRIPTS"

# Godot passes the active preset's mode during export. Direct builds use the
# project's Web preset(s), so a normal thread toggle needs no second setting.
WEB_MEMORY_ARGS=()
if [[ -n "${BOX3D_WEB_ARCHIVE:-}" ]]; then WEB_MEMORY_ARGS+=(--box3d); fi
WEB_THREADS="$(python3 "$ROOT/build/web_memory.py" "$PROJ" ${WEB_MEMORY_ARGS[@]+"${WEB_MEMORY_ARGS[@]}"})"
WEB_ODIN_FLAGS=()
WEB_LINK_FLAGS=()
if [[ "$WEB_THREADS" == 1 ]]; then
    WEB_ODIN_FLAGS=(-target-features:atomics,bulk-memory)
    WEB_LINK_FLAGS=(-pthread)
fi

mkdir -p "$(dirname "$OUT")"

# Preflight: a web build needs Emscripten. Fail FAST with an actionable message instead of
# dying deep in the emcc link. Godot 4.8's web templates were built with emscripten 6.0.12
# (an exact match is most reliable; 6.0.9 also works, see the header note).
if ! command -v "$EMCC" >/dev/null 2>&1; then
    echo "build_web.sh: Emscripten '$EMCC' not found." >&2
    echo "  Web export compiles the extension to wasm with emcc. Install the Emscripten SDK" >&2
    echo "  (https://emscripten.org/docs/getting_started/downloads.html) and activate 6.0.12" >&2
    echo "  to match Godot 4.8's web templates, then either put emcc on PATH or pass it:" >&2
    echo "    EMCC=/path/to/emsdk/upstream/emscripten/emcc bash build/build_web.sh $PROJ" >&2
    echo "  In the editor, set the 'odin_godot/emcc_bin' project setting to that path." >&2
    exit 1
fi

# Actionable failure when there are no scripts to compile (mirrors build_scripts.sh): the
# wasm is the project's scripts + the engine core AOT-linked together, so an empty scripts
# dir means there's nothing to export. Point the user at the bundled starter.
if [ ! -d "$SCRIPTS" ] || [ -z "$(ls "$SCRIPTS"/*.odin 2>/dev/null)" ]; then
    echo "build_web.sh: no Odin scripts found at '$SCRIPTS'." >&2
    echo "  Your .odin gameplay code (plus the required boot.odin) goes in a scripts/ folder." >&2
    echo "  Quick start: cp -r \"$ROOT/template/scripts\" \"$PROJ/scripts\", then re-run." >&2
    exit 1
fi

# Optional real Box3D AOT profile. A desktop DSO is never substituted for a Wasm
# archive. Core and every compiled script share this one checked backend/domain.
BOX3D_WEB_FLAGS=()
BOX3D_WEB_FIELDS=()
if [ -n "${BOX3D_WEB_ARCHIVE:-}" ]; then
    BOX3D_WEB_PROFILE_DIR="$(mktemp -d)"
    odin_gd_cleanup_on_exit "$BOX3D_WEB_PROFILE_DIR"
    python3 "$ROOT/build/box3d_profile.py" --web-archive "$BOX3D_WEB_ARCHIVE" \
        --repo "$ROOT" --state "$BOX3D_WEB_PROFILE_DIR/input.json"
    while IFS= read -r field; do BOX3D_WEB_FIELDS+=("$field"); done < <(
        python3 - "$BOX3D_WEB_PROFILE_DIR/input.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
for name in ['source_archive','build','backend_target']: print(d[name])
PY
    )
    if [ "${#BOX3D_WEB_FIELDS[@]}" -ne 3 ]; then
        echo 'build_web.sh: invalid Box3D profile fields' >&2
        exit 1
    fi
    BOX3D_WEB_FLAGS=(-define:BOX3D_HOST_ENABLED=true -define:BOX3D_REQUIRE_DOMAIN=true
        "-define:BOX3D_LIBRARY=${BOX3D_WEB_FIELDS[0]}"
        "-define:BOX3D_EXPECTED_BUILD=sha256:${BOX3D_WEB_FIELDS[1]}"
        "-define:BOX3D_EXPECTED_TARGET=sha256:${BOX3D_WEB_FIELDS[2]}")
    while IFS= read -r value; do BOX3D_WEB_FLAGS+=("$value"); done < <(
        python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["odin_capacity_flags"]))' "$BOX3D_WEB_PROFILE_DIR/input.json"
    )
    python3 "$ROOT/build/box3d_capacity.py" --manifest "$BOX3D_WEB_PROFILE_DIR/input.json" --install-authoring "$PROJ"
fi

# Preflight: catch imports of core packages that do NOT exist on the wasm target BEFORE
# the compiler spews cryptic "Undeclared name: _read_directory_iterator"-style errors
# from inside Odin's own core library. Each hit is reported file:line with the portable
# alternative. Files excluded from wasm builds by Odin's filename platform gates
# (foo_darwin.odin etc.) are skipped; `when ODIN_OS == ...` gating is invisible to this
# scan, so ODIN_WEB_PREFLIGHT=0 skips it for code you know is unreachable on web.
if [[ "${ODIN_WEB_PREFLIGHT:-1}" != "0" ]]; then
    SCAN_DIRS=("$SCRIPTS")
    [ -d "$PROJ/modules" ] && SCAN_DIRS+=("$PROJ/modules")
    # The shared vocabulary tree links into the same wasm as the modules that import it.
    [ -d "$PROJ/shared" ] && SCAN_DIRS+=("$PROJ/shared")
    BAD_IMPORTS="$(
        find "${SCAN_DIRS[@]}" -name '*.odin' \
            ! -name '*.gen.odin' \
            ! -name '*_windows.odin' ! -name '*_darwin.odin' ! -name '*_linux.odin' \
            ! -name '*_freebsd.odin' ! -name '*_openbsd.odin' ! -name '*_netbsd.odin' \
            ! -name '*_haiku.odin' ! -name '*_amd64.odin' ! -name '*_arm64.odin' \
            ! -name '*_i386.odin' ! -name '*_riscv64.odin' \
            -print0 2>/dev/null |
        xargs -0 grep -nE '^[[:space:]]*(@\(require\)[[:space:]]*)?import([[:space:]]+[A-Za-z_][A-Za-z0-9_]*)?[[:space:]]+"core:(os|os/os2|dynlib|thread|net|sys/[^"]*)"' 2>/dev/null || true
    )"
    if [ -n "$BAD_IMPORTS" ]; then
        echo "build_web.sh: scripts import core packages that do not exist on the wasm target:" >&2
        echo "$BAD_IMPORTS" | sed 's/^/  /' >&2
        cat >&2 <<'EOM'
  These compile natively but have no wasm implementation, so the web build would fail
  with cryptic "Undeclared name: ..." errors from inside Odin's core library. Portable
  routes (docs/exporting.md, web section):
    core:os / core:os/os2  -> engine calls: gd.singleton_os() + gd.os_get_environment(...);
                              files via gd.File_Access
    core:net               -> engine networking: HTTPRequest / WebSocketPeer / WebRTC
    core:thread            -> no OS threads in the web side module
    core:dynlib            -> no dynamic loading on web
    core:sys/*             -> platform-specific by definition
  If an import really is unreachable on web (e.g. inside `when ODIN_OS == .Darwin`),
  re-run with ODIN_WEB_PREFLIGHT=0.
EOM
        exit 1
    fi
fi

# 1. Build the scriptgen preprocessor to a writable TEMP dir (never into the addon, which may
#    be read-only when installed under res://addons/). SGEN_BIN env reuses a prebuilt one.
build_scriptgen

# 2. Generate the odin_godot_scripts.gen.odin artifact beside the authored sources — for the main scripts dir
#    AND each optional res://modules/<name> script module (multi-module spike). On web all
#    modules link into this ONE side module: the compose file below @(require)-imports each
#    module package, and web_startup's @(init) chain runs their registrations too.
run_scriptgen "$SCRIPTS" "$PROJ"
MODULE_IMPORT_LINES=""
if [ -d "$PROJ/modules" ]; then
    if [ "$SCRIPTS" != "$PROJ/scripts" ]; then
        echo "build_web.sh: WARNING: modules/ present but SCRIPTS ($SCRIPTS) is not \$PROJ/scripts — module compose skipped" >&2
    else
        for mdir in "$PROJ/modules"/*/; do
            mdir="${mdir%/}"
            mname="$(basename "$mdir")"
            [ -z "$(ls "$mdir"/*.odin 2>/dev/null)" ] && continue
            run_scriptgen "$mdir" "$PROJ"
            MODULE_IMPORT_LINES="$MODULE_IMPORT_LINES@(require) import mod_$mname \"../modules/$mname\"
"
        done
    fi
fi

# 3. Emit the wasm-only compose file that pulls `core` into the scripts build. Named
#    *_wasm32.odin so Odin's arch-gated file selection keeps it OUT of native builds.
#    It only needs to exist DURING the odin build below, so it is removed on exit —
#    otherwise Godot's filesystem scanner claims it as a project script and users end
#    up committing a build artifact.
PKG="$(grep -h -m1 '^package ' "$SCRIPTS"/*.odin | head -1 | awk '{print $2}')"
if [[ -z "$PKG" ]]; then
    echo "build_web.sh: could not determine scripts package name" >&2
    exit 1
fi
odin_gd_cleanup_on_exit "$SCRIPTS/odin_godot_web_wasm32.odin"
cat > "$SCRIPTS/odin_godot_web_wasm32.odin" <<EOF
package $PKG

// GENERATED by build/build_web.sh — wasm32-only. Forces the core GDExtension (its
// @(export) odin_godot_init entry + all registration) to link into this module
// alongside the scripts. Excluded from native builds by the _wasm32 filename gate.
@(require) import core "godot:core"
$MODULE_IMPORT_LINES
EOF

# 4. Odin -> wasm object. Freestanding wasm32, PIC (required: SIDE_MODULE data
#    relocations), object mode, no entry point, ODIN_GODOT_WEB define. The object is an
#    intermediate — keep it in a temp dir (cleaned on exit), not in the project's bin/.
#    `SCRIPT_BUILD_FLAGS` (env, optional) forwards extra odin flags, matching the
#    native/export/cross script builds.
OBJ_DIR="$(mktemp -d)"
odin_gd_cleanup_on_exit "$OBJ_DIR"
ODIN_OBJ="$OBJ_DIR/$(basename "${OUT%.wasm}").wasm.o"
"$ODIN" build "$SCRIPTS" \
    -collection:godot="$ROOT" \
    -target:freestanding_wasm32 \
    -build-mode:obj \
    -o:"$OPT" \
    -no-entry-point \
    -reloc-mode:pic \
    -define:ODIN_GODOT_WEB=true \
    ${WEB_ODIN_FLAGS[@]+"${WEB_ODIN_FLAGS[@]}"} \
    ${BOX3D_WEB_FLAGS[@]+"${BOX3D_WEB_FLAGS[@]}"} \
    ${ODIN_GD_ATTRS[@]+"${ODIN_GD_ATTRS[@]}"} \
    -out:"$ODIN_OBJ" \
    ${SCRIPT_BUILD_FLAGS:-}

# 5. Object -> Emscripten SIDE_MODULE. -sSUPPORT_LONGJMP=wasm matches the binding's
#    setjmp/longjmp -> invoke_* ABI. The entry symbol odin_godot_init is exported via
#    its Odin @(export) attribute. Link in a unique staging directory beside $OUT, then
#    publish atomically (same invariant/cleanup contract as atomic_odin_dll).
WASM_BASE="$(basename "${OUT%.wasm}")"
odin_gd_prune_stale_stages "$(dirname "$OUT")" "$WASM_BASE"
WASM_STAGE="$(mktemp -d "$(dirname "$OUT")/.$WASM_BASE.build.$$.XXXXXX")"
TMP_WASM="$WASM_STAGE/$(basename "$OUT")"
odin_gd_cleanup_on_exit "$WASM_STAGE"
if [ "${#BOX3D_WEB_FLAGS[@]}" -ne 0 ]; then
    python3 "$ROOT/build/box3d_web_link.py" --emcc "$EMCC" --object "$ODIN_OBJ" \
        --archive "${BOX3D_WEB_FIELDS[0]}" \
        --manifest "$(dirname "${BOX3D_WEB_FIELDS[0]}")/build-manifest.json" --out "$TMP_WASM"
    mv -f "${TMP_WASM%.wasm}.box3d-link.json" "${OUT%.wasm}.box3d-link.json"
else
    "$EMCC" "$ODIN_OBJ" \
        ${WEB_LINK_FLAGS[@]+"${WEB_LINK_FLAGS[@]}"} \
        -sSIDE_MODULE=1 \
        -sSUPPORT_LONGJMP=wasm \
        -O2 \
        -o "$TMP_WASM"
fi
mv -f "$TMP_WASM" "$OUT"
rm -rf "$WASM_STAGE"

echo "build_web.sh: built $OUT (thread support=$WEB_THREADS)"
file "$OUT" || true
odin_gd_toolchain_remember "$PROJ" web "$SCRIPTS"
