# build/common.sh — shared helpers for the odin_godot bash build scripts.
#
# SOURCED (not executed) by build/build_scripts.sh, build/build_web.sh,
# build/build_export_scripts.sh, build/build_cross.sh, build/build_phase{2,3}.sh and
# core/build.sh. Callers must set ROOT (the `godot:` collection root) BEFORE calling
# any helper; everything else defaults here. Written to run on macOS's stock bash 3.2
# too (the addon ships these scripts to machines without Nix), hence the
# `${arr[@]+"${arr[@]}"}` empty-array expansions.

# The `odin` compiler. Overridable via env so callers that resolved an absolute compiler
# path (e.g. the editor reload-on-save coordinator or the export plugin, which can't rely
# on `odin` being on the editor's PATH when launched from Finder/Steam) can pass it
# through as `ODIN=/abs/path/to/odin`.
ODIN="${ODIN:-odin}"
_ODIN_GD_BUILD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# A successful project build remembers local tools/backends under .godot so
# later editor/CLI/export invocations need no inherited development-shell PATH.
# Optional arguments after the target name are script folders the build compiles
# besides res://scripts and res://modules/*. A Box3D backend applies only when one
# of the project's script folders imports godot:box3d.
_odin_gd_toolchain_scripts() {
    local folder
    _ODIN_GD_TOOLCHAIN_SCRIPTS=()
    for folder in "$@"; do _ODIN_GD_TOOLCHAIN_SCRIPTS+=(--scripts "$folder"); done
}

odin_gd_toolchain_resolve() {
    local project="$1" target="$2" resolved value fields=()
    shift 2
    _odin_gd_toolchain_scripts "$@"
    _ODIN_GD_PYTHON="${ODIN_GODOT_PYTHON:-}"
    if [[ -z "$_ODIN_GD_PYTHON" && -f "$project/.godot/odin_godot/toolchain/python3" ]]; then
        IFS= read -r _ODIN_GD_PYTHON < "$project/.godot/odin_godot/toolchain/python3" || true
        [[ -x "$_ODIN_GD_PYTHON" ]] || _ODIN_GD_PYTHON=""
    fi
    if [[ -z "$_ODIN_GD_PYTHON" ]]; then _ODIN_GD_PYTHON="$(command -v python3 || true)"; fi
    if [[ -z "$_ODIN_GD_PYTHON" ]]; then
        echo "Odin setup: Python 3 was not found. Build once from the toolchain shell or set ODIN_GODOT_PYTHON." >&2
        return 1
    fi
    export PATH="$(dirname "$_ODIN_GD_PYTHON"):$PATH"
    resolved="$(ODIN="$ODIN" EMCC="${EMCC:-}" "$_ODIN_GD_PYTHON" "$_ODIN_GD_BUILD_DIR/toolchain.py" "$project" \
        --target "$target" --root "$ROOT" \
        ${_ODIN_GD_TOOLCHAIN_SCRIPTS[@]+"${_ODIN_GD_TOOLCHAIN_SCRIPTS[@]}"})" || return $?
    while IFS= read -r value; do fields+=("$value"); done <<< "$resolved"
    ODIN="${fields[0]}"
    if [[ -n "${fields[1]:-}" ]]; then EMCC="${fields[1]}"; fi
    if [[ "$target" == web ]]; then
        BOX3D_WEB_ARCHIVE="${fields[2]:-}"
    else
        BOX3D_NATIVE_LIBRARY="${fields[2]:-}"
    fi
}

odin_gd_toolchain_remember() {
    local project="$1" target="$2"
    shift 2
    _odin_gd_toolchain_scripts "$@"
    ODIN="$ODIN" EMCC="${EMCC:-}" BOX3D_NATIVE_LIBRARY="${BOX3D_NATIVE_LIBRARY:-}" \
        BOX3D_WEB_ARCHIVE="${BOX3D_WEB_ARCHIVE:-}" \
        "$_ODIN_GD_PYTHON" "$_ODIN_GD_BUILD_DIR/toolchain.py" "$project" --target "$target" --remember --root "$ROOT" \
        ${_ODIN_GD_TOOLCHAIN_SCRIPTS[@]+"${_ODIN_GD_TOOLCHAIN_SCRIPTS[@]}"}
}

