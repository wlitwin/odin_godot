"""Check complete manual listings and optionally play projects built from those listings."""

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

from trial import HERE, ROOT, install_tree, run_case

PAGES = {
    "solo": "multiplayer/solo-shop.md",
    "kit": "kit/contested-shop.md",
    "replay": "replay/predicted-shop.md",
}
BLOCK = re.compile(
    r"^\*\*File `([^`\n]+)`\*\*\n\n```(?:odin|ini|gdscript)\n(.*?)^```$",
    re.MULTILINE | re.DOTALL,
)


def read_blocks(page):
    files = {}
    for name, source in BLOCK.findall(page.read_text()):
        if name in files or Path(name).is_absolute() or ".." in Path(name).parts:
            raise ValueError(f"{page}: invalid or repeated file {name}")
        files[name] = source
    return files


def listings(docs, mode):
    page = docs / PAGES[mode]
    files = read_blocks(page)
    reference = HERE / ("solo" if mode == "solo" else f"reference/{mode}")
    expected = {
        p.relative_to(reference).as_posix(): p.read_text()
        for p in reference.rglob("*")
        if p.is_file()
        and p.suffix in {".tscn", ".odin", ".gd", ".godot"}
        and not p.name.endswith(".gen.odin")
    }
    if set(files) != set(expected):
        raise ValueError(
            f"{page}: file list disagrees with the project: {set(files) ^ set(expected)}"
        )
    for name, source in files.items():
        if source != expected[name]:
            raise ValueError(
                f"{page}: listing for {name} differs from the working project"
            )
    return files


def with_receipt_panel(kit, docs):
    # Follow the three edits in the optional status-label section.
    section = (
        (docs / PAGES["kit"])
        .read_text()
        .split("## 5. Give a waiting buyer feedback", 1)[1]
    )
    parts = re.findall(r"^```(ini|odin)\n(.*?)^```$", section, re.MULTILINE | re.DOTALL)
    if [language for language, _ in parts] != ["ini", "odin", "odin"]:
        raise ValueError(
            "expected a Notice node, ShopGame fields, and receipt handlers"
        )
    files = kit.copy()
    files["main.tscn"] += "\n" + parts[0][1]
    script = files["scripts/shop_game.odin"]
    fields_at = (
        script.index(
            "\n", script.index("gd.Node2d,", script.index("ShopGame :: struct {"))
        )
        + 1
    )
    script = script[:fields_at] + parts[1][1] + script[fields_at:]
    start = script.index("shop_game_process :: proc")
    end = script.index("@(gd_method)\nshop_game_read :: proc", start)
    files["scripts/shop_game.odin"] = script[:start] + parts[2][1] + "\n" + script[end:]
    return files


def replace_once(text, old, new):
    count = text.count(old)
    if count != 1:
        raise ValueError(f"expected one {old!r} in the listing, found {count}")
    return text.replace(old, new)


def with_replay_results(replay, docs):
    section = (
        (docs / "replay/networking.md")
        .read_text()
        .split("### Report a rejected purchase", 1)[1]
        .split("\n## ", 1)[0]
    )
    blocks = re.findall(r"^```odin\n(.*?)^```$", section, re.MULTILINE | re.DOTALL)
    if len(blocks) != 3:
        raise ValueError(
            "expected the button, route initialization, and action-result callback"
        )
    files = replay.copy()
    script = files["scripts/shop_game.odin"]
    script = replace_once(
        script,
        'import net "godot:replay/net"',
        'import net "godot:replay/net"\nimport view "godot:replay/view"',
    )
    fields_at = (
        script.index(
            "\n", script.index("gd.Node2d,", script.index("ShopGame :: struct {"))
        )
        + 1
    )
    script = script[:fields_at] + "    last_request: u64,\n" + script[fields_at:]
    script = replace_once(
        script,
        "rgd.Presentation(net.Net_Event(r.Seat), 1)",
        "rgd.Presentation(net.Net_Event(r.Seat), 2)",
    )
    start = script.index("    self.presentation =")
    end = script.index("\n}", start)
    script = script[:start] + blocks[1] + script[end:]
    script = replace_once(script, "        rgd.session_issue(&self.session, true)", blocks[0])
    files["scripts/shop_game.odin"] = script + "\n" + blocks[2]
    return files


