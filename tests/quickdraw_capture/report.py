"""Join a dedicated Quickdraw authority log to the two players' shot captures."""

import argparse
from collections import Counter, defaultdict
import json
import math
from pathlib import Path

KINDS = {"SHOT_INPUT", "SHOT_TARGET", "SHOT_DECISION", "SHOT_FEEDBACK", "SHOT_CHANGE"}


def read(path):
    for line in path.read_text(errors="replace").splitlines():
        parts = line.split()
        if not parts or parts[0] not in KINDS:
            continue
        values = dict(part.split("=", 1) for part in parts[1:])
        for field, value in values.items():
            if field in {"x", "y", "ray", "wall"}:
                values[field] = float(value)
            elif field not in {"status", "clamped", "kind"}:
                values[field] = int(value)
        yield parts[0], values


def summarize(authority, shooter, watcher):
    inputs = defaultdict(list)
    effects = {role: defaultdict(list) for role in ("shooter", "watcher")}
    changes = {role: defaultdict(list) for role in effects}
    targets = defaultdict(list)
    decisions = []
    for role, path in [
        ("authority", authority),
        ("shooter", shooter),
        ("watcher", watcher),
    ]:
        for kind, record in read(path):
            key = record["shooter"], record["sample"]
            if kind == "SHOT_INPUT" and role == "shooter":
                inputs[key].append(record)
            elif kind == "SHOT_FEEDBACK" and role in effects:
                effects[role][key].append(record)
            elif kind == "SHOT_CHANGE" and role in changes:
                changes[role][key].append(record)
            elif kind == "SHOT_TARGET" and role == "authority":
                targets[(*key, record["tick"])].append(record)
            elif kind == "SHOT_DECISION" and role == "authority":
                decisions.append(record)
    counts = Counter((row["shooter"], row["sample"]) for row in decisions)
    output = []
    for row in decisions:
        key = row["shooter"], row["sample"]
        candidates = targets[(*key, row["tick"])]
        if row["hit"]:
            why = "hit"
        elif row["status"] in {"Unavailable", "Expired", "Invalid"}:
            why = "view_" + row["status"].lower()
        elif not candidates:
            why = "no_eligible_target_observed"
        elif any(t["wall"] <= t["ray"] < 800 for t in candidates):
            why = "blocked_by_cover"
        else:
            why = "miss"
        frames = {role: records[key] for role, records in effects.items()}
        sample = inputs[key]
        # Monotonic clocks may only be differenced inside the same process.
        delay = None
        if sample and len(frames["shooter"]) == 1 and counts[key] == 1:
            measured = frames["shooter"][0]["ms"] - sample[0]["ms"]
            if measured >= 0:
                delay = measured
        output.append(
            dict(
                decision=row,
                reason=why,
                input=sample,
                judged_targets=candidates,
                feedback=frames,
                changes={role: records[key] for role, records in changes.items()},
                shooter_feedback_ms=delay,
                decisions_for_sample=counts[key],
            )
        )
    latencies = sorted(
        r["shooter_feedback_ms"] for r in output if r["shooter_feedback_ms"] is not None
    )
    return dict(
        shots=output,
        reasons=dict(Counter(r["reason"] for r in output)),
        captured_input_samples=len(inputs),
        input_samples_without_decision=sum(key not in counts for key in inputs),
        decisions=len(output),
        complete=sum(
            bool(r["input"] and r["feedback"]["shooter"] and r["feedback"]["watcher"])
            for r in output
        ),
        shooter_feedback_ms=dict(
            count=len(latencies),
            p95=latencies[math.ceil(0.95 * len(latencies)) - 1] if latencies else None,
        ),
        scope="Game-presentation callbacks and sampled scene poses. Local process milliseconds. Missing and repeated samples retained.",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for role in ("authority", "shooter", "watcher"):
        parser.add_argument(role, type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--out", type=Path, help="write all correlated shots as JSON")
    mode.add_argument(
        "--shot", metavar="SEAT:SAMPLE", help="explain the matching firing sample"
    )
    args = parser.parse_args()
    result = summarize(args.authority, args.shooter, args.watcher)
    if args.out:
        args.out.write_text(json.dumps(result, indent=2) + "\n")
    else:
        try:
            seat, sample = map(int, args.shot.split(":"))
        except ValueError:
            parser.error("--shot takes a numeric seat and sample, for example 3:12")
        matches = [
            s
            for s in result["shots"]
            if (s["decision"]["shooter"], s["decision"]["sample"]) == (seat, sample)
        ]
        if not matches:
            raise SystemExit("No matching authority decision in this session capture.")
        for shot in matches:
            d = shot["decision"]
            print(
                f"Seat {seat}, sample {sample}: {shot['reason']}. Authority tick {d['tick']}, judged tick {d['judged']} ({d['status']})."
            )
            for label, poses in [
                ("Input frame", shot["input"]),
                ("Judged target", shot["judged_targets"]),
            ]:
                for pose in poses:
                    print(
                        f"  {label}: target {pose['target']} at ({pose['x']}, {pose['y']})"
                    )
            if d.get("clamped") == "true":
                print("  The authority limited this rewind.")
            for role, entries in shot["feedback"].items():
                if not entries:
                    print(f"  {role}: no tracer callback recorded")
                for entry in entries:
                    print(
                        f"  {role}: tracer frame {entry['frame']}, local frame interval {entry['frame_us'] / 1000:.2f} ms"
                    )
            if shot["shooter_feedback_ms"] is not None:
                print(
                    f"  Shooter input to tracer callback: {shot['shooter_feedback_ms']} ms"
                )
            for role, entries in shot["changes"].items():
                for entry in entries:
                    print(f"  {role}: {entry['kind']} at frame {entry['frame']}")
