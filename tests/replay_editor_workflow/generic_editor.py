"""A second game uses only declared actions and the dock's built-in actions.

The editor runs with a PATH that has no Python. The dock builds through
build/build_scripts.sh, which reuses the interpreter its first build recorded,
and runs validation scenes with Godot; it never starts Python itself.
"""
from pathlib import Path
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile

from minimal_path import without_python

ROOT = Path(__file__).resolve().parents[2]
work = Path(os.environ.get('REPLAY_GENERIC_OUT') or tempfile.mkdtemp(prefix='replay-generic-editor-')).resolve()
project = work / 'project'
(project / 'scripts').mkdir(parents=True)
(project / 'scripts/orbit.odin').write_text('''//gd:extends Resource
//gd:class OrbitDef
package orbit_tools
import gd "godot:godot"
OrbitDef :: struct {owner:gd.Resource,radius:gd.Int `gd:"export"`}
''')
(project / 'orbit.tres').write_text('''[gd_resource type="Resource" load_steps=2 format=3]
[ext_resource type="Script" path="res://scripts/orbit.odin" id="1"]
[resource]
script=ExtResource("1")
radius=5
''')
(project / 'preview.tscn').write_text('[gd_scene format=3]\n[node name="OrbitPreview" type="Node2D"]\n')
(project / 'validate.tscn').write_text('''[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://validate.gd" id="1"]
[node name="ValidateOrbit" type="Node"]
script=ExtResource("1")
''')
(project / 'validate.gd').write_text('''extends Node
func _ready():
    var resource = load("res://orbit.tres")
    var good = resource != null and resource.radius > 0 and resource.radius <= 20
    var report = {"ok":good,"message":"Orbit validated" if good else "Invalid orbit radius","issues":[]}
    if not good: report.issues.append({"source":"res://orbit.tres","path":"radius","message":"Radius must be 1–20."})
    var file = FileAccess.open(OS.get_environment("REPLAY_AUTHORING_REPORT"),FileAccess.WRITE)
    file.store_string(JSON.stringify(report));file.close()
    resource = null
    await get_tree().process_frame
    get_tree().quit(0 if good else 1)
''')
# A scene that never finishes exercises the scene timeout and cancellation.
(project / 'stall.tscn').write_text('''[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://stall.gd" id="1"]
[node name="Stall" type="Node"]
script=ExtResource("1")
''')
(project / 'stall.gd').write_text('''extends Node
func _ready():
    var record = FileAccess.open(OS.get_environment("REPLAY_AUTHORING_REPORT").get_base_dir().path_join("stall.pid"), FileAccess.WRITE)
    record.store_string(str(OS.get_process_id()))
    record.close()
''')
(project / 'replay_authoring.json').write_text(json.dumps({'version': 1, 'title': 'Orbit tools', 'actions': [
    {'id': 'check-orbit', 'label': 'Validate orbit', 'kind': 'run_scene', 'scene': 'res://validate.tscn'},
    {'id': 'preview-orbit', 'label': 'Open orbit preview', 'kind': 'open_scene', 'scene': 'res://preview.tscn'},
    {'id': 'stall-briefly', 'label': 'Stall for two seconds', 'kind': 'run_scene', 'scene': 'res://stall.tscn', 'timeout': 2},
    {'id': 'stall', 'label': 'Stall', 'kind': 'run_scene', 'scene': 'res://stall.tscn', 'timeout': 600}]}, indent=2))
(project / 'project.godot').write_text('''config_version=5
[application]
config/name="Orbit authoring"
[rendering]
renderer/rendering_method="gl_compatibility"
[editor_plugins]
enabled=PackedStringArray("res://addons/replay_authoring/plugin.cfg", "res://addons/acceptance/plugin.cfg")
''')
shutil.copy2(ROOT / 'tests/ui_bindings/odin_godot.gdextension', project / 'odin_godot.gdextension')
addon = project / 'addons/acceptance'
addon.mkdir(parents=True)
shutil.copy2(Path(__file__).with_name('generic_editor.gd'), addon / 'plugin.gd')
(addon / 'plugin.cfg').write_text('[plugin]\nname="Generic authoring acceptance"\nscript="plugin.gd"\n')
godot = os.environ.get('GODOT', '/Applications/Godot.app/Contents/MacOS/Godot')
env = {**os.environ, 'ODIN_GODOT_ROOT': str(ROOT)}
env.pop('ODIN_SCRIPTS_DLL', None)
print('Generic authoring evidence:', work, flush=True)


def run(name, command, environment):
    with (work / (name + '.log')).open('w') as output:
        result = subprocess.run(list(map(str, command)), env=environment, stdout=output, stderr=subprocess.STDOUT, timeout=300)
    text = (work / (name + '.log')).read_text()
    assert result.returncode == 0 and not re.search(r'SCRIPT ERROR|\nERROR:|leaked at exit|resources still in use', text), text[-7000:]
    return text


run('build', ['bash', ROOT / 'build/build_scripts.sh', project], env)
run('import', [godot, '--headless', '--editor', '--path', project, '--quit-after', '120'], env)
run('wait', [sys.executable, ROOT / 'tests/replay_comparison/wait_builds.py', project, work / 'wait.json'], env)
# A GUI launch need not inherit the development shell, and the dock must not
# need Python: the editor's PATH has neither Odin nor Python. The build uses
# the compiler and interpreter its first build recorded.
gui_env = {k: v for k, v in env.items() if k not in ['ODIN', 'OLS', 'ODINFMT', 'EMCC', 'SGEN_BIN', 'ODIN_GODOT_PYTHON']}
gui_env.update({'PATH': without_python(work / 'path'), 'GENERIC_AUTHORING_CHECK': '1'})
assert shutil.which('odin', path=gui_env['PATH']) is None
try:
    text = run('editor', [godot, '--headless', '--editor', '--path', project], gui_env)
except BaseException:
    # A failed or timed-out editor run cannot stop the stalling scenes it
    # started; stop them here so they do not outlive the check.
    for record in (project / '.godot/replay_authoring/jobs').glob('stall*/stall.pid'):
        try:
            os.kill(int(record.read_text()), signal.SIGKILL)
        except (ProcessLookupError, ValueError):
            pass
    raise
assert 'REPLAY_GENERIC_AUTHORING_OK' in text
# Timed-out and cancelled validation processes are gone, not left running.
stopped = sorted((project / '.godot/replay_authoring/jobs').glob('stall*/stall.pid'))
assert len(stopped) == 2, stopped
for record in stopped:
    try:
        os.kill(int(record.read_text()), 0)
    except ProcessLookupError:
        continue
    raise AssertionError('validation process survived: ' + str(record))
(work / 'report.json').write_text(json.dumps({'declared_actions_only': True, 'no_status_poll': True,
    'built_in_scene_action': True, 'saved_toolchain': True, 'no_python_on_path': True, 'clickable_issue': True,
    'validation_without_baked_status': True, 'preview_without_worker': True,
    'scene_timeout': True, 'cancellation': True, 'unsaved_tracking': True}, indent=2) + '\n')
print('REPLAY_GENERIC_AUTHORING_OK')
