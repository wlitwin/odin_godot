"""Authoring requests reject invalid contracts before game work starts.

The dock checks replay_authoring.json in GDScript (replay/editor/manifest.gd)
and project Python workers check it again in replay/editor/manifest.py. The
parity test runs both over the same files and requests and requires identical
outcomes.
"""
from pathlib import Path
from types import SimpleNamespace
import copy
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'replay/editor'))
from manifest import ContractError, load_manifest, normalize_request
from worker import WorkerContext, run

GODOT = os.environ.get('GODOT', '/Applications/Godot.app/Contents/MacOS/Godot')


class AuthoringContract(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix='replay-authoring-contract-')
        self.addCleanup(self.directory.cleanup)
        self.project = Path(self.directory.name)
        for name in ['definition.tres', 'preview.tscn']:
            (self.project / name).write_text('fixture')
        (self.project / 'policy.py').write_text('''from pathlib import Path
from dataclasses import dataclass
@dataclass
class Result:
    ok: bool
def run(ctx, action, inputs):
    (ctx.project / "called").write_text(action)
    return {"ok": Result(True).ok, "issues": [], "request": ctx.request}
''')
        self.manifest = {
            'version': 1, 'worker': 'res://policy.py',
            'inputs': [
                {'id': 'item', 'label': 'Definition', 'kind': 'resource', 'default': 'res://definition.tres'},
                {'id': 'pace', 'label': 'Pace', 'kind': 'choice', 'choices': [{'label': 'Normal', 'value': 80}, {'label': 'Slow', 'value': 150}]}],
            'actions': [
                {'id': 'inspect', 'label': 'Inspect definitions', 'kind': 'worker', 'inputs': ['item', 'pace']},
                {'id': 'check', 'label': 'Check scene', 'kind': 'run_scene', 'scene': 'res://preview.tscn'},
                {'id': 'preview', 'label': 'Open preview', 'kind': 'open_scene', 'scene': 'res://preview.tscn'}]}
        self.save(self.manifest)

    def save(self, value):
        (self.project / 'replay_authoring.json').write_text(json.dumps(value))

    def invoke(self, request):
        request_path = self.project / 'request.json'
        request_path.write_text(json.dumps(request))
        result_path = self.project / 'job/result.json'
        code = run(SimpleNamespace(project=self.project, framework=ROOT, godot='unused',
                                   result=result_path, request=request_path))
        return code, json.loads(result_path.read_text())

    def test_worker_receives_choice_values_and_declared_defaults(self):
        code, report = self.invoke({'action': 'inspect', 'inputs': {'pace': 150}})
        self.assertEqual(code, 0)
        self.assertEqual(report['request'], {'action': 'inspect', 'inputs': {'item': 'res://definition.tres', 'pace': 150}})
        self.assertEqual((self.project / 'called').read_text(), 'inspect')

    def test_built_in_actions_never_reach_python(self):
        for action in ['check', 'preview']:
            with self.subTest(action=action):
                code, report = self.invoke({'action': action})
                self.assertEqual(code, 1)
                self.assertFalse(report['ok'])
                self.assertEqual(report['issues'][0]['path'], '$request.action')
                self.assertIn('run_action.gd', report['message'])
                self.assertFalse((self.project / 'called').exists())

    def test_invalid_requests_never_load_project_handler(self):
        for request in [
            {'action': 'undeclared'}, {'action': 'inspect', 'inputs': {'extra': 'oops'}},
            {'action': 'inspect', 'inputs': {'pace': 1}}, {'action': 'inspect', 'inputs': {'pace': True}},
            {'action': 'inspect', 'inputs': {'item': 'res://missing.tres'}}]:
            with self.subTest(request=request):
                code, report = self.invoke(request)
                self.assertEqual(code, 1)
                self.assertFalse(report['ok'])
                self.assertTrue(report['issues'])
                self.assertFalse((self.project / 'called').exists())

    def test_manifest_errors_are_actionable(self):
        for value in manifest_variants(self.manifest)[1:]:
            with self.subTest(value=value):
                self.save(value)
                with self.assertRaises(ContractError) as error:
                    load_manifest(self.project)
                self.assertEqual(error.exception.issues[0]['source'], 'res://replay_authoring.json')

    def test_scene_requires_a_valid_report_and_successful_process(self):
        class SceneJob:
            def __init__(self, result, report, code=0, text=''):
                self.result, self.report, self.code, self.text = result, report, code, text
            def progress(self, message): pass
            def run(self, argv, **options):
                if self.report is not None:
                    Path(options['env']['REPLAY_AUTHORING_REPORT']).write_text(json.dumps(self.report))
                return self.code, self.text
        result = self.project / 'result.json'
        for report in [None, {}, {'ok': 'yes', 'issues': []}, {'ok': True, 'issues': ['unstructured']}]:
            with self.subTest(report=report):
                ctx = WorkerContext(self.project, ROOT, 'unused', SceneJob(result, report), {'action': 'inspect', 'inputs': {}})
                with self.assertRaises((RuntimeError, ValueError)):
                    ctx.run_scene('res://preview.tscn')
        for code, text in [(1, ''), (0, '\nERROR: scene initialization failed'), (0, 'resources still in use')]:
            ctx = WorkerContext(self.project, ROOT, 'unused', SceneJob(result, {'ok': True, 'issues': []}, code, text), {})
            self.assertFalse(ctx.run_scene('res://preview.tscn')['ok'])
        ctx = WorkerContext(self.project, ROOT, 'unused', SceneJob(result, {'ok': True, 'issues': []}), {})
        self.assertTrue(ctx.run_scene('res://preview.tscn')['ok'])

    def test_gdscript_contract_matches_python(self):
        """The dock's GDScript checks give the Python worker's answers."""
        (self.project / 'notes.txt').write_text('fixture')
        (self.project / 'project.godot').write_text('config_version=5\n[application]\nconfig/name="Contract parity"\n')
        addon = self.project / 'addons/replay_authoring'
        addon.mkdir(parents=True)
        for name in ['manifest.gd', 'job.gd']:
            shutil.copy2(ROOT / 'replay/editor' / name, addon / name)
        shutil.copy2(Path(__file__).with_name('contract_probe.gd'), self.project / 'contract_probe.gd')
        base = parity_manifest()
        variants = manifest_variants(base)
        (self.project / 'cases').mkdir()
        expected_manifests = []
        for index, value in enumerate(variants):
            text = value if isinstance(value, str) else json.dumps(value)
            (self.project / 'cases' / f'{index:02d}.json').write_text(text)
            (self.project / 'replay_authoring.json').write_text(text)
            expected_manifests.append(python_outcome(lambda: load_manifest(self.project)))
        (self.project / 'cases/base.json').write_text(json.dumps(base))
        (self.project / 'replay_authoring.json').write_text(json.dumps(base))
        manifest = load_manifest(self.project)
        requests = request_variants()
        expected_requests = [python_outcome(lambda: normalize_request(self.project, manifest, request)[1]) for request in requests]
        reports = scene_report_variants()
        (self.project / 'cases.json').write_text(json.dumps({
            'manifests': [f'{index:02d}.json' for index in range(len(variants))],
            'requests': requests, 'reports': reports}))
        log = self.project / 'probe.log'
        with log.open('w') as output:
            done = subprocess.run([GODOT, '--headless', '--path', str(self.project), '--script', 'res://contract_probe.gd'],
                                  stdout=output, stderr=subprocess.STDOUT, timeout=30)
        text = log.read_text()
        self.assertEqual(done.returncode, 0, text)
        self.assertIn('REPLAY_CONTRACT_PROBE_DONE', text)
        self.assertNotRegex(text, r'SCRIPT ERROR|\nERROR:')
        results = json.loads((self.project / 'results.json').read_text())
        self.assertEqual(len(results['manifests']), len(variants))
        for index, (gdscript, python) in enumerate(zip(results['manifests'], expected_manifests)):
            with self.subTest(manifest=index, value=variants[index]):
                if python.get('path') == '$':
                    # Unreadable JSON: both name the file; the parser wording differs.
                    self.assertEqual((gdscript['ok'], gdscript.get('path')), (False, '$'))
                else:
                    self.assertEqual(gdscript, python)
        self.assertTrue(expected_manifests[0]['ok'])
        self.assertGreater(sum(not item['ok'] for item in expected_manifests), 50)
        for index, (gdscript, python) in enumerate(zip(results['requests'], expected_requests)):
            with self.subTest(request=requests[index]):
                self.assertEqual(gdscript, python)
        self.assertEqual(len(results['requests']), len(requests))
        self.assertGreater(sum(item['ok'] for item in expected_requests), 4)
        for case, outcome in zip(reports, results['reports']):
            with self.subTest(report=case):
                self.assertEqual(outcome['ok'], case['expected'], outcome)
                self.assertGreater(outcome['issues'], 0 if not case['expected'] else -1)
        self.assertEqual(len(results['reports']), len(reports))
        self.assertEqual(results['compile'], [{'source': 'res://scripts/orbit.odin', 'path': '$compile', 'line': 12,
                                               'message': 'Odin compilation failed; see the build log.'}])


