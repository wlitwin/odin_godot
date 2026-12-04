#!/usr/bin/env python3
"""Remember resolved tools locally; explicit environment selections take priority.

The cache is disposable Godot editor data, never required project configuration.
Backend paths remain inputs to the existing profile/identity validation. A Box3D
backend applies only to a project whose scripts use the godot:box3d package.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile


TOOLS = {"odin": "ODIN", "ols": "OLS", "odinfmt": "ODINFMT", "emcc": "EMCC"}
ROOT = Path(__file__).resolve().parents[1]
# One Odin import declaration: optional attribute, optional alias, quoted path.
IMPORT = re.compile(
    r'^[ \t]*(?:@\([^)\n]*\)[ \t]*)?import[ \t]+(?:[A-Za-z_][A-Za-z0-9_]*[ \t]+)?"([^"\n]+)"', re.MULTILINE)


def cache_path(project):
    return Path(project) / ".godot" / "odin_godot" / "toolchain"


def read_cache(project):
    values = {}
    for key in (*TOOLS, "python3", "root", "box3d_native_macos", "box3d_native_linux", "box3d_native_windows", "box3d_web"):
        try:
            values[key] = (cache_path(project) / key).read_text().removesuffix("\n")
        except (OSError, UnicodeError):
            pass
    return values


def executable(value):
    found = shutil.which(value) if value else None
    return str(Path(found).absolute()) if found else ""


def resolve_tool(key, cache, env):
    explicit = env.get(TOOLS[key], "")
    if explicit and explicit != key:
        found = executable(explicit)
        if not found and key == "odin":
            raise ValueError(f"{TOOLS[key]} executable not found: {explicit}")
        return found
    return executable(key) or executable(cache.get(key, ""))


def script_folders(project, scripts=()):
    """Every script package that shares the project's core: the given folders,
    res://scripts and each res://modules/<name>."""
    project = Path(project)
    folders = [Path(folder) for folder in scripts] + [project / "scripts"]
    modules = project / "modules"
    if modules.is_dir():
        folders.extend(sorted(path for path in modules.iterdir() if path.is_dir()))
    return folders


def uses_box3d(root, folders):
    """Whether the import graph of any folder reaches godot:box3d, the one package
    that links the native backend.

    The scan follows godot: and relative imports of authored sources. Generated
    *.gen.odin files are skipped: in a script folder scriptgen adds only fixed
    framework imports that do not reach godot:box3d and packages the authored
    sources already import, and the framework's generated bindings import only
    godot:gdext. Build tags are not evaluated, so an import in a file for another
    target counts.
    """
    root = Path(root).resolve()
    backend = root / "box3d"
    pending = list(folders)
    seen = set()
    while pending:
        package = Path(pending.pop()).resolve()
        if package == backend:
            return True
        if package in seen or not package.is_dir():
            continue
        seen.add(package)
        for source in sorted(package.glob("*.odin")):
            if source.name.endswith(".gen.odin"):
                continue
            try:
                text = source.read_text(errors="replace")
            except OSError:
                continue
            for name in IMPORT.findall(text):
                collection, separator, path = name.partition(":")
                if not separator:
                    pending.append(source.parent / name)
                elif collection == "godot":
                    pending.append(root / path)
    return False


def resolve_backend(project, key, target, cache, env, root=ROOT, scripts=(), notes=None):
    variable = "BOX3D_WEB_ARCHIVE" if key == "web" else "BOX3D_NATIVE_LIBRARY"
    selected, origin = env.get(variable, ""), "selected by " + variable
    if not selected:
        selected = cache.get("box3d_" + key, "")
        origin = f"remembered in {cache_path(project) / ('box3d_' + key)}"
    if not selected and key != "web":
        # Projects built before tool caching already record their native choice.
        for record in (Path(project) / "addons/odin_godot/bin" / target / "box3d-runtime.json",
                       Path(project) / "bin/box3d-runtime.json"):
            try:
                value = json.loads(record.read_text())
                if value.get("target") == target:
                    selected = value.get("source_library", "")
                    if selected:
                        origin = f"recorded in {record}"
                        break
            except (OSError, ValueError, AttributeError):
                continue
    if not selected:
        return ""
    # A backend makes the core a Box3D host, which refuses script libraries that link
    # other dynamic libraries, so it applies only to a project that uses Box3D.
    if not uses_box3d(root, script_folders(project, scripts)):
        if notes is not None:
            notes.append(f"ignoring the Box3D backend {origin} because no script in "
                         f"{Path(project).resolve()} imports godot:box3d, directly or through another package")
        return ""
    if not Path(selected).is_file():
        raise ValueError(f"Selected Box3D input is missing: {selected}. Build the backend again and set {variable} once.")
    return str(Path(selected).resolve())


