"""Check the code listings of the how-to pages against working projects.

A how-to page (docs/howto/<framework>/<name>.md) names the project it starts
from in its first line:

    <!-- howto: core=examples/hello_net -->     a page that lists a core project in full
    <!-- howto: starter=build/template/replay --> a page about a core the reader copies; it may list part of it
    <!-- howto: base=examples/hello_net -->     a recipe: the core plus tests/howto/<framework>/<name>/files
    <!-- howto: notes -->                       a page of settings and commands, with no project of its own

Every `odin`, `ini`, `gdscript` or `bash` code block on a page follows a label
that names its file (commands to type are `sh` blocks and need none):

    **File `scripts/hello.odin`**        the whole file, as it is in the core
    **New file `coin.tscn`**             the whole file; the recipe adds it
    **Replace `scripts/hello.odin`**     the whole file; the recipe changes a core file
    **In `scripts/hello.odin`**          consecutive lines of the file

The label line may continue with a remark (`**In `hello.tscn`**, under the root node:`).

What is checked:
- a block without a label is refused, so no listing goes unchecked;
- a notes page may show core code with `In` listings and nothing else;
- `File`, `New file` and `Replace` listings equal the file byte for byte;
- an `In` listing appears in the file as consecutive lines;
- a core page lists every source file of its project;
- a recipe page shows every line its fixture adds to the core or changes in it,
  and every file the fixture adds, so the page holds all the code the recipe needs;
- project.godot is too long to list (the editor writes each key as one long
  line), so a fixture may only add input actions to it, and the page must name
  each added action in backquotes.
"""

import difflib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "docs" / "howto"
FIXTURES = ROOT / "tests" / "howto"

HEADER = re.compile(r"\A<!-- howto: (core|starter|base)=([^ ]+) -->\n")
NOTES = re.compile(r"\A<!-- howto: notes(?: of ([^ ]+))? -->\n")
FENCE = re.compile(r"^```(\w*)\n(.*?)^```$", re.MULTILINE | re.DOTALL)
LABEL = re.compile(r"^\*\*(File|New file|Replace|In) `([^`\n]+)`\*\*[^\n]*\n\n\Z", re.MULTILINE)
CHECKED_LANGUAGES = {"odin", "ini", "gdscript", "bash"}
SOURCE_SUFFIXES = {".odin", ".tscn", ".gd", ".tres", ".sh"}


def source_files(project):
    """The hand-written files of a project that a page can list."""
    found = {}
    for path in sorted(project.rglob("*")):
        relative = path.relative_to(project)
        if not path.is_file() or path.suffix not in SOURCE_SUFFIXES:
            continue
        if path.name.endswith(".gen.odin") or path.name.endswith("_test.gd"):
            continue
        # A project's own run scripts are not part of what a page lists; a shell
        # script counts only when a recipe puts it in a tests folder.
        if path.suffix == ".sh" and "tests" not in relative.parts[:-1]:
            continue
        if relative.parts[0] in {"bin", "addons", "test"} or any(part.startswith(".") for part in relative.parts):
            continue
        found[relative.as_posix()] = path.read_text()
    return found


def listings(page):
    """Yield (kind, file, text) for each labelled block; raise on an unlabelled one."""
    text = page.read_text()
    for match in FENCE.finditer(text):
        language, body = match.group(1), match.group(2)
        if language not in CHECKED_LANGUAGES:
            continue
        before = text[: match.start()]
        # The label is the paragraph directly above the block.
        paragraph_start = before.rstrip("\n").rfind("\n") + 1
        label = LABEL.match(before[paragraph_start:])
        if label is None:
            line = before.count("\n") + 1
            raise ValueError(f"{page.relative_to(ROOT)}:{line}: a {language} block without a file label")
        yield label.group(1), label.group(2), body


def span_of(block, file_text):
    """Line numbers [first, last) where `block` appears in `file_text`, or None."""
    lines, wanted = file_text.split("\n"), block.rstrip("\n").split("\n")
    for start in range(len(lines) - len(wanted) + 1):
        if lines[start : start + len(wanted)] == wanted:
            return start, start + len(wanted)
    return None


def changed_lines(base_text, new_text):
    """Indexes of the non-blank lines of `new_text` that `base_text` does not have in place."""
    base, new = base_text.split("\n"), new_text.split("\n")
    changed = set()
    for tag, _, _, start, end in difflib.SequenceMatcher(None, base, new, autojunk=False).get_opcodes():
        if tag in ("insert", "replace"):
            changed.update(i for i in range(start, end) if new[i].strip())
    return changed