def python_outcome(check):
    try:
        value = check()
    except ContractError as error:
        return {'ok': False, 'path': error.issues[0]['path'], 'message': error.issues[0]['message']}
    if isinstance(value, dict) and 'action' in value and 'inputs' in value:
        return {'ok': True, 'request': value}
    return {'ok': True}


def parity_manifest():
    return {
        'version': 1, 'title': 'Parity', 'worker': 'res://policy.py', 'status_action': 'status',
        'inputs': [
            {'id': 'item', 'label': 'Definition', 'kind': 'resource', 'default': 'res://definition.tres', 'filters': ['*.tres; Definitions']},
            {'id': 'pace', 'label': 'Pace', 'kind': 'choice', 'choices': [
                {'label': 'Normal', 'value': 80}, {'label': 'Slow', 'value': 150}, {'label': 'Named', 'value': 'named'}]},
            {'id': 'notes', 'label': 'Notes', 'kind': 'file'},
            {'id': 'name', 'label': 'Name', 'kind': 'text'}],
        'actions': [
            {'id': 'inspect', 'label': 'Inspect', 'kind': 'worker', 'inputs': ['item', 'pace', 'name']},
            {'id': 'attach', 'label': 'Attach', 'kind': 'worker', 'inputs': ['notes']},
            {'id': 'status', 'label': 'Status', 'kind': 'worker', 'save': False},
            {'id': 'check', 'label': 'Check', 'kind': 'run_scene', 'scene': 'res://preview.tscn', 'timeout': 30},
            {'id': 'preview', 'label': 'Open preview', 'kind': 'open_scene', 'scene': 'res://preview.tscn'}]}


