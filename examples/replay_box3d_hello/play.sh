#!/usr/bin/env bash
# Build and run the small Replay game with a Box3D world. See README.md.
#
#   nix develop --command bash examples/replay_box3d_hello/play.sh -- --role=host
#   nix develop --command bash examples/replay_box3d_hello/play.sh -- --role=join
#   nix develop --command bash examples/replay_box3d_hello/play.sh --editor
#
# Copies the Box3D authoring addon into the project, uses BOX3D_NATIVE_LIBRARY
# when set and otherwise builds the native library into the repository's
# ignored .box3d-cache (about 15 s the first time), then builds the scripts,
# imports the project and starts Godot with the arguments given.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJ="$ROOT/examples/replay_box3d_hello"
case "$(uname -s)" in
    Darwin) ext=dylib ;;
    Linux) ext=so ;;
    *) ext=dll ;;
esac

mkdir -p "$PROJ/addons"
cp -R "$ROOT/addons/box3d_authoring" "$PROJ/addons/"

if [[ -z "${BOX3D_NATIVE_LIBRARY:-}" ]]; then
    bash "$ROOT/build/build_box3d.sh" Release "$ROOT/.box3d-cache"
    export BOX3D_NATIVE_LIBRARY="$ROOT/.box3d-cache/build/Release/libogb3.$ext"
fi

bash "$ROOT/build/build_scripts.sh" "$PROJ"
# A fresh project is opened once so Godot learns the addon's classes.
if [[ ! -f "$PROJ/.godot/global_script_class_cache.cfg" ]]; then
    bash "$ROOT/build/import_project.sh" "$PROJ"
fi
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.$ext"
exec "$GODOT" --path "$PROJ" "$@"
