"""Build-time dependency check for Box3D script libraries on small synthetic images.

tests/box3d_build_policy compares the same check with the host's admission parser
on real libraries; these cases also cover ELF on hosts that cannot link Linux code.
"""
from pathlib import Path
import struct
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "build"))
import box3d_profile

SYSTEM = "/usr/lib/libSystem.B.dylib"
BACKEND = "@rpath/libogb3.dylib"
SQLITE = "/usr/lib/libsqlite3.dylib"


def macho(*dependencies):
    commands = b""
    for command, name in dependencies:
        text = name.encode() + b"\0"
        size = (24 + len(text) + 7) // 8 * 8
        commands += struct.pack("<IIIIII", command, size, 24, 2, 0x10000, 0x10000) + text.ljust(size - 24, b"\0")
    header = struct.pack("<IiiIIIII", 0xfeedfacf, 0x100000c, 0, 6, len(dependencies), len(commands), 0, 0)
    return header + commands


def universal(slice_bytes):
    offset = 4096
    head = struct.pack(">II", 0xcafebabe, 1) + struct.pack(">IIIII", 0x100000c, 0, offset, len(slice_bytes), 12)
    return head.ljust(offset, b"\0") + slice_bytes


def elf(machine, needed, extra_tags=()):
    strings = b"\0"
    entries = []
    for name in needed:
        entries.append((1, len(strings)))
        strings += name.encode() + b"\0"
    entries += [(tag, 0) for tag in extra_tags] + [(0, 0)]
    dynamic = b"".join(struct.pack("<qQ", tag, value) for tag, value in entries)
    strings_at = 64
    dynamic_at = (strings_at + len(strings) + 7) // 8 * 8
    sections_at = dynamic_at + len(dynamic)

    def section(kind, offset, size, link=0):
        return struct.pack("<IIQQQQIIQQ", 0, kind, 0, 0, offset, size, link, 0, 1, 0)

    sections = section(0, 0, 0) + section(3, strings_at, len(strings)) + section(6, dynamic_at, len(dynamic), 1)
    header = b"\x7fELF\x02\x01\x01" + b"\0" * 9 + struct.pack("<HHIQQQIHHHHHH", 3, machine, 1, 0, 0, sections_at,
                                                               0, 64, 56, 0, 64, 3, 1)
    return header + strings + b"\0" * (dynamic_at - strings_at - len(strings)) + dynamic + sections


class DependencyTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def refused(self, data, target, name="libodinscripts.dylib"):
        path = Path(self.tmp.name) / name
        path.write_bytes(data)
        return box3d_profile.refused_dependencies(path, target)[0]

    def test_macos_admits_only_the_host_rule(self):
        self.assertEqual(self.refused(macho((0xc, SYSTEM), (0xc, BACKEND)), "macos"), [])
        self.assertEqual(self.refused(macho((0xc, SYSTEM), (0x80000018,
                                            "/System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa")), "macos"), [])
        self.assertEqual(self.refused(macho((0xc, SYSTEM), (0xc, BACKEND), (0xc, SQLITE)), "macos"), [SQLITE])
        self.assertEqual(self.refused(macho((0x80000018, BACKEND)), "macos"), [BACKEND + " (weak)"])
        self.assertEqual(self.refused(macho((0x8000001f, SYSTEM)), "macos"), [SYSTEM + " (re-exported)"])
        self.assertEqual(self.refused(universal(macho((0xc, SYSTEM), (0xc, SQLITE))), "macos"), [SQLITE])

    def test_linux_admits_only_the_host_rule(self):
        admitted = ["libogb3.so", "libc.so.6", "libm.so.6"]
        self.assertEqual(self.refused(elf(62, admitted + ["ld-linux-x86-64.so.2"]), "linux", "a.so"), [])
        self.assertEqual(self.refused(elf(183, admitted + ["ld-linux-aarch64.so.1"]), "linux", "a.so"), [])
        self.assertEqual(self.refused(elf(183, ["ld-linux-x86-64.so.2"]), "linux", "a.so"), ["ld-linux-x86-64.so.2"])
        self.assertEqual(self.refused(elf(62, admitted + ["libsqlite3.so.0"]), "linux", "a.so"), ["libsqlite3.so.0"])
        self.assertEqual(len(self.refused(elf(62, admitted, [0x7fffffff]), "linux", "a.so")), 1)

    def test_refusal_names_the_library_and_the_admitted_ones(self):
        path = Path(self.tmp.name) / "libodinscripts_arena.dylib"
        path.write_bytes(macho((0xc, SYSTEM), (0xc, BACKEND), (0xc, SQLITE)))
        with self.assertRaises(box3d_profile.ProfileError) as raised:
            box3d_profile.check_consumer_dependencies(path, "macos")
        message = str(raised.exception)
        for part in ("libodinscripts_arena.dylib", SQLITE, BACKEND, SYSTEM, "REPLAY_SQLITE_LIBRARY"):
            self.assertIn(part, message)


if __name__ == "__main__":
    unittest.main()