def manifest_variants(base):
    """The base manifest first, then one broken rule per variant."""
    variants = [copy.deepcopy(base)]

    def changed(edit):
        value = copy.deepcopy(base)
        edit(value)
        variants.append(value)

    changed(lambda v: v['actions'].append(copy.deepcopy(v['actions'][0])))
    changed(lambda v: v['inputs'].append(copy.deepcopy(v['inputs'][0])))
    changed(lambda v: v['actions'][0].update(kind='shell'))
    changed(lambda v: v['actions'][0].update(inputs=['unknown']))
    changed(lambda v: v['actions'][-1].update(scene='res://missing.tscn'))
    variants.append({'worker': 'res://policy.py', 'ability': 'res://definition.tres'})
    if 'status_action' not in base:
        return variants
    variants.append('{"version": 1, "actions": [')
    variants.append([])
    changed(lambda v: v.update(version=2))
    changed(lambda v: v.update(version='1'))
    changed(lambda v: v.update(title='  '))
    changed(lambda v: v.update(inputs={}))
    changed(lambda v: v['inputs'][0].update(id='1bad'))
    changed(lambda v: v['inputs'][0].update(id='a' * 65))
    changed(lambda v: v['inputs'][0].update(label=''))
    changed(lambda v: v['inputs'][0].update(kind='number'))
    changed(lambda v: v['inputs'][0].update(required='yes'))
    changed(lambda v: v['inputs'][0].update(unexpected=True))
    changed(lambda v: v['inputs'][1].update(choices=[]))
    changed(lambda v: v['inputs'][1]['choices'].append({'label': 'Again', 'value': 80}))
    changed(lambda v: v['inputs'][1]['choices'].append({'label': 'Fraction', 'value': 1.5}))
    changed(lambda v: v['inputs'][1]['choices'].append({'label': 'Flag', 'value': True}))
    changed(lambda v: v['inputs'][1]['choices'].append({'label': '', 'value': 3}))
    changed(lambda v: v['inputs'][1].update(default=90))
    changed(lambda v: v['inputs'][1].update(default='80'))
    changed(lambda v: v['inputs'][1].update(default=150))
    changed(lambda v: v['inputs'][3].update(choices=[{'label': 'A', 'value': 'a'}]))
    changed(lambda v: v['inputs'][3].update(default=5))
    changed(lambda v: v['inputs'][3].update(filters=['*.txt']))
    changed(lambda v: v['inputs'][0].update(filters='*.tres'))
    changed(lambda v: v.update(actions=[]))
    changed(lambda v: v['actions'][0].update(label=' '))
    changed(lambda v: v['actions'][0].update(inputs=['item', 'item']))
    changed(lambda v: v['actions'][0].update(inputs='item'))
    changed(lambda v: v['actions'][0].update(save='no'))
    changed(lambda v: v['actions'][0].update(scene='res://preview.tscn'))
    changed(lambda v: v['actions'][0].update(timeout=5))
    changed(lambda v: v['actions'][3].update(timeout=0))
    changed(lambda v: v['actions'][3].update(timeout=3601))
    changed(lambda v: v['actions'][3].update(timeout=True))
    changed(lambda v: v['actions'][3].update(timeout=0.5))
    changed(lambda v: v['actions'][3].update(timeout=12.5))
    changed(lambda v: v['actions'][3].pop('scene'))
    changed(lambda v: v['actions'][3].update(scene='preview.tscn'))
    changed(lambda v: v['actions'][3].update(scene='res://../preview.tscn'))
    changed(lambda v: v['actions'][3].update(scene='res://definition.tres'))
    changed(lambda v: v['actions'][3].update(scene='res://'))
    changed(lambda v: v.update(worker='res://missing.py'))
    changed(lambda v: v.update(worker='res://definition.tres'))
    changed(lambda v: v.pop('worker'))
    changed(lambda v: (v.update(actions=v['actions'][3:]), v.pop('status_action')))
    changed(lambda v: v.update(status_action='inspect'))
    changed(lambda v: v.update(status_action='check'))
    changed(lambda v: v.update(status_action='missing'))
    changed(lambda v: v.update(extra=1))
    return variants


