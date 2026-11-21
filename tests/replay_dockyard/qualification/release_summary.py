"""Collect shareable measurements from the pinned release and completed case directories."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import platform


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def operation_details(console, limits):
    durations = {}
    outliers = []
    with console.open() as stream:
        for line in stream:
            entry = json.loads(line)
            tag, _, value = entry["text"].partition(" ")
            if tag != "SAMPLE_OPERATION":
                continue
            for row in json.loads(value)["rows"]:
                advances = (
                    row["category"] == "advance1"
                    and row["after"]["repairs"] == row["before"]["repairs"]
                )
                depth8 = (
                    row["category"] == "repair"
                    and row["after"]["repairs"] - row["before"]["repairs"] == 1
                    and row["planned_depth"] == 8
                    and row["executed_steps"] == 8
                )
                limit = None
                if advances:
                    limit = limits["normal_whole_entry_ms"]["max"]
                elif depth8:
                    limit = limits["correction8_whole_entry_ms"]["max"]
                if limit is not None and row["elapsed_us"] > limit * 1000:
                    outliers.append(
                        dict(
                            sequence=row["sequence"],
                            frame=row["frame"],
                            elapsed_us=row["elapsed_us"],
                            from_tick=row["before"]["head"],
                            to_tick=row["after"]["head"],
                            executed_repair_steps=row["executed_steps"],
                            category=row["category"],
                        )
                    )
                if (
                    row["category"] == "repair"
                    and row["after"]["repairs"] - row["before"]["repairs"] == 1
                ):
                    key = (row["planned_depth"], row["executed_steps"])
                    durations.setdefault(key, []).append(row["elapsed_us"] / 1000)
    result = []
    for (planned, executed), values in sorted(durations.items()):
        values.sort()
        result.append(
            dict(
                planned=planned,
                executed=executed,
                count=len(values),
                p95_ms=values[math.ceil(0.95 * len(values)) - 1],
                max_ms=values[-1],
            )
        )
    return result, outliers


def case(directory):
    report_path = directory / "report.json"
    assessment_path = directory / "assessment.json"
    report = json.loads(report_path.read_text())
    assessment = json.loads(assessment_path.read_text())
    binding = json.loads((directory / "export-binding.json").read_text())
    contract = Path(__file__).resolve().parents[2] / "box3d_web/contract.json"
    if sha(contract) != assessment["contract_sha256"]:
        raise ValueError("case uses a different timing contract")
    limits = json.loads(contract.read_text())["budgets"]
    obs = {}
    for role, values in assessment["observations"].items():
        actor = report[role]
        obs[role] = {
            key: values.get(key)
            for key in (
                "normal",
                "repair8",
                "presentation",
                "cold_usable_menu_ms",
                "sampled_wasm_linear_peak_bytes",
                "sampled_admitted_peak_bytes",
                "go_to_checked_result_seconds",
                "categories",
            )
        }
        obs[role]["repairs_by_depth"], obs[role]["max_budget_outliers"] = (
            operation_details(directory / role / "console.ndjson", limits)
        )
        obs[role]["raw_sha256"] = values.get("raw_sha256")
        obs[role]["browser_version"] = actor.get("version")
        game = actor.get("SAMPLE_GAME") or {}
        obs[role]["round"] = game.get("round")
        obs[role]["eligible_delivery_cues"] = game.get("eligible_delivery_cues")
    return dict(
        roles=report["browsers"],
        ticks=report["ticks"],
        functional=report["result"],
        same_final_bytes=report.get("all_five_byte_equal", False),
        assessment=assessment["result"],
        functional_error=(report.get("error") or "").splitlines()[:1],
        violations=assessment["violations"],
        missing=assessment["missing"],
        observations=obs,
        binding={
            k: binding.get(k)
            for k in (
                "actual_exit",
                "export_unchanged",
                "helper_source_fence",
                "service_clean",
            )
        },
        input_source=sorted(
            {
                r.get("source", "fixed-coordinate")
                for r in report.get("job_button_attempts", [])
            }
        ),
        report_sha256=sha(report_path),
        assessment_sha256=sha(assessment_path),
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "release", type=Path, help="verified release_artifact.py report"
    )
    parser.add_argument(
        "channel", type=Path, help="butler status channel result, JSON lines"
    )
    parser.add_argument("cases", nargs="+", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    release = json.loads(args.release.read_text())
    records = [
        json.loads(line)
        for line in args.channel.read_text().splitlines()
        if line.strip()
    ]
    channels = [
        c for r in records if r.get("type") == "result" for c in r["value"]["channels"]
    ]
    matched = [
        c
        for c in channels
        if c["name"] == "html5"
        and c["head"]["id"] == release["itch_build"]
        and c["head"]["state"] == "completed"
    ]
    if release["result"] != "VERIFIED_PUBLISHED_ZIP" or len(matched) != 1:
        parser.error("release archive and completed channel build must match")
    data = dict(
        scope="Exact published ZIP on one reference workstation. Independent people, networks and minimum hardware remain unmeasured.",
        itch_build=release["itch_build"],
        zip_sha256=release["zip_sha256"],
        tested_files=release["export_files"],
        system=platform.platform(),
        hardware=platform.machine(),
        channel_check_sha256=sha(args.channel),
        cases={},
    )
    for directory in args.cases:
        if directory.name in data["cases"]:
            parser.error("duplicate case name")
        fence = json.loads((directory / "export-binding.json").read_text())
        if fence["export_files"] != release["export_files"] or fence[
            "export_record_sha256"
        ] != sha(args.release):
            parser.error(f"{directory} did not run the selected release")
        data["cases"][directory.name] = case(directory)
    args.out.write_text(json.dumps(data, indent=2) + "\n")
