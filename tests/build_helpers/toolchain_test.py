from pathlib import Path
import concurrent.futures
import json
import os
import re
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "build"))
import toolchain


class ToolchainTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.project = Path(self.tmp.name).resolve()
        self.odin = self.project / "compiler with spaces"
        self.odin.write_text("#!/bin/sh\nexit 0\n")
        self.odin.chmod(0o755)

    def test_reopen_without_shell_uses_remembered_paths(self):
        with patch.dict(os.environ, {"PATH": ""}, clear=True):
            first = toolchain.resolved(self.project, "macos", {"ODIN": str(self.odin)})
            toolchain.remember(self.project, ROOT, first)
            second = toolchain.resolved(self.project, "macos", {})
        self.assertEqual(first, second)
        self.assertEqual(toolchain.read_cache(self.project)["root"], str(ROOT))

    def test_explicit_missing_compiler_is_actionable(self):
        with patch.dict(os.environ, {"PATH": ""}, clear=True):
            toolchain.remember(self.project, ROOT, {"odin": str(self.odin)})
            with self.assertRaisesRegex(ValueError, "ODIN executable not found"):
                toolchain.resolved(self.project, "macos", {"ODIN": "/missing/odin"})

    def test_stale_or_corrupt_cache_does_not_invent_a_compiler(self):
        path = toolchain.cache_path(self.project) / "odin"
        path.parent.mkdir(parents=True)
        with patch.dict(os.environ, {"PATH": ""}, clear=True):
            for data in ('invalid', '[]', '/missing/compiler', '\x00corrupt'):
                path.write_text(data)
                with self.subTest(data=data), self.assertRaisesRegex(ValueError, "Odin compiler not found"):
                    toolchain.resolved(self.project, "macos", {})

    def write(self, relative, text):
        path = self.project / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def uses(self, *scripts):
        return toolchain.uses_box3d(ROOT, toolchain.script_folders(self.project, scripts))

    def test_backend_selection_is_target_specific_and_missing_input_fails(self):
        self.write("scripts/game.odin", 'package game\nimport b "godot:box3d"\n')
        native = self.project / "libogb3.dylib"
        web = self.project / "libogb3.a"
        native.touch()
        web.touch()
        toolchain.remember(self.project, ROOT, {"box3d_native_macos": str(native), "box3d_web": str(web)})
        cache = toolchain.read_cache(self.project)
        self.assertEqual(toolchain.resolve_backend(self.project, "native_macos", "macos", cache, {}), str(native))
        self.assertEqual(toolchain.resolve_backend(self.project, "native_linux", "linux", cache, {}), "")
        self.assertEqual(toolchain.resolve_backend(self.project, "web", "web", cache, {}), str(web))
        native.unlink()
        with self.assertRaisesRegex(ValueError, "BOX3D_NATIVE_LIBRARY"):
            toolchain.resolve_backend(self.project, "native_macos", "macos", cache, {})

    def test_existing_deployment_migrates_without_new_configuration(self):
        self.write("modules/physics/world.odin", 'package physics\nimport "godot:box3d"\n')
        source = self.project / "libogb3.dylib"
        source.touch()
        record = self.write("bin/box3d-runtime.json", json.dumps({"target": "macos", "source_library": str(source)}))
        self.assertEqual(toolchain.resolve_backend(self.project, "native_macos", "macos", {}, {}), str(source))
        self.assertEqual(toolchain.resolve_backend(self.project, "native_linux", "linux", {}, {}), "")

    def test_backend_left_by_an_earlier_build_is_ignored_without_box3d(self):
        self.write("scripts/service.odin", 'package service\nimport "godot:replay/authority/sqlite"\n')
        # The selected files may be gone too: an ignored backend is never validated.
        missing = str(self.project / "deleted/libogb3.dylib")
        record = self.write("bin/box3d-runtime.json", json.dumps({"target": "macos", "source_library": missing}))
        cache = toolchain.cache_path(self.project) / "box3d_native_macos"
        for label, cached, env, origin in (
                ("record", {}, {}, "recorded in " + str(record)),
                ("cache", {"box3d_native_macos": missing}, {}, "remembered in " + str(cache)),
                ("environment", {}, {"BOX3D_NATIVE_LIBRARY": missing}, "selected by BOX3D_NATIVE_LIBRARY")):
            with self.subTest(label):
                notes = []
                self.assertEqual(toolchain.resolve_backend(self.project, "native_macos", "macos", cached, env,
                                                           notes=notes), "")
                self.assertEqual(len(notes), 1)
                self.assertIn(origin, notes[0])
                self.assertIn("imports godot:box3d", notes[0])
        with patch.dict(os.environ, {"PATH": ""}, clear=True):
            toolchain.remember(self.project, ROOT, {"box3d_native_macos": missing, "box3d_web": missing})
            values = toolchain.resolved(self.project, "macos", {"ODIN": str(self.odin)})
            self.assertEqual(values["box3d_native_macos"], "")
            self.assertEqual(toolchain.resolved(self.project, "web", {"ODIN": str(self.odin)})["box3d_web"], "")
            # Remembering this build stores no backend, and the earlier entry stays as it was.
            toolchain.remember(self.project, ROOT, values)
        self.assertEqual(cache.read_text(), missing + "\n")
        self.assertTrue(record.is_file())

    def test_box3d_use_follows_the_import_graph(self):
        self.assertFalse(self.uses())
        self.write("scripts/notes.odin", 'package game\n// import "godot:box3d"\nimport "godot:box3d/limits"\n')
        self.assertFalse(self.uses(), "a comment or a package without the backend is not Box3D use")
        self.write("scripts/old.gen.odin", 'package game\nimport b "godot:box3d"\n')
        self.assertFalse(self.uses(), "generated sources are not scanned")
        self.write("scripts/game.odin", 'package game\nimport k "godot:kit/physics"\n')
        self.assertTrue(self.uses(), "kit/physics imports godot:box3d")
        (self.project / "scripts/game.odin").unlink()
        self.write("scripts/game.odin", 'package game\n@(require) import "../shared/rules"\n')
        self.write("shared/rules/rules.odin", 'package rules\nimport b "godot:box3d"\n')
        self.assertTrue(self.uses(), "a relative import into shared/ reaches godot:box3d")
        (self.project / "shared/rules/rules.odin").unlink()
        self.assertFalse(self.uses())
        self.write("modules/arena/arena.odin", 'package arena\nimport "godot:replay/physics"\n')
        self.assertTrue(self.uses(), "one module using Box3D makes the whole project use it")
        (self.project / "modules/arena/arena.odin").unlink()
        self.write("elsewhere/main.odin", 'package main\nimport "godot:box3d"\n')
        self.assertFalse(self.uses())
        self.assertTrue(self.uses(self.project / "elsewhere"), "a folder the build compiles counts")

    def test_generated_imports_do_not_reach_box3d(self):
        # uses_box3d skips generated sources because neither scriptgen's fixed imports
        # nor the framework's generated bindings reach godot:box3d. An import that did
        # would make that skip wrong.
        source = (ROOT / "scriptgen/generate.odin").read_text()
        imported = set(re.findall(r'import_fixed\(&t, "godot:([^"]+)"', source))
        self.assertIn("kit/sim", imported)
        framework = [path for path in ROOT.iterdir() if path.is_dir() and not path.name.startswith(".")
                     and path.name not in ("tests", "examples", "docs", "node_modules", "dist")]
        for generated in (source for folder in framework for source in folder.rglob("*.gen.odin")):
            for name in toolchain.IMPORT.findall(generated.read_text(errors="replace")):
                self.assertIn(":", name, f"{generated} imports a relative path")
                if name.startswith("godot:"):
                    imported.add(name.removeprefix("godot:"))
        self.assertIn("gdext", imported)
        for path in sorted(imported):
            with self.subTest(path):
                self.assertFalse(toolchain.uses_box3d(ROOT, [ROOT / path]))

    def test_concurrent_successes_preserve_both_backend_selections(self):
        toolchain.cache_path(self.project).mkdir(parents=True)
        with concurrent.futures.ThreadPoolExecutor() as pool:
            futures = [pool.submit(toolchain.remember, self.project, ROOT, {key: value})
                       for key, value in [("odin", str(self.odin)), ("box3d_native_macos", "/native"), ("box3d_web", "/web")]]
            for future in futures:
                future.result()
        cache = toolchain.read_cache(self.project)
        self.assertEqual(cache["odin"], str(self.odin))
        self.assertEqual(cache["box3d_native_macos"], "/native")
        self.assertEqual(cache["box3d_web"], "/web")


if __name__ == "__main__":
    unittest.main()