def request_variants():
    return [
        {'action': 'inspect'},
        {'action': 'inspect', 'inputs': {'pace': 150, 'name': 'draft'}},
        {'action': 'inspect', 'inputs': {'pace': 'named'}},
        {'action': 'inspect', 'inputs': {'pace': '80'}},
        {'action': 'inspect', 'inputs': {'pace': 1}},
        {'action': 'inspect', 'inputs': {'pace': True}},
        {'action': 'inspect', 'inputs': {'extra': 'oops'}},
        {'action': 'inspect', 'inputs': {'item': 'res://missing.tres'}},
        {'action': 'inspect', 'inputs': {'item': 'res://../escape.tres'}},
        {'action': 'inspect', 'inputs': {'item': ''}},
        {'action': 'inspect', 'inputs': {'name': 5}},
        {'action': 'inspect', 'inputs': []},
        {'action': 'attach'},
        {'action': 'attach', 'inputs': {'notes': 'notes.txt'}},
        {'action': 'attach', 'inputs': {'notes': 'res://notes.txt'}},
        {'action': 'attach', 'inputs': {'notes': 'missing.txt'}},
        {'action': 'attach', 'inputs': {'notes': 'cases'}},
        {'action': 'status'},
        {'action': 'check'},
        {'action': 'undeclared'},
        {'action': 'check', 'unknown': 1},
        [],
    ]


def scene_report_variants():
    valid = json.dumps({'ok': True, 'issues': []})
    failed = json.dumps({'ok': False, 'message': 'Radius must be positive.', 'issues': [
        {'source': 'res://definition.tres', 'path': 'radius', 'message': 'Radius must be positive.'}]})
    return [
        {'report': None, 'code': 0, 'output': '', 'expected': False},
        {'report': 'not json', 'code': 0, 'output': '', 'expected': False},
        {'report': '{}', 'code': 0, 'output': '', 'expected': False},
        {'report': json.dumps({'ok': 'yes', 'issues': []}), 'code': 0, 'output': '', 'expected': False},
        {'report': json.dumps({'ok': True, 'issues': ['unstructured']}), 'code': 0, 'output': '', 'expected': False},
        {'report': json.dumps({'ok': True, 'issues': [], 'message': 5}), 'code': 0, 'output': '', 'expected': False},
        {'report': json.dumps({'ok': True, 'issues': [], 'outputs': [{'label': 'Log'}]}), 'code': 0, 'output': '', 'expected': False},
        {'report': valid, 'code': 1, 'output': '', 'expected': False},
        {'report': valid, 'code': 0, 'output': 'Godot\nERROR: scene initialization failed\n', 'expected': False},
        {'report': valid, 'code': 0, 'output': 'SCRIPT ERROR: Invalid call\n', 'expected': False},
        {'report': valid, 'code': 0, 'output': 'ODIN_SCRIPT_PANIC reach\n', 'expected': False},
        {'report': valid, 'code': 0, 'output': 'WARNING: 2 resources still in use at exit\n', 'expected': False},
        {'report': failed, 'code': 1, 'output': '', 'expected': False},
        {'report': valid, 'code': 0, 'output': 'Godot Engine v4.7.1\nPICKUP_VALIDATION_OK\n', 'expected': True},
    ]


if __name__ == '__main__':
    unittest.main()
