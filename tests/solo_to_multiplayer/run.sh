#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=${AUTHORING_TRIAL_OUT:-$(mktemp -d)}
mkdir -p "$work"
python3 "$here/documentation.py"
for framework in kit replay; do
    project="$work/$framework"
    if [[ -n "${AUTHORING_TRIAL_SDK:-}" ]]; then
        python3 "$here/trial.py" start "$framework" "$project" --sdk "$AUTHORING_TRIAL_SDK"
    else
        python3 "$here/trial.py" start "$framework" "$project"
    fi
    python3 "$here/trial.py" check "$project"
    python3 "$here/trial.py" begin "$project" --reference
    python3 "$here/trial.py" check "$project"
    python3 "$here/trial.py" report "$project"
done
python3 "$here/trial.py" compare "$work/kit" "$work/replay" --out "$work/comparison.json"
python3 "$here/verify_reference.py" "$work"
echo SOLO_TO_MULTIPLAYER_OK
