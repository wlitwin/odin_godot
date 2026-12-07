"""Compile Replay's feature boundaries and check their compiler-visible API."""

from pathlib import Path
import json
import os
import re
import subprocess
import sys


root = Path(sys.argv[1]).resolve()
out = Path(sys.argv[2]).resolve()
out.mkdir(parents=True, exist_ok=True)
if (out / 'result.json').exists():
    raise SystemExit('Choose a fresh Replay package output directory.')
odin = os.environ.get('ODIN', 'odin')
collection = f'-collection:godot={root}'
core = 'replay/godot'
features = ['transport', 'storage', 'debug']
targets = {'native': [], 'wasm': ['-target:freestanding_wasm32']}


def run(arguments, log_name):
    result = subprocess.run(
        [odin, *arguments], cwd=root, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, timeout=120,
    )
    (out / log_name).write_text(result.stdout)
    return result


def require(condition, message, log_name=None):
    if not condition:
        detail = f'; inspect {out / log_name}' if log_name else ''
        raise SystemExit(f'{message}{detail}')


# Establish that every canonical import is usable before interpreting any
# expected failure. Missing dependencies or syntax errors must fail this gate.
positive = []
for target, flags in targets.items():
    log_name = f'canonical-{target}.log'
    checked = run([
        'check', str(root / 'tests/replay_packages/fixture'), collection,
        '-no-entry-point', *flags,
    ], log_name)
    require(checked.returncode == 0, f'Canonical package imports failed ({target})', log_name)
    positive.append(target)

# Checking an object cannot detect an unwanted foreign archive dependency.
# Link the value-only surface with a deliberately missing physics library;
# importing Session (with its presentation and input helpers) or debug must
# not ask the linker for it.
missing_physics = out / 'deliberately-missing-libogb3.a'
require(not missing_physics.exists(), 'Missing-library control unexpectedly exists')
native_library = out / ('value-only.dylib' if sys.platform == 'darwin' else 'value-only.so')
linked = run([
    'build', str(root / 'tests/replay_packages/fixture'), collection,
    '-build-mode:dll', '-no-entry-point',
    '-define:BOX3D_LIBRARY=' + str(missing_physics),
    '-define:BOX3D_REQUIRE_DOMAIN=true', '-out:' + str(native_library),
], 'value-only-link.log')
require(linked.returncode == 0 and native_library.is_file(),
        'Value-only Replay feature imports require a native physics library', 'value-only-link.log')


def public_names(package):
    log_name = package.replace('/', '_') + '.doc'
    document = run(['doc', str(root / package), collection], log_name)
    # Pinned Odin returns status 1 even when doc emits a complete valid listing.
    # Validate the listing after successful compilation instead of accepting a
    # failed command or an empty inventory as evidence of a small API.
    package_name = 'replay_godot' + ('' if package == core else '_' + package.rsplit('/', 1)[1])
    require(
        re.search(rf'^package {re.escape(package_name)}\s*$', document.stdout, re.MULTILINE),
        f'Missing compiler documentation for {package}', log_name,
    )
    require('\tprocedures\n' in document.stdout and '\ttypes\n' in document.stdout,
            f'Incomplete compiler documentation for {package}', log_name)
    names = re.findall(r'^\t\t([A-Za-z_]\w*)\s*::', document.stdout, re.MULTILINE)
    require(names and len(names) == len(set(names)), f'Invalid public inventory for {package}', log_name)
    return set(names)


inventories = {core: public_names(core)}
for feature in features:
    package = f'{core}/{feature}'
    inventories[package] = public_names(package)
root_names = inventories[core]
require('physics_presentation_frame' not in root_names,
        'Core re-exports the native physics checkpoint reader')
require({'Session', 'Room', 'Party', 'session_open', 'session_close'} <= root_names,
        'Core inventory lost required session owners')
session_additions = {
    'session_options_check', 'session_setup_message', 'session_setup_report',
    'Presentation_Context', 'session_presentation', 'presentation_same_scope', 'session_correction',
    'Contact_View', 'Render_Clock', 'Render_Sample', 'Render_Cursor', 'session_render_sample', 'session_render_events',
    'sample_value', 'session_wait_message',
}
require(session_additions <= root_names,
        f'Missing public Session declarations: {sorted(session_additions - root_names)}')
