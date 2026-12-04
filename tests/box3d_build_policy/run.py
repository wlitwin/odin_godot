#!/usr/bin/env python3
"""Box3D backend policy of project builds.

stale    A project whose scripts do not import godot:box3d but which carries the
         backend an earlier Box3D build left (bin/box3d-runtime.json, the deployed
         library, its lock file and the remembered toolchain entry) builds and loads
         its SQLite-linked script library as an ordinary project, also when
         BOX3D_NATIVE_LIBRARY is set. The build says once why it ignored the backend
         and leaves those files as they were.
refusal  A Box3D project whose script library links SQLite fails at build time with a
         message that names the library and the admitted ones, before the core is
         built. The build-time check and the host's admission parser
         (core/box3d_admission_parser.odin) agree on an admitted Box3D consumer and a
         refused SQLite-linked library.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
TARGET = {"darwin": "macos", "linux": "linux"}[sys.platform]
EXT = ".dylib" if TARGET == "macos" else ".so"
NOTE = "Odin setup: ignoring the Box3D backend"
MARKER = "BOX3D_BUILD_POLICY_LOADED"


class Check:
    def __init__(self, native):
        self.native = native.resolve(strict=True)
        self.work = Path(tempfile.mkdtemp(prefix="odin-box3d-build-policy-")).resolve()
        self.godot = os.environ.get("GODOT", "/Applications/Godot.app/Contents/MacOS/Godot")
        print("Box3D build policy evidence:", self.work, flush=True)

    def require(self, condition, message, text=""):
        if not condition:
            if text:
                print(text[-6000:])
            raise SystemExit("BOX3D_BUILD_POLICY_FAIL: " + message)

    def project(self, name, physics=False, sqlite=True):
        project = self.work / name
        shutil.copytree(HERE / "project", project, ignore=shutil.ignore_patterns("bin", ".godot", "*.gen.odin"))
        if not sqlite:
            (project / "scripts/sqlite.odin").unlink()
        if physics:
            shutil.copyfile(HERE / "variants/physics.odin", project / "scripts/physics.odin")
        return project

    def environment(self, project, native=False, **extra):
        env = {key: value for key, value in os.environ.items()
               if not key.startswith("BOX3D_") and key not in ("ODIN_SCRIPTS_DLL", "SCRIPT_BUILD_FLAGS",
                                                                "SKIP_CORE", "BUILD_MODULES")}
        env.update(ODIN_GODOT_ROOT=str(ROOT), ODIN_SCRIPTS_DLL=str(project / "bin" / ("libodinscripts" + EXT)), **extra)
        if native:
            env["BOX3D_NATIVE_LIBRARY"] = str(self.native)
        return env

    def run(self, name, argv, env):
        log = self.work / (name + ".log")
        with log.open("w") as stream:
            result = subprocess.run([str(part) for part in argv], cwd=ROOT, env=env,
                                    stdout=stream, stderr=subprocess.STDOUT, timeout=600)
        text = log.read_text(errors="replace")
        print(name, "exit", result.returncode, flush=True)
        return result.returncode, text

    def build(self, name, project, env):
        return self.run(name, ["bash", ROOT / "build/build_scripts.sh", project], env)

    def load(self, name, project):
        code, text = self.run(name, [self.godot, "--headless", "--path", project, "--script", "test.gd"],
                              self.environment(project))
        self.require(code == 0 and MARKER in text, name + ": the SQLite-linked script library did not load", text)
        for bad in ("ODIN_BOX3D_MODULE_CONTRACT_REJECTED", "SCRIPT ERROR", "ODIN_SCRIPT_PANIC"):
            self.require(bad not in text, f"{name}: {bad}", text)

    def stale(self):
        project = self.project("stale")
        # Deploy the backend with the same profile step a Box3D build uses, then
        # remember it the way a successful build does.
        code, text = self.run("plant", [sys.executable, ROOT / "build/box3d_profile.py", "--native", self.native,
                                        "--runtime-dir", project / "bin", "--repo", ROOT, "--target", TARGET,
                                        "--state", self.work / "plant.json"], self.environment(project))
        self.require(code == 0, "could not deploy the backend to plant", text)
        remembered = project / ".godot/odin_godot/toolchain" / ("box3d_native_" + TARGET)
        remembered.parent.mkdir(parents=True)
        remembered.write_text(str(self.native) + "\n")
        planted = [project / "bin/box3d-runtime.json", project / "bin" / ("libogb3" + EXT),
                   project / "bin/.box3d-runtime.lock", remembered]
        before = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in planted}
        for name, native, origin in (("remembered", False, "remembered in " + str(remembered)),
                                     ("selected", True, "selected by BOX3D_NATIVE_LIBRARY")):
            code, text = self.build(name + "-build", project, self.environment(project, native))
            self.require(code == 0, name + ": the build failed", text)
            notes = [line for line in text.splitlines() if line.startswith(NOTE)]
            self.require(len(notes) == 1 and origin in notes[0] and "imports godot:box3d" in notes[0],
                         f"{name}: expected one note naming the backend {origin}", text)
            self.require("Box3D SDK profile" not in text, name + ": the build applied the Box3D profile", text)
            after = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None
                     for path in planted}
            self.require(after == before, name + ": the build changed the files an earlier build left")
            self.load(name + "-load", project)
        print("BOX3D_STALE_RECORD_OK", self.work)

    def probe(self):
        binary = self.work / "admission-probe"
        code, text = self.run("admission-probe-build", [os.environ.get("ODIN", "odin"), "build",
                                                        ROOT / "tests/box3d_modules/core/admission_probe",
                                                        "-collection:godot=" + str(ROOT), "-out:" + str(binary)],
                              os.environ.copy())
        self.require(code == 0, "the admission probe did not build", text)
        arch = "arm64" if platform.machine().lower() in ("arm64", "aarch64") else "x64"
        return lambda library: json.loads(subprocess.run([str(binary), str(library), arch], check=True,
                                                         capture_output=True, text=True).stdout)

    def inspect(self, name, library):
        return self.run(name, [sys.executable, ROOT / "build/box3d_profile.py", "--inspect-consumer", library,
                               "--target", TARGET], os.environ.copy())

    def refusal(self):
        admit = self.probe()
        project = self.project("box3d-sqlite", physics=True)
        code, text = self.build("refused-build", project, self.environment(project, native=True))
        refusal = [line for line in text.splitlines() if line.startswith("Box3D SDK profile:")]
        self.require(code != 0 and len(refusal) == 1, "the Box3D build did not refuse the SQLite-linked library", text)
        allowed = "@rpath/libogb3.dylib" if TARGET == "macos" else "libogb3.so"
        for part in ("libodinscripts" + EXT, "libsqlite3", "refuses", allowed, "REPLAY_SQLITE_LIBRARY"):
            self.require(part in refusal[0], "the refusal does not mention " + part, text)
        self.require(not (project / "bin" / ("libodin_godot" + EXT)).exists(),
                     "the core was built before the refusal", text)

        # The same Box3D project without SQLite builds, and both rules admit its library.
        project = self.project("box3d", physics=True, sqlite=False)
        code, text = self.build("admitted-build", project, self.environment(project, native=True, SKIP_CORE="1"))
        self.require(code == 0 and "Box3D SDK profile" not in text, "the Box3D project without SQLite failed", text)
        library = project / "bin" / ("libodinscripts" + EXT)
        code, text = self.inspect("admitted-inspect", library)
        self.require(code == 0, "the build-time check refused an admitted Box3D consumer", text)
        verdict = admit(library)
        self.require(verdict["error"] == "None" and verdict["canonical"], "the host refused a Box3D consumer: "
                     + json.dumps(verdict))

        # An ordinary SQLite-linked library: both rules refuse it.
        project = self.project("ordinary")
        code, text = self.build("ordinary-build", project, self.environment(project, SKIP_CORE="1"))
        self.require(code == 0, "the ordinary SQLite project failed to build", text)
        library = project / "bin" / ("libodinscripts" + EXT)
        code, text = self.inspect("refused-inspect", library)
        self.require(code != 0 and "libsqlite3" in text, "the build-time check admitted a SQLite-linked library", text)
        verdict = admit(library)
        self.require(verdict["error"] == "Noncanonical_Native", "the host admitted a SQLite-linked library: "
                     + json.dumps(verdict))
        print("BOX3D_LINK_REFUSAL_OK", self.work)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("case", choices=("stale", "refusal"))
    parser.add_argument("--native-library", type=Path, required=True)
    args = parser.parse_args()
    check = Check(args.native_library)
    check.stale() if args.case == "stale" else check.refusal()


if __name__ == "__main__":
    main()