def build_from_manual(project, logs, sdk):
    env = os.environ.copy()
    env.pop("ODIN_GODOT_ROOT", None)
    env.pop("ODIN_SCRIPTS_DLL", None)
    env.pop("SKIP_CORE", None)
    helper = ROOT / "build/build_scripts.sh"
    if sdk:
        helper = project / "addons/odin_godot/build/build_scripts.sh"
        env["SKIP_CORE"] = "1"
    with (logs / "build.log").open("w") as stream:
        subprocess.run(
            ["bash", str(helper), str(project)],
            cwd=project,
            env=env,
            stdout=stream,
            stderr=subprocess.STDOUT,
            check=True,
            timeout=180,
        )
    import_log = logs / "import.log"
    with import_log.open("w") as stream:
        subprocess.run(
            [env["GODOT"], "--headless", "--editor", "--path", ".", "--import"],
            cwd=project,
            env=env,
            stdout=stream,
            stderr=subprocess.STDOUT,
            check=True,
            timeout=180,
        )
    if any(
        marker in import_log.read_text(errors="replace")
        for marker in ("SCRIPT ERROR", "ERROR:")
    ):
        raise RuntimeError(f"Godot reported an import error in {import_log}")
    return env


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--docs",
        type=Path,
        help="documentation directory (defaults to checkout or selected SDK)",
    )
    parser.add_argument(
        "--sdk", type=Path, help="installed addons/odin_godot directory"
    )
    parser.add_argument(
        "--run",
        type=Path,
        metavar="FRESH_OUTPUT",
        help="build and play all three projects",
    )
    args = parser.parse_args()
    sdk = args.sdk.resolve(strict=True) if args.sdk else None
    docs = args.docs or (sdk / "docs" if sdk else ROOT / "docs")
    sources = {mode: listings(docs, mode) for mode in PAGES}
    starter = sdk / "template/replay" if sdk else ROOT / "build/template/replay"
    effects = read_blocks(docs / "replay/presentation.md")
    if set(effects) != {
        "scripts/effects.odin",
        "effects/pickup.gd",
        "effects/pickup.tscn",
    }:
        raise ValueError("pickup presentation file set differs from the manual")
    for name, source in effects.items():
        if (starter / name).read_text() != source:
            raise ValueError(f"pickup listing differs from the starter: {name}")
    sources["kit-receipt"] = with_receipt_panel(sources["kit"], docs)
    sources["replay-verdict"] = with_replay_results(sources["replay"], docs)
    door_page = (docs / "replay/locked-door.md").read_text()
    patch = "".join(
        re.findall(r"^```diff\n(.*?)^```$", door_page, re.MULTILINE | re.DOTALL)
    )
    if patch != (HERE.parent / "replay_locked_door/reference.patch").read_text():
        raise ValueError("door edits differ from the checked starter conversion")
    if args.run:
        output = args.run.resolve()
        output.mkdir(parents=True, exist_ok=False)
        for mode, overrides in sources.items():
            project = output / mode / "game"
            logs = output / mode / "logs"
            logs.mkdir(parents=True)
            # Only the SDK, extension manifest and audio asset come from outside the manual.
            for name, source in (sources["solo"] | overrides).items():
                dest = project / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_text(source)
            if sdk:
                install_tree(sdk, project / "addons/odin_godot")
                wav = project / "addons/odin_godot/template/replay/effects/pickup.wav"
            else:
                shutil.copyfile(
                    ROOT / "examples/survivors/odin_godot.gdextension",
                    project / "odin_godot.gdextension",
                )
                wav = ROOT / "build/template/replay/effects/pickup.wav"
            shutil.copyfile(wav, project / "purchase.wav")
            env = build_from_manual(project, logs, sdk)
            cases = ("solo",) if mode == "solo" else ("solo", "guest", "race")
            for case in cases:
                run_case(project, logs, case, env)
                if mode == "replay-verdict" and case == "guest":
                    buyer = (logs / case / "join.log").read_text()
                    if (
                        "Purchase accepted" not in buyer
                        or "Purchase declined" not in buyer
                    ):
                        raise ValueError(
                            f"missing purchase verdict in {logs / case / 'join.log'}"
                        )
                print(f"{mode}: {case} passed", flush=True)
        project = output / "door/game"
        logs = output / "door/logs"
        logs.mkdir(parents=True)
        install_tree(starter, project)
        if sdk:
            install_tree(sdk, project / "addons/odin_godot")
        else:
            shutil.copyfile(
                ROOT / "examples/survivors/odin_godot.gdextension",
                project / "odin_godot.gdextension",
            )
        subprocess.run(
            ["patch", "-s", "-p1"], cwd=project, input=patch, text=True, check=True
        )
        env = build_from_manual(project, logs, sdk)
        with (logs / "check.log").open("w") as log:
            subprocess.run(
                [
                    sys.executable,
                    str(project / "dev/check_door.py"),
                    "--godot",
                    env["GODOT"],
                ],
                cwd=project,
                env=env,
                stdout=log,
                stderr=subprocess.STDOUT,
                timeout=120,
                check=True,
            )
        print("door: host, join and watch passed", flush=True)
    print("SHOP_MANUAL_OK")


if __name__ == "__main__":
    main()
