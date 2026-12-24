"""Build the matching Box3D shared image for a desktop cross export.

A native build with passing tests is the source and capacity reference.
The target evidence records a cross build and binary checks, never a
claim to have executed the target's test suite on the build host.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import tempfile

import box3d_capacity as capacity
from box3d_profile import native_input, sha, current_target
from box3d_source import prepare_source

ROOT = Path(__file__).resolve().parents[1]
SYSTEM = {"linux": "Linux", "windows": "Windows", "macos": "Darwin"}
LIB = {"linux": "libogb3.so", "windows": "ogb3.dll", "macos": "libogb3.dylib"}


def build(target, arch, reference, cache):
    host = native_input(reference, ROOT, current_target())
    if not host['shared_metadata_executed']:
        raise ValueError("The reference must be executable on the build host")
    if target == current_target() and arch == ('arm64' if platform.machine() == 'aarch64' else platform.machine()):
        raise ValueError("Use build_box3d.sh for the native target")
    if arch != "x86_64" and not (target in ("macos", "linux") and arch == "arm64"):
        raise ValueError("Expected desktop x86_64 or Linux/macOS arm64")
    cache.mkdir(parents=True, exist_ok=True)
    dep = json.loads((ROOT / "box3d/dependency.json").read_text())
    engine = prepare_source(ROOT, cache, dep)
    flags = ["-DCMAKE_SYSTEM_NAME=" + SYSTEM[target], "-DCMAKE_SYSTEM_PROCESSOR=" + arch,
             "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_TESTING=OFF", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
             *capacity.cmake_flags(host['capacity_profile'])]
    if target == 'macos':
        flags.append("-DCMAKE_OSX_ARCHITECTURES=" + arch)
    else:
        tool = "LINUX_ARM64" if target == "linux" and arch == "arm64" else target.upper()
        flags.append("-DCMAKE_C_COMPILER=" + os.environ["ODIN_CROSS_" + tool + "_CC"])
    if target == 'windows':
        libs = " ".join("-L"+d for d in shlex.split(os.environ.get("ODIN_CROSS_WINDOWS_LIBDIRS", "")))
        flags += ["-DCMAKE_EXE_LINKER_FLAGS=" + libs,
                  "-DCMAKE_SHARED_LINKER_FLAGS=" + libs + " -static-libgcc -Wl,--export-all-symbols"]
    key = hashlib.sha256(json.dumps([host['native_manifest_sha256'], flags, sha(Path(__file__))]).encode()).hexdigest()
    result = cache / 'build' / ('cross-' + target + '-' + arch) / key
    result.parent.mkdir(parents=True, exist_ok=True)
    dest = result / LIB[target]
    if dest.is_file():
        native_input(dest, ROOT, target, cross=True)
        return dest
    with tempfile.TemporaryDirectory(dir=result.parent) as name:
        tmp = Path(name)
        if target == 'windows':
            config = tmp / 'mingw.cmake'
            config.write_text('cmake_language(DEFER CALL set_target_properties ogb3_shared PROPERTIES PREFIX "")\n')
            flags.append("-DCMAKE_PROJECT_INCLUDE=" + str(config))
        env = dict(os.environ, NIX_DONT_SET_RPATH_x86_64_unknown_linux_gnu='1',
                   NIX_DONT_SET_RPATH_aarch64_unknown_linux_gnu='1')
        subprocess.run(['cmake', '-S', ROOT / 'box3d/native', '-B', tmp, *flags,
                        '-DOGB3_ENGINE_SOURCE=' + str(engine)], check=True, env=env)
        subprocess.run(['cmake', '--build', tmp, '--parallel', os.getenv('JOBS','6')], check=True, env=env)
        for command in json.loads((tmp/'compile_commands.json').read_text()):
            words = shlex.split(command['command'])
            if ('-ffast-math' in words or '-Ofast' in words or '-ffp-contract=fast' in words or
                    not {'-UNDEBUG', '-fno-fast-math', '-ffp-contract=off'}.issubset(words) or
                    words.index('-UNDEBUG') < max((i for i,w in enumerate(words) if w=='-DNDEBUG'), default=-1)):
                raise ValueError('Incompatible native compile flags')
        outputs = [LIB[target], 'libogb3.a', 'native-domain-identity.txt']
        if target == 'windows':
            outputs.append('libogb3.dll.a')
        record = dict(configuration='Release', ctest='not_run', target=target, machine=arch,
                      reference=str(reference.resolve()), reference_sha256=host['native_manifest_sha256'],
                      native_sources=host['native_sources'], capacity_profile=host['capacity_profile'],
                      capacity_fingerprint=capacity.fingerprint(host['capacity_profile']), archive_sha256=sha(tmp/'libogb3.a'),
                      outputs={f:sha(tmp/f) for f in outputs})
        stage = tmp / 'output'
        stage.mkdir()
        for f in outputs:
            shutil.copy2(tmp/f,stage/f)
        (stage/'build-manifest.json').write_text(json.dumps(record,indent=2,sort_keys=True)+'\n')
        native_input(stage/LIB[target], ROOT, target, cross=True)
        stage.rename(result)
    return dest


if __name__ == '__main__':
    p=argparse.ArgumentParser()
    p.add_argument('target',choices=SYSTEM)
    p.add_argument('reference',type=Path)
    p.add_argument('cache',type=Path)
    p.add_argument('--arch',default='x86_64')
    args=p.parse_args()
    print(build(args.target, args.arch, args.reference, args.cache))