# The custom-attribute flags EVERY scripts build (native dll, wasm object, cross object)
# needs so authors can mark procs with @(gd_method) / @(gd_connect) / @(gd_rpc) /
# @(gd_command) — the codegen markers scriptgen consumes.
# KEEP IN SYNC with:
#   - build/build_scripts.ps1  (the Windows-native build hardcodes the same five flags)
#   - core/diag/diag.odin      (the in-editor `odin check` diagnostics pass hardcodes them
#                               so @(gd_*) attributes don't produce phantom errors)
#   - core/export_plugin.odin  (the generated ols.json checker_args)
ODIN_GD_ATTRS=(-custom-attribute:gd_method -custom-attribute:gd_connect -custom-attribute:gd_rpc -custom-attribute:gd_command -custom-attribute:gd_interaction -custom-attribute:gd_tick -custom-attribute:gd_input -custom-attribute:gd_sample -custom-attribute:gd_step -custom-attribute:gd_event -custom-attribute:gd_hook -custom-attribute:gd_message)

# Host shared-library extension for NATIVE builds (cross builds pick their own — see
# build/build_cross.sh). Windows native builds use build_scripts.ps1, not these scripts.
case "$(uname -s)" in
    Darwin) DLL_EXT="dylib" ;;
    *)      DLL_EXT="so" ;;
esac

# ----------------------------------------------------------------------------
# Cleanup registry. bash keeps only ONE EXIT trap, so scripts must not set their own
# `trap … EXIT` after sourcing this file — register paths here instead.
# ----------------------------------------------------------------------------
_ODIN_GD_CLEANUP=()
odin_gd_cleanup_on_exit() { _ODIN_GD_CLEANUP+=("$@"); }
_odin_gd_do_cleanup() {
    local p
    for p in ${_ODIN_GD_CLEANUP[@]+"${_ODIN_GD_CLEANUP[@]}"}; do
        rm -rf "$p"
    done
}
trap _odin_gd_do_cleanup EXIT

# Remove staging directories abandoned by a process that no longer exists. Every helper
# names its stages `.<base>.build.<pid>.*`; a live producer is never touched, while an
# editor/compiler killed too abruptly to run EXIT cleanup does not leak artifacts forever.
odin_gd_prune_stale_stages() {
    local dir="$1" base="$2" stage tail pid
    for stage in "$dir/.$base.build."*; do
        [[ -d "$stage" ]] || continue
        tail="${stage##*/.$base.build.}"
        pid="${tail%%.*}"
        case "$pid" in
            ''|*[!0-9]*) continue ;;
        esac
        if kill -0 "$pid" 2>/dev/null; then
            continue
        fi
        rm -rf "$stage"
    done
}

# ----------------------------------------------------------------------------
# odin_build_filtered <odin build args...> — run `odin build`, and on SUCCESS strip
# the wall of benign dsymutil warnings that otherwise makes every first macOS build
# look half-broken. `-use-single-module` (and Odin's per-symbol object stabs on any
# -debug build) leaves dsymutil unable to find runtime helpers it inlined out of the
# final image, so it warns once each — over a thousand lines of
#   warning: (arm64)  could not find symbol '_runtime::...' in object file '...'
# that mean nothing and bury any real message. We capture stderr and, ONLY when the
# build SUCCEEDS, drop exactly that one line shape; a FAILED build passes its stderr
# through verbatim (a genuine compile/link error is NEVER hidden) and returns odin's
# exit code so callers under `set -e` abort exactly as before.
# macOS-only cosmetic — no mirror needed in build_scripts.ps1 (Windows has no dsymutil).
# ----------------------------------------------------------------------------
odin_build_filtered() {
    local errf rc=0
    errf="$(mktemp)"
    odin_gd_cleanup_on_exit "$errf"
    "$ODIN" build "$@" 2>"$errf" || rc=$?
    if [[ "$rc" != "0" ]]; then
        cat "$errf" >&2
    else
        grep -vE "^warning: \([a-z0-9_]+\)  ?could not find symbol '.*' in object file '.*'\$" "$errf" >&2 || true
    fi
    rm -f "$errf"
    return "$rc"
}