require('session_setup_fail' not in root_names, 'Internal setup error writer is public')
# The Inspector's Session group and its merge into Session_Options, the
# counterpart of kboot.Settings, and the link-simulation launch settings
# (launch.link) Replay applies (replay/godot/settings.odin).
settings_additions = {'Settings', 'settings_options', 'settings_role', 'session_role', 'settings_link', 'LINK_SETTINGS'}
require(settings_additions <= root_names,
        f'Missing public Session group declarations: {sorted(settings_additions - root_names)}')
# The root also holds the ordinary game path's presentation, authoring and
# input helpers (view pools, script bindings, effect and audio routes, bake and
# level helpers, input samplers, signal actions and intents: 166 declarations),
# so a script needs one Godot-facing Replay import. Report and Entity_View name
# the definitions and view types those helpers return, so a starter script
# needs neither of those packages.
presentation_additions = {
    'Script_View', 'Script_Binding', 'View_Pool2', 'Nodes2', 'Effect_Route2', 'Audio_Route', 'Presentation',
    'presentation_frame', 'present_values', 'Bake_Context', 'bake_point', 'bake_rects', 'session_tick_phase',
    'Input_Binding', 'sample_axis', 'sample_controls', 'bind_key', 'Signal_Action', 'session_bound_action',
    'Report', 'Entity_View',
}
require(presentation_additions <= root_names,
        f'Missing public presentation and input declarations: {sorted(presentation_additions - root_names)}')
core_limit = 160 + len(session_additions) + len(settings_additions) + 166 + 2
require(len(root_names) <= core_limit,
        f'Core Replay Godot surface grew to {len(root_names)} declarations (limit {core_limit})')
for package, names in inventories.items():
    if package != core:
        duplicated = sorted(root_names & names)
        require(not duplicated, f'Core re-exports feature declarations from {package}: {duplicated}')

# Representative moved types must also fail actual name lookup in client code;
# checking a documentation listing alone cannot establish compiler visibility.
probes = {
    'Enet': 'rgd.Enet',
    'Storage_Error': 'rgd.Storage_Error',
    'Debug_Overlay': 'rgd.Debug_Overlay',
}
probe = out / 'negative'
probe.mkdir(exist_ok=False)
negative = []
for symbol, expression in probes.items():
    (probe / 'probe.odin').write_text(
        'package replay_packages_negative\n'
        'import rgd "godot:replay/godot"\n'
        f'Leaked :: {expression}\n'
    )
    for target, flags in targets.items():
        log_name = f'absent-{symbol}-{target}.log'
        rejected = run(['check', str(probe), collection, '-no-entry-point', *flags], log_name)
        require(rejected.returncode != 0, f'Root still exposes {symbol} ({target})', log_name)
        expected = rf"'{re.escape(symbol)}' is not (?:declared|exported) by 'rgd'"
        require(re.search(expected, rejected.stdout),
                f'Root absence probe failed for an unrelated reason: {symbol} ({target})', log_name)
        negative.append({'symbol': symbol, 'target': target})


def imports(file):
    text = file.read_text()
    for match in re.finditer(r'^\s*import\s+(?:(?:\w+|\.)\s+)?"([^"\n]+)"', text, re.MULTILINE):
        target = match[1]
        if target.startswith('godot:'):
            destination = root / target.removeprefix('godot:')
        elif ':' not in target:
            destination = file.parent / target
        else:
            continue
        yield destination.resolve()


core_directory = root / core
optional_directories = [core_directory / feature for feature in ['debug', 'physics']]
edges = []
for file in sorted(core_directory.glob('*.odin')):
    for destination in imports(file):
        require(not any(destination == forbidden or forbidden in destination.parents
                        for forbidden in optional_directories),
                f'Core imports an optional feature: {file.relative_to(root)} -> {destination}')
        edges.append(str(file.relative_to(root)))
for feature in ['transport', 'storage', 'internal/wire']:
    for file in sorted((core_directory / feature).rglob('*.odin')):
        for destination in imports(file):
            require(destination != core_directory,
                    f'Foundational package imports core: {file.relative_to(root)}')
            edges.append(str(file.relative_to(root)))

result = {
    'pass': True,
    'canonical_targets': positive,
    'negative_probes': negative,
    'public_declarations': {package: len(names) for package, names in inventories.items()},
    'core_limit': core_limit,
    'import_files_checked': len(set(edges)),
    'feature_reexports': False,
    'value_only_native_link': True,
    'missing_physics_library': str(missing_physics),
}
(out / 'result.json').write_text(json.dumps(result, indent=2) + '\n')
print(f'REPLAY_PACKAGES_OK core={len(root_names)} limit={core_limit} {out}')