def check_page(page):
    text = page.read_text()
    notes = NOTES.match(text)
    if notes is not None:
        # Core code may be quoted from the project named after "of"; nothing else is listed.
        quoted = source_files(ROOT / notes.group(1)) if notes.group(1) else {}
        for label, file, body in listings(page):
            if label != "In" or file not in quoted or span_of(body, quoted[file]) is None:
                raise ValueError(f"{page.relative_to(ROOT)}: a notes page may only quote its core project with In ({file})")
        return f"{page.parent.name}/{page.stem}", 0
    header = HEADER.match(text)
    if header is None:
        raise ValueError(f"{page.relative_to(ROOT)}: the first line must name the project (see {Path(__file__).name})")
    kind, base_name = header.groups()
    base = ROOT / base_name
    if not base.is_dir():
        raise ValueError(f"{page.relative_to(ROOT)}: no project at {base_name}")
    core = source_files(base)
    name = f"{page.parent.name}/{page.stem}"
    where = page.relative_to(ROOT)

    if kind in ("core", "starter"):
        listed = set()
        for label, file, body in listings(page):
            if file not in core:
                raise ValueError(f"{where}: {file} is not a file of {base_name}")
            if label == "File":
                if body != core[file]:
                    raise ValueError(f"{where}: the listing of {file} differs from {base_name}/{file}")
                listed.add(file)
            elif label == "In":
                if span_of(body, core[file]) is None:
                    raise ValueError(f"{where}: an excerpt of {file} is not in {base_name}/{file}")
            else:
                raise ValueError(f"{where}: a core page lists with File or In, not {label}")
        missing = set() if kind == "starter" else set(core) - listed
        if missing:
            raise ValueError(f"{where}: the page does not list {sorted(missing)}")
        return name, 0

    fixture_dir = FIXTURES / name / "files"
    if not fixture_dir.is_dir():
        raise ValueError(f"{where}: no fixture at {fixture_dir.relative_to(ROOT)}")
    fixture = source_files(fixture_dir)
    shown = {file: set() for file in fixture}
    whole = set()

    for label, file, body in listings(page):
        if label == "File":
            raise ValueError(f"{where}: a recipe lists with New file, Replace or In, not File")
        if file not in fixture:
            if label == "In" and file in core and span_of(body, core[file]) is not None:
                continue  # core code shown for context
            raise ValueError(f"{where}: {file} is not in the fixture, or the excerpt is not in the core file")
        if label == "New file" and file in core:
            raise ValueError(f"{where}: {file} is a core file; label it Replace or In")
        if label == "Replace" and file not in core:
            raise ValueError(f"{where}: {file} is not a core file; label it New file")
        if label in ("New file", "Replace"):
            if body != fixture[file]:
                raise ValueError(f"{where}: the listing of {file} differs from the fixture")
            whole.add(file)
            continue
        span = span_of(body, fixture[file])
        if span is None:
            raise ValueError(f"{where}: an excerpt of {file} is not in the fixture file:\n{body}")
        shown[file].update(range(*span))

    settings = fixture_dir / "project.godot"
    if settings.exists():
        action = re.compile(r"^(\w+)=\{$", re.MULTILINE)
        before = (base / "project.godot").read_text()
        added = set(action.findall(settings.read_text())) - set(action.findall(before))
        without_added = re.sub(r"^(%s)=\{\n.*?^\}\n" % "|".join(sorted(added) or ["-"]), "", settings.read_text(), flags=re.M | re.S)
        if without_added != before:
            raise ValueError(f"{where}: the fixture's project.godot changes more than its input actions")
        for name_added in sorted(added):
            if f"`{name_added}`" not in text:
                raise ValueError(f"{where}: the fixture adds the input action {name_added}, which the page does not name")

    for file, text_now in fixture.items():
        if file in whole:
            continue
        if file not in core:
            raise ValueError(f"{where}: the fixture adds {file}, which the page does not list as New file")
        hidden = sorted(changed_lines(core[file], text_now) - shown[file])
        if hidden:
            lines = text_now.split("\n")
            sample = "\n".join(f"    {i + 1}: {lines[i]}" for i in hidden[:6])
            raise ValueError(f"{where}: {file} has changed lines the page does not show:\n{sample}")
    return name, len(fixture)


def main():
    pages = sorted(p for p in DOCS.glob("*/*.md") if p.name != "index.md")
    failures = 0
    recipes = set()
    for page in pages:
        try:
            name, _ = check_page(page)
            recipes.add(name)
        except ValueError as problem:
            failures += 1
            print(f"HOWTO_LISTING_FAIL: {problem}")
    for fixture in sorted(FIXTURES.glob("*/*/files")):
        name = f"{fixture.parent.parent.name}/{fixture.parent.name}"
        if name not in recipes and not (DOCS / f"{name}.md").exists():
            failures += 1
            print(f"HOWTO_LISTING_FAIL: tests/howto/{name} has no page docs/howto/{name}.md")
    if failures:
        return 1
    print(f"HOWTO_LISTINGS_OK {len(pages)} pages")
    return 0


if __name__ == "__main__":
    sys.exit(main())