# ----------------------------------------------------------------------------
# build_scriptgen — build the //gd: codegen preprocessor and set SGEN to its path.
#
# Builds to a writable user cache, NEVER into the addon: when odin_godot is installed
# under res://addons/ that dir may be read-only (and shouldn't collect build artifacts
# or leak a binary into res:// that the exporter would pack). The content-addressed key
# covers the host/compiler binary + version and every scriptgen/godot:decl source, so a
# hit is safe across projects while edits/toolchain changes rebuild automatically.
#
# SGEN_BIN (env): if set to an executable, use it as-is and SKIP the rebuild — a test
# runner can still provide and fan out an explicit binary.
# ----------------------------------------------------------------------------
_odin_gd_sha256_stdin() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 | awk '{print $1}'
    elif command -v sha256sum >/dev/null 2>&1; then
        sha256sum | awk '{print $1}'
    else
        return 1
    fi
}

build_scriptgen() {
    if [[ -n "${SGEN_BIN:-}" && -x "${SGEN_BIN}" ]]; then
        SGEN="$SGEN_BIN"
        echo "common.sh: using prebuilt scriptgen (SGEN_BIN=$SGEN)"
        return 0
    fi

    local compiler_path compiler_version key cache_base cache_dir candidate_dir candidate src rel
    compiler_path="$(command -v "$ODIN" 2>/dev/null || true)"
    [[ -n "$compiler_path" ]] || compiler_path="$ODIN"
    compiler_version="$("$ODIN" version 2>&1)"

    # Paths are included relative to ROOT, followed by their bytes. `decl` is the only
    # godot: package scriptgen imports; compiler-bundled core packages are pinned by the
    # exact compiler binary digest in the same stream.
    key="$({
        printf 'odin_godot-scriptgen-cache-v1\0'
        printf 'host=%s/%s\0' "$(uname -s)" "$(uname -m)"
        printf 'compiler-path=%s\0compiler-version=%s\0' "$compiler_path" "$compiler_version"
        printf 'compiler-bytes\0'
        cat "$compiler_path"
        find "$ROOT/scriptgen" "$ROOT/decl" -type f -name '*.odin' -print | LC_ALL=C sort |
            while IFS= read -r src; do
                rel="${src#"$ROOT"/}"
                printf '\0source=%s\0' "$rel"
                cat "$src"
            done
    } | _odin_gd_sha256_stdin)" || key=""

    # A minimal host without a SHA-256 utility still works; it simply gets the old
    # per-invocation temp build rather than an unsafely keyed cache entry.
    if [[ -z "$key" ]]; then
        cache_dir="$(mktemp -d)"
        odin_gd_cleanup_on_exit "$cache_dir"
        SGEN="$cache_dir/scriptgen"
        odin_build_filtered "$ROOT/scriptgen" \
            -collection:godot="$ROOT" \
            -out:"$SGEN" \
            -debug
        return 0
    fi

    if [[ -n "${ODIN_GODOT_TOOL_CACHE_DIR:-}" ]]; then
        cache_base="$ODIN_GODOT_TOOL_CACHE_DIR"
    elif [[ -n "${XDG_CACHE_HOME:-}" ]]; then
        cache_base="$XDG_CACHE_HOME/odin_godot"
    else
        cache_base="${TMPDIR:-/tmp}/odin_godot-tools-${UID:-user}"
    fi
    cache_dir="$cache_base/scriptgen/$key"
    SGEN="$cache_dir/scriptgen"
    if [[ -x "$SGEN" ]]; then
        echo "common.sh: scriptgen cache hit ($key)"
        return 0
    fi

    mkdir -p "$cache_dir"
    chmod 700 "$cache_dir" 2>/dev/null || true
    odin_gd_prune_stale_stages "$cache_dir" "scriptgen"
    candidate_dir="$(mktemp -d "$cache_dir/.scriptgen.build.$$.XXXXXX")"
    candidate="$candidate_dir/scriptgen"
    odin_gd_cleanup_on_exit "$candidate_dir"
    # -debug is cheap for a small host tool and makes a scriptgen crash debuggable.
    local build_rc=0
    odin_build_filtered "$ROOT/scriptgen" \
        -collection:godot="$ROOT" \
        -out:"$candidate" \
        -debug || build_rc=$?
    if [[ "$build_rc" != "0" ]]; then
        rm -rf "$candidate_dir"
        return "$build_rc"
    fi
    # Another build of the same key may have published while this one compiled. Its
    # binary is the same program, so keep it and drop this candidate.
    if [[ -x "$SGEN" ]]; then
        rm -rf "$candidate_dir"
        echo "common.sh: scriptgen cache hit ($key)"
        return 0
    fi
    # Publish the primary artifact first. If that move cannot replace the cache entry,
    # its matching old symbols remain untouched too.
    mv -f "$candidate" "$SGEN"
    # A successful build which emitted no symbols invalidates an older cached sidecar.
    rm -rf "$SGEN.dSYM"
    if [[ -d "$candidate.dSYM" ]]; then
        # A directory cannot be replaced atomically. When two builds reach this point
        # together, the second `mv` finds the first one's symbols in place and would
        # nest its own inside them or fail; either set of symbols fits the binary, so
        # the loser's are dropped.
        mv -f "$candidate.dSYM" "$SGEN.dSYM" 2>/dev/null || true
        rm -rf "$SGEN.dSYM/$(basename "$candidate.dSYM")"
    fi
    chmod 700 "$SGEN"
    rm -rf "$candidate_dir"
    echo "common.sh: cached scriptgen ($key)"
}

