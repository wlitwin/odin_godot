"""Verify the reference scorecard and its handling of untested edits."""

import copy
import json
from pathlib import Path
import shutil
import sys
import tempfile

from trial import assess_scenario, compare, report

work = Path(sys.argv[1])
paired = json.loads((work / "comparison.json").read_text())
assert paired["mode"] == "automated reference"
for arm in paired["arms"].values():
    assert arm["passed"] and arm["attempts"] == 1 and arm["failed_attempts"] == 0, arm
    assert arm["observed_peer_runs"] == 4 and arm["files_changed"] > 0
    assert (
        not arm["rule_edited"]
        and arm["partial_frames"] == 0
        and arm["duplicate_sound_starts"] == 0
    )
    assert all(x is None for x in arm["human_observations"].values())

for field, bad in [
    ("partial_frames", 1),
    ("sound_starts", 2),
    ("audible_pcm", False),
    ("final", [0, 1, 1, 1, 0]),
]:
    observations = copy.deepcopy(paired["arms"]["kit"]["last_check_cases"]["race"])
    observations[0][field] = bad
    try:
        assess_scenario("race", observations)
    except ValueError:
        continue
    raise AssertionError(f"accepted an invalid peer observation: {field}")

with tempfile.TemporaryDirectory() as directory:
    # Only the authored source and the recorded attempts are required to score.
    copy = Path(directory) / "edited-kit"
    shutil.copytree(
        work / "kit",
        copy,
        ignore=shutil.ignore_patterns("addons", ".godot", "bin", "*.gen.odin"),
    )
    rule = copy / "shared/shop/rule.odin"
    rule.write_text(rule.read_text() + "\n// New edit awaiting a check.\n")
    result = compare(copy, work / "replay", Path(directory) / "edited.json")
    assert result["arms"]["kit"]["rule_edited"] and not result["arms"]["kit"]["passed"]
    assert report(copy)["session"]["first_pass"], (
        "keep historical first pass after later edits"
    )
print("AUTHORING_SCORECARD_OK")