def resolved(project, target, env, root=ROOT, scripts=(), notes=None):
    cache = read_cache(project)
    values = {key: resolve_tool(key, cache, env) for key in TOOLS}
    if not values["odin"]:
        raise ValueError("Odin compiler not found. Set ODIN to its executable or build once from the toolchain shell.")
    backend_key = "web" if target == "web" else "native_" + target
    values["box3d_" + backend_key] = resolve_backend(project, backend_key, target, cache, env, root, scripts, notes)
    if any("\n" in value or "\r" in value for value in values.values()):
        raise ValueError("Newlines are unsupported in toolchain paths")
    return values


def recorded(values, env):
    """The values a project keeps: the compiler a temporary wrapper runs, not the wrapper.

    The test suite puts an `odin` wrapper first on PATH that retries crashed
    compiles. It names itself in ODIN_GODOT_COMPILER_WRAPPER and the compiler it
    runs in ODIN_GODOT_COMPILER_REAL; a project must not remember the wrapper,
    which disappears with the suite's logs.
    """
    wrapper = executable(env.get("ODIN_GODOT_COMPILER_WRAPPER", ""))
    if not wrapper or values.get("odin") != wrapper:
        return values
    real = executable(env.get("ODIN_GODOT_COMPILER_REAL", ""))
    if not real:
        raise ValueError("ODIN_GODOT_COMPILER_REAL must name the compiler that ODIN_GODOT_COMPILER_WRAPPER runs")
    return dict(values, odin=real)


def remember(project, root, values):
    directory = cache_path(project)
    directory.mkdir(parents=True, exist_ok=True)
    values = dict(values, root=str(Path(root).resolve()), python3=sys.executable)
    # Separate atomic entries let simultaneous native/web builds remember their
    # own targets without losing another build's settings. Plain paths also let
    # the shell bootstrap Python when GUI launches do not inherit it on PATH.
    for key, value in values.items():
        if not value:
            continue
        if "\n" in value or "\r" in value:
            raise ValueError("Newlines are unsupported in toolchain paths")
        temporary = None
        try:
            with tempfile.NamedTemporaryFile(mode="w", dir=directory, delete=False) as output:
                temporary = Path(output.name)
                output.write(value + "\n")
            os.replace(temporary, directory / key)
        finally:
            if temporary is not None:
                temporary.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", type=Path)
    parser.add_argument("--target", choices=("macos", "linux", "windows", "web"), required=True)
    parser.add_argument("--remember", action="store_true")
    parser.add_argument("--root", type=Path)
    parser.add_argument("--scripts", type=Path, action="append", default=[],
                        help="a script folder this build compiles besides res://scripts and res://modules/*")
    args = parser.parse_args()
    notes = []
    values = resolved(args.project, args.target, os.environ, args.root or ROOT, args.scripts, notes)
    if args.remember:
        if args.root is None:
            parser.error("--remember requires --root")
        remember(args.project, args.root, recorded(values, os.environ))
    else:
        for note in notes:
            print(f"Odin setup: {note}", file=sys.stderr)
        for key in ("odin", "emcc", "box3d_web" if args.target == "web" else "box3d_native_" + args.target):
            print(values[key])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        print(f"Odin setup: {error}", file=sys.stderr)
        raise SystemExit(1)