# ----------------------------------------------------------------------------
# Generated test probes. For every game class with a kboot.Boot field and `entity=`
# kinds, scriptgen adds the methods probe_<kind>_count, probe_my_<kind> and one
# probe_<kind>_<field> per replicated scalar field, which test drivers call to read
# replicated state. run_scriptgen generates them while _ODIN_GD_PROBES is 1, the
# value development and editor builds keep. Export builds (build_export_scripts.sh,
# build_web.sh, build_cross.sh) call odin_gd_export_probes, which reads ODIN_EXPORT_PROBES:
#   unset or 0  leave the probes out of the exported game (passes -no-probes)
#   1           keep them, for a test that drives an exported build
# Any other value is an error, so a misspelled opt-in fails the build instead of
# producing an export the test cannot probe. Hand-written probe_* procs are ordinary
# @(gd_method)s and are compiled into every build.
# ----------------------------------------------------------------------------
_ODIN_GD_PROBES=1
odin_gd_export_probes() {
    local caller="$1"
    case "${ODIN_EXPORT_PROBES:-0}" in
        0)
            _ODIN_GD_PROBES=0
            ;;
        1)
            _ODIN_GD_PROBES=1
            echo "$caller: ODIN_EXPORT_PROBES=1, generated test probes are included in this export build" >&2
            ;;
        *)
            echo "$caller: ODIN_EXPORT_PROBES must be 0 or 1 (got '$ODIN_EXPORT_PROBES')" >&2
            return 2
            ;;
    esac
}

