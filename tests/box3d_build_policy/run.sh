#!/usr/bin/env bash
# Usage: run.sh stale|refusal. Uses BOX3D_NATIVE_LIBRARY when set; otherwise
# refreshes the cached Release backend first, which takes seconds when current.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [[ -z "${BOX3D_NATIVE_LIBRARY:-}" ]]; then
    case "$(uname -s)" in Darwin) extension=dylib ;; Linux) extension=so ;; *) exit 1 ;; esac
    bash "$ROOT/build/build_box3d.sh" Release "$ROOT/.box3d-cache"
    export BOX3D_NATIVE_LIBRARY="$ROOT/.box3d-cache/build/Release/libogb3.$extension"
fi
python3 "$ROOT/tests/box3d_build_policy/run.py" "${1:?pass stale or refusal}" --native-library "$BOX3D_NATIVE_LIBRARY"
