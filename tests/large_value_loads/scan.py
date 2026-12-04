#!/usr/bin/env python3
"""Find whole-value loads of large aggregates in unoptimized Odin LLVM IR.

Usage: scan.py [--threshold BYTES] [--all] FILE.ll...

Odin compiles a multi-value assignment (`a, b = f()`, `a, b = b, a`), and a ternary
whose operands are values, by loading every value whole into an LLVM register before
it stores any. A declaration or a single assignment (`x := f()`, `a = b`) copies
through memory instead. LLVM 18's SROA pass does not finish on a function holding
several whole-value loads of a frame as large as a Replay World, so an optimized
build of such a game never completes.

The scanner reports every `load` of a struct or array type of at least THRESHOLD
bytes (default 16384), with its procedure and, when the IR carries debug info
(`odin build -debug`), its source line. It exits 1 when it finds any. --all lists
every whole-value load of a struct or array with its size instead, and exits 0.
"""

import argparse
import re
import sys
from pathlib import Path

NAMED_TYPE = re.compile(r'^(%(?:"[^"]+"|[-\w.$]+)) = type (.*)$')
DEFINE = re.compile(r'^define [^@]*@("[^"]+"|[-\w.$]+)\(')
LOAD = re.compile(r"= load (?:atomic )?(?:volatile )?")
DEBUG_REF = re.compile(r'!dbg (![0-9]+)')
METADATA = re.compile(r'^(![0-9]+) = (?:distinct )?!(\w+)\((.*)\)$')
FIELD = re.compile(r'(\w+): ("(?:[^"\\]|\\.)*"|![0-9]+|[-\w]+)')

SCALARS = {
    "half": (2, 2),
    "bfloat": (2, 2),
    "float": (4, 4),
    "double": (8, 8),
    "fp128": (16, 16),
    "x86_fp80": (16, 16),
    "ptr": (8, 8),
}


class Types:
    def __init__(self, named):
        self.named = named
        self.memo = {}

    def layout(self, text):
        """(size, alignment) of an LLVM type written as text."""
        text = text.strip()
        if text in self.memo:
            return self.memo[text]
        result = self._layout(text)
        self.memo[text] = result
        return result

    def _layout(self, text):
        if text in SCALARS:
            return SCALARS[text]
        if re.fullmatch(r"i[0-9]+", text):
            bits = int(text[1:])
            size = max(1, (bits + 7) // 8)
            align = 1
            while align < size and align < 16:
                align *= 2
            return ((size + align - 1) // align * align, align)
        if text.startswith("%"):
            body = self.named.get(text)
            if body is None or body == "opaque":
                return (0, 1)
            return self.layout(body)
        if text.startswith("<{") and text.endswith("}>"):
            return (sum(self.layout(t)[0] for t in split_fields(text[2:-2])), 1)
        if text.startswith("{") and text.endswith("}"):
            size, align = 0, 1
            for field in split_fields(text[1:-1]):
                field_size, field_align = self.layout(field)
                size = (size + field_align - 1) // field_align * field_align + field_size
                align = max(align, field_align)
            return ((size + align - 1) // align * align, align)
        match = re.fullmatch(r"\[([0-9]+) x (.+)\]", text)
        if match:
            element_size, element_align = self.layout(match.group(2))
            return (int(match.group(1)) * element_size, element_align)
        match = re.fullmatch(r"<([0-9]+) x (.+)>", text)
        if match:
            size = int(match.group(1)) * self.layout(match.group(2))[0]
            align = 1
            while align < size and align < 16:
                align *= 2
            return ((size + align - 1) // align * align, align)
        raise ValueError(f"unknown LLVM type: {text}")


def split_fields(text):
    """Split a struct body at its top-level commas."""
    fields, depth, start, quoted = [], 0, 0, False
    for i, char in enumerate(text):
        if char == '"':
            quoted = not quoted
        elif quoted:
            continue
        elif char in "{[<(":
            depth += 1
        elif char in "}]>)":
            depth -= 1
        elif char == "," and depth == 0:
            fields.append(text[start:i])
            start = i + 1
    if text[start:].strip():
        fields.append(text[start:])
    return [field.strip() for field in fields]


def loaded_type(line):
    """The type a `load` instruction reads, or None when the line holds no load."""
    match = LOAD.search(line)
    if not match:
        return None
    rest = line[match.end():]
    fields = split_fields(rest)
    return fields[0] if fields else None


def is_aggregate(text):
    return text.startswith(("%", "{", "[", "<{"))


class Locations:
    """Source positions from the debug metadata of one module."""

    def __init__(self, lines):
        self.nodes = {}
        for line in lines:
            match = METADATA.match(line)
            if match:
                self.nodes[match.group(1)] = (match.group(2), dict(FIELD.findall(match.group(3))))

    def describe(self, ref):
        node = self.nodes.get(ref)
        if node is None or node[0] != "DILocation":
            return ""
        fields = node[1]
        scope = fields.get("scope")
        seen = set()
        while scope and scope not in seen:
            seen.add(scope)
            kind, scope_fields = self.nodes.get(scope, ("", {}))
            if "file" in scope_fields:
                file_kind, file_fields = self.nodes.get(scope_fields["file"], ("", {}))
                if file_kind == "DIFile":
                    name = file_fields.get("filename", '""')[1:-1]
                    directory = file_fields.get("directory", '""')[1:-1]
                    path = name if name.startswith("/") or not directory else f"{directory}/{name}"
                    return f"{path}:{fields.get('line', '?')}"
            scope = scope_fields.get("scope")
        return f"line {fields.get('line', '?')}"


def scan(path, threshold, list_all):
    lines = Path(path).read_text().splitlines()
    named = {}
    for line in lines:
        match = NAMED_TYPE.match(line)
        if match:
            named[match.group(1)] = match.group(2).strip()
    types = Types(named)
    locations = Locations(lines)
    found = []
    function = None
    for line in lines:
        match = DEFINE.match(line)
        if match:
            function = match.group(1).strip('"')
            continue
        if line.startswith("}"):
            function = None
            continue
        if function is None:
            continue
        type_text = loaded_type(line)
        if type_text is None or not is_aggregate(type_text):
            continue
        size = types.layout(type_text)[0]
        if size >= threshold or list_all:
            debug = DEBUG_REF.search(line)
            where = locations.describe(debug.group(1)) if debug else ""
            found.append((size, function, type_text, where))
    return found


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--threshold", type=int, default=16384)
    parser.add_argument("--all", action="store_true")
    parser.add_argument("files", nargs="+")
    args = parser.parse_args()
    total = []
    for path in args.files:
        for size, function, type_text, where in scan(path, args.threshold, args.all):
            total.append(size)
            print(f"{size:>8} bytes  {type_text}  in {function}" + (f"  at {where}" if where else ""))
    if args.all:
        return 0
    if total:
        print(f"LARGE_VALUE_LOADS_FOUND {len(total)} whole-value load(s) of at least {args.threshold} bytes")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