# run_scriptgen <scripts_dir> [project_dir] — emit the one odin_godot_scripts.gen.odin
# (plus the guard and boot shims) beside the authored sources. The optional project root
# gives every generated class its canonical res:// source identity.
# -godot:<root> lets scriptgen resolve nested `using` bundles imported from godot:kit/*
# (nested-replicate-fields Phase 2) — the same collection root the binding compiles against.
# -no-probes is added when the build excludes generated test probes (see above).
run_scriptgen() {
    local options=(-godot:"$ROOT")
    if [[ $# -ge 2 && -n "$2" ]]; then
        options+=(-project:"$2")
    fi
    if [[ "$_ODIN_GD_PROBES" == "0" ]]; then
        options+=(-no-probes)
    fi
    "$SGEN" "$1" "${options[@]}"
}

# authored_sources_fingerprint <scripts_dir> — a deterministic, path-aware digest of
# compiler-authored inputs. Build scripts use it as a transaction fence around
# scriptgen+compile: if a save/delete lands mid-build, regenerate and retry rather than
# surfacing a transient stale-generated-code failure. Empty means SHA-256 unavailable.
authored_sources_fingerprint() {
    local dir="$1" src rel
    {
        find "$dir" \
            \( -type d \( -name '.*' -o -name bin \) -prune \) -o \
            \( -type f -name '*.odin' ! -name '*.gen.odin' -print \) |
            LC_ALL=C sort |
            while IFS= read -r src; do
                rel="${src#"$dir"/}"
                printf 'source=%s\0' "$rel"
                # A delete between find and cat is itself a fingerprint change, not a
                # reason for this observation pass to abort.
                if ! cat "$src" 2>/dev/null; then
                    printf '\0missing-during-scan\0'
                fi
            done
    } | _odin_gd_sha256_stdin
}

# ----------------------------------------------------------------------------
# lex_norm_path <path> — normalize `.`/`..` segments PURELY LEXICALLY (no filesystem
# access, so a target that doesn't exist still normalizes). The bash twin of
# scriptgen's resolve_lexical; input must be absolute.
# ----------------------------------------------------------------------------
lex_norm_path() {
    local rest="$1" out="" seg
    while [[ -n "$rest" ]]; do
        seg="${rest%%/*}"
        if [[ "$rest" == */* ]]; then rest="${rest#*/}"; else rest=""; fi
        case "$seg" in
            ''|.) ;;
            ..)   out="${out%/*}" ;;
            *)    out="$out/$seg" ;;
        esac
    done
    echo "$out"
}

# ----------------------------------------------------------------------------
# check_module_isolation <scripts_dir>
#
# HARD RULE: no imports between script modules. Odin happily compiles a relative
# `import "../other_module"` — but a package imported by two script dlls duplicates its
# package GLOBALS per dll (the shared blackboard would silently fork). So a `..`
# relative import in a script module is rejected here, at build time. Cross-module
# communication goes through the ENGINE: signals, methods (gd.object_call), autoloads.
#
# THE ONE EXEMPTION: `<project>/shared/…`. A package there is read-only VOCABULARY —
# types, constants and pure procs, with no state to fork — so any module may import it
# (`../shared/<pkg>` from res://scripts, `../../shared/<pkg>` from res://modules/<name>).
# A `..` import is allowed here exactly when it RESOLVES into that tree; scriptgen then
# verifies the tree really is state-free (scriptgen/shared.odin). An import whose target
# cannot be resolved is treated as illegal, like any other escape.
#
# The CANONICAL bash implementation, shared by build_scripts.sh (dev loop) and
# build_export_scripts.sh (export) — ported in build/build_scripts.ps1
# (CheckModuleIsolation; KEEP IN SYNC, including the regex). This grep is the fast
# BACKSTOP: scriptgen enforces the same rule STRUCTURALLY from the AST (absolute-path
# imports and any relative import escaping the module included). docs/modules.md
# quotes the message.
#
# TOP-LEVEL FILES ONLY (-maxdepth 1): at the module root a `..` import always escapes
# the module, so the grep has no false positives there. In SUBDIRECTORIES a `..` import
# can be a legal sibling-helper import (`helpers/a` importing `../b`) — only scriptgen's
# lexical resolution can tell those apart, so subdir depth is left entirely to it.
# ----------------------------------------------------------------------------
check_module_isolation() {
    local dir="$1" hits abs parent proj shared line imp resolved bad=""
    hits="$(find "$dir" -maxdepth 1 -name '*.odin' ! -name '*.gen.odin' -print0 2>/dev/null |
        xargs -0 grep -nE \
        '^[[:space:]]*(@\(require\)[[:space:]]*)?import[[:space:]]+([A-Za-z_][A-Za-z0-9_]*[[:space:]]+)?"\.\.' \
        2>/dev/null || true)"
    [[ -z "$hits" ]] && return 0

    # The project dir is the module dir's PARENT, or its GRANDPARENT when that parent is
    # `modules` — the same structural rule scriptgen uses (shared_root_of).
    abs="$(cd "$dir" 2>/dev/null && pwd)" || abs="$dir"
    parent="$(dirname "$abs")"
    if [[ "$(basename "$parent")" == "modules" ]]; then
        proj="$(dirname "$parent")"
    else
        proj="$parent"
    fi
    shared="$proj/shared"

    # Every hit is `path:line:text`; keep the ones that do NOT resolve into shared/.
    # (The importing file is at the module root by construction — -maxdepth 1 above.)
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        imp="$(printf '%s\n' "$line" | sed -n 's/.*"\(\.\.[^"]*\)".*/\1/p')"
        resolved=""
        [[ -n "$imp" ]] && resolved="$(lex_norm_path "$abs/$imp")"
        if [[ -n "$resolved" && ( "$resolved" == "$shared" || "$resolved" == "$shared"/* ) ]]; then
            continue
        fi
        bad="$bad$line"$'\n'
    done <<EOF
$hits
EOF

    if [[ -n "$bad" ]]; then
        echo "build_scripts: ILLEGAL cross-module import in '$dir':" >&2
        printf '%s' "$bad" >&2
        echo "  Script modules are ISOLATED packages: a package imported by two script dlls" >&2
        echo "  duplicates its globals per dll (shared state would silently fork). Talk to" >&2
        echo "  other modules through the engine (signals / methods / autoloads) instead," >&2
        echo "  or move the shared state into exactly one module." >&2
        echo "  For types, constants and pure procs — a vocabulary with no state to fork —" >&2
        echo "  put the package under '$shared' instead: any module may import it, and" >&2
        echo "  scriptgen verifies that tree stays state-free." >&2
        exit 1
    fi
}

# Optional shared Box3D SDK profile. Native input comes from the verified C
# driver, while every consumer resolves the ONE copy beside the SDK core. The
# strict script define is always present: an accidental archive import in an
# ordinary SDK build must require a host handshake rather than create another
# engine domain. Packages without Box3D never register a physics profile.
_ODIN_GD_BOX3D_FLAGS=()
_ODIN_GD_BOX3D_RUNTIME=""
_ODIN_GD_BOX3D_TARGET=""
odin_gd_box3d_prepare() {
    local pkg="$1" out="$2" target="$3" state value
    _ODIN_GD_BOX3D_FLAGS=()
    _ODIN_GD_BOX3D_RUNTIME=""
    _ODIN_GD_BOX3D_TARGET="$target"
    if [[ "$pkg" != "$ROOT/core" ]]; then
        _ODIN_GD_BOX3D_FLAGS+=(-define:BOX3D_REQUIRE_DOMAIN=true)
    fi
    [[ -n "${BOX3D_NATIVE_LIBRARY:-}" ]] || return 0
    state="$(mktemp)"
    odin_gd_cleanup_on_exit "$state"
    local runtime_dir="${BOX3D_RUNTIME_DIR:-$(dirname "$out")}" replace=()
    [[ "${BOX3D_REPLACE_RUNTIME:-0}" != "1" ]] || replace=(--replace)
    [[ "${BOX3D_CROSS:-0}" != "1" ]] || replace+=(--cross)
    python3 "$ROOT/build/box3d_profile.py" \
        --native "$BOX3D_NATIVE_LIBRARY" --runtime-dir "$runtime_dir" \
        --repo "$ROOT" --target "$target" --state "$state" \
        ${replace[@]+"${replace[@]}"} || return $?
    local fields=()
    while IFS= read -r value; do fields+=("$value"); done < <(
        python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["deployed_library"]); print(d["domain"]["build"]); print(d["domain"]["target"])' "$state"
    )
    [[ "${#fields[@]}" == "3" ]] || { echo "Box3D SDK profile: invalid deployment result" >&2; return 1; }
    _ODIN_GD_BOX3D_RUNTIME="$(dirname "${fields[0]}")"
    # An unprefixed digest beginning with e.g. 9e41 is inferred as a numeric
    # -define value by Odin. The explicit scheme forces a string on every target.
    _ODIN_GD_BOX3D_FLAGS+=("-define:BOX3D_EXPECTED_BUILD=sha256:${fields[1]}" "-define:BOX3D_EXPECTED_TARGET=sha256:${fields[2]}")
    while IFS= read -r value; do _ODIN_GD_BOX3D_FLAGS+=("$value"); done < <(
        python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["odin_capacity_flags"]))' "$state"
    )
    if [[ -n "${PROJ:-}" ]]; then
        python3 "$ROOT/build/box3d_capacity.py" --manifest "$state" --install-authoring "$PROJ"
    fi
    if [[ "$pkg" == "$ROOT/core" ]]; then
        _ODIN_GD_BOX3D_FLAGS+=(-define:BOX3D_HOST_ENABLED=true)
    elif [[ "$target" == "linux" ]]; then
        # Odin's Linux driver turns a system:absolute import into -l:/absolute,
        # which GNU ld and lld cannot resolve. Name the already-verified staged
        # library exactly and supply that same directory below.
        _ODIN_GD_BOX3D_FLAGS+=("-define:BOX3D_LIBRARY=system:libogb3.so")
    else
        _ODIN_GD_BOX3D_FLAGS+=("-define:BOX3D_LIBRARY=${fields[0]}")
    fi
}

# Return one correctly quoted linker option string; Odin parses this string
# into arguments. Quoting protects project paths with spaces, and $ORIGIN stays
# literal rather than being expanded by the shell.
odin_gd_dll_link_options() {
    python3 - "$1" "$2" "$_ODIN_GD_BOX3D_RUNTIME" <<'PY'
import os, shlex, sys
out, extension, runtime = sys.argv[1:]
options = []
if extension == 'dylib':
    options.append('-Wl,-install_name,' + out)
if runtime and extension in ('dylib', 'so'):
    if extension == 'so':
        options.append('-L' + runtime)
    origin = '@loader_path' if extension == 'dylib' else '$ORIGIN'
    options.append('-Wl,-rpath,' + origin)
    relative = os.path.relpath(os.path.realpath(runtime), os.path.realpath(os.path.dirname(out)))
    if relative != '.':
        options.append('-Wl,-rpath,' + origin + '/' + relative)
print(' '.join(shlex.quote(option) for option in options))
PY
}

# ----------------------------------------------------------------------------
# atomic_odin_dll <pkg_dir> <out_lib> [extra odin flags...]
#
# Build a shared library with `odin build -build-mode:dll` in a unique TEMP directory
# beside <out_lib>, then atomically `mv -f` it into place (+ the matching .dSYM on macOS
# -debug builds). Why not build straight to <out_lib>:
#   - `odin build -out:X` is NOT atomic — it truncates/creates X up front and writes
#     over several seconds. The editor's reload-on-save coordinator (core/reload.odin)
#     kicks builds on a worker thread; if one is interrupted (editor quits, headless
#     import exits) or fails, building in place leaves NO loadable dll and the core's
#     next load prints "failed to load scripts dll" / "No loader found". temp+mv means
#     an interrupted/failed build simply leaves the previously-built dll alone.
#   - a stale intermediate `.o` built against an OLD runtime layout can survive an
#     incremental `-out:` build and crash at extension init; every invocation gets an
#     isolated staging directory which is removed on success, failure, or shell exit.
#     Concurrent editor/CLI builds therefore cannot delete each other's intermediates.
# (Mirrored in build/build_scripts.ps1 BuildDll — keep them in sync.)
#
# The install_name / .dSYM handling keys off the OUTPUT extension: .dylib gets
# `-Wl,-install_name,<final path>` so the published LC_ID_DYLIB never carries the tmp
# name (the dylib is dlopen'd by absolute path, so the ID is informational anyway);
# .so/.dll outputs get neither flag nor dSYM handling.
# ----------------------------------------------------------------------------
atomic_odin_dll() {
    local pkg="$1" out="$2"; shift 2
    local dir leaf base ext stage tmp
    dir="$(dirname "$out")"
    leaf="$(basename "$out")"
    ext="${leaf##*.}"
    base="${leaf%.*}"
    mkdir -p "$dir"
    # A directory (rather than only a unique output leaf) contains every compiler
    # sidecar too. mktemp creates it on the destination filesystem, so the final move
    # stays atomic; the EXIT registry is the interruption fallback.
    odin_gd_prune_stale_stages "$dir" "$base"
    stage="$(mktemp -d "$dir/.$base.build.$$.XXXXXX")"
    tmp="$stage/$leaf"
    odin_gd_cleanup_on_exit "$stage"

    local target link_flags=() linker_options
    case "$ext" in
        dylib) target=macos ;;
        so) target=linux ;;
        dll) target=windows ;;
        *) echo "unsupported SDK library extension: $ext" >&2; return 1 ;;
    esac
    odin_gd_box3d_prepare "$pkg" "$out" "$target" || return $?
    linker_options="$(odin_gd_dll_link_options "$out" "$ext")" || return $?
    [[ -z "$linker_options" ]] || link_flags=("-extra-linker-flags:$linker_options")

    # -use-single-module: REQUIRED for usable debug info on macOS. Odin's default for
    # -o:none/-o:minimal is separate modules (one .o per package), and ld then emits a
    # broken one-entry debug map (a single N_OSO stab pointing at one arbitrary .o), so
    # dsymutil produces a near-empty .dSYM: no line tables -> no `b file:line`, no
    # stepping, no `frame variable`. One build unit gives a complete .dSYM with source
    # lines AND named/valued proc arguments in lldb, for ~0.2s extra per dll.
    # (Mirrored in build/build_scripts.ps1 BuildDll — keep them in sync.)
    # odin_build_filtered drops the benign dsymutil warning wall on success and passes
    # a real error through verbatim (see its header). Capture the code so a failed build
    # returns exactly as the bare `odin build` did under set -e.
    local build_rc=0
    odin_build_filtered "$pkg" \
        -collection:godot="$ROOT" \
        -build-mode:dll \
        -use-single-module \
        -out:"$tmp" \
        ${link_flags[@]+"${link_flags[@]}"} \
        "$@" \
        ${_ODIN_GD_BOX3D_FLAGS[@]+"${_ODIN_GD_BOX3D_FLAGS[@]}"} || build_rc=$?
    if [[ "$build_rc" != "0" ]]; then
        rm -rf "$stage"
        return "$build_rc"         # caller runs under set -e — abort exactly as before
    fi
    if [[ -n "$_ODIN_GD_BOX3D_RUNTIME" && "$pkg" != "$ROOT/core" ]]; then
        python3 "$ROOT/build/box3d_profile.py" --inspect-consumer "$tmp" --target "$target" || { rm -rf "$stage"; return 1; }
    fi
    # Reached only if the build succeeded (callers run under set -e). Publish the primary
    # library first, then replace/remove its .dSYM so stale symbols never survive a
    # successful build, then scrub the isolated stage.
    mv -f "$tmp" "$out"
    rm -rf "$out.dSYM"
    if [[ -d "$tmp.dSYM" ]]; then
        mv -f "$tmp.dSYM" "$out.dSYM"
    fi
    rm -rf "$stage"
}
