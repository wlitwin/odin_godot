# Replay authoring tools

Use the optional Godot editor panel to run a project's authoring commands and
inspect their validation results. The tools require explicit gameplay policy
and operate outside a live match.
Scrapyard is the complete worked example; model, extractors and validation remain
Odin. The EditorPlugin, its job runner and the preview controls use GDScript and
Godot's own process and file APIs, so the built-in actions need no Python and no
platform-specific process code.

## Installation and project contract

A project opts in with `replay_authoring.json`:

```json
{
  "version": 1,
  "actions": [
    {"id": "validate", "label": "Save & Validate Pickup", "kind": "run_scene", "scene": "res://dev/validate.tscn"},
    {"id": "preview", "label": "Open Pickup Preview", "kind": "open_scene", "scene": "res://dev/pickup_preview.tscn"}
  ]
}
```

The normal build (`build/build_scripts.sh PROJECT`, or `build_scripts.ps1` on
Windows) copies the addon into `res://addons/replay_authoring/` when this file is
present, and leaves unchanged files alone. The Replay starter ships with the addon
already in place. Enable `res://addons/replay_authoring/plugin.cfg` in project
settings (the Replay starter and Scrapyard already do). Nothing is installed
outside the project and nothing is sent to external services.

The dock finds odin_godot the way the Odin editor integration does: the
`odin_godot/root` project setting, then `ODIN_GODOT_ROOT`, then an installed
`res://addons/odin_godot`, then the directory the last successful build recorded
in `.godot/odin_godot/toolchain/`. Moving a project or its toolchain needs only a
fresh build. An editor launched outside the development shell uses the same
recorded compiler as the build, with no separate configuration.

The panel shows only declared actions and their inputs, as soon as the editor
opens, before any build. `open_scene` opens a scene in the editor. `run_scene`
builds the project's scripts and modules with the platform's build entry point
(`build_scripts.sh` with `SKIP_CORE=1`, or `build_scripts.ps1 -SkipCore` on
Windows), then runs the scene headless with this Godot executable, bounded by its
`timeout` (60 seconds unless declared, at most 3600). The editor keeps the core
library it loaded. Neither action starts Python. The scene writes JSON to
`REPLAY_AUTHORING_REPORT`, with an `ok` boolean and an `issues` array. Each issue
contains `source`, `path` and `message`, with optional `line`. The starter's
`dev/validate.gd` is a small working example. A missing or malformed report, a
nonzero exit status or an engine error in the scene's output (`ERROR:`,
`SCRIPT ERROR`, an Odin panic, leaked instances or resources) never counts as
success. Odin compiler errors in project files become clickable issues.

For custom operations, declare `worker: "res://tools/authoring.py"` and actions
with `kind: "worker"`. Such a project chooses Python: the dock runs the module
through the framework's `replay/editor/worker.py` with the interpreter named by
`ODIN_GODOT_PYTHON`, else the one the last build recorded, else `python3` or
`python` on PATH, and says so when none exists. The module implements
`run(ctx, action, inputs)` and returns the same report. `ctx` supplies `project`,
`framework`, `godot`, `env`, `job`, `build()` and `run_scene()`. Keep gameplay
policy and artifact publication there; `jobs.py` owns process bounds,
cancellation and retained logs. Those process bounds end a job's whole POSIX
process group, so a worker that starts processes runs on macOS and Linux; on
Windows `jobs.py` refuses with a message that points to `run_scene` actions.
`manifest.py` checks the manifest and request again for workers started
directly; `tests/replay_editor_workflow/contracts_test.py` requires it to agree
with the dock's `manifest.gd`.

Optional `inputs` declare an `id`, `label` and `kind` (`resource`, `file`, `text`
or `choice`). Actions reference the input IDs they use. Defaults, file filters
and choice labels/values belong in the manifest; a choice defaults to its first
value when no default is specified. See Scrapyard's `replay_authoring.json` for
an example with Resource selection, drafts, recordings and network profiles.
Queued actions retain the input values captured when clicked.

Only projects declaring `status_action` receive background status polling. It
must name a worker action with `save:false`. Reports may provide `stale` when
the project has a baked artifact; ordinary validation does not imply one.
Reports may also include `message`, `details`, `outputs` (label/path pairs), and
an explicit `navigate_to` project path. The dock has no game-specific result
formatting. Use **Reload Authoring Actions** after editing the manifest.

For CI, run any declared `run_scene` or `worker` action with Godot from the
project directory; built-in actions need no Python here either:

```sh
"$GODOT" --headless --path . --script res://addons/replay_authoring/run_action.gd -- --action validate
```

It uses the same runner as the dock, prints the retained report path and returns
a nonzero exit status on failure. Use `--result` to choose the output (a relative
path is inside the project), `--godot` to run scenes with another Godot
executable, or `--request request.json` for an action with inputs:
`{"action":"validate","inputs":{"definition":"res://data/item.tres"}}`.
`REPLAY_AUTHORING_REQUEST` gives validation scenes the resolved request file.
Results and logs stay under `.godot/replay_authoring/jobs`; each log starts with
the command that produced it. A project's own scripts can start the same runner
with `preload("res://addons/replay_authoring/job.gd")`; Scrapyard's ability
workbench does.

Actions save by default (`open_scene` defaults to `save:false`). Saving includes
edited project Resources, their embedded data, open
scenes and script buffers before starting the job. This includes Resources
you edited earlier and no longer have selected. It waits for a running filesystem
import so discovery can include all loaded project files. Unsaved drafts without
an owner, imported data that cannot be written back, and failed writes block the
action with clickable issues. Save an unnamed draft as a project Resource or
assign it to a saved Resource/open scene, then retry. A failed save preserves
edited state and never starts a validator or publishes an artifact.

The panel uses Godot's native edited flags and follows stored Resource references,
including arrays and dictionaries. Custom editor tools should use the normal
UndoRedo property actions or `EditorInterface.set_object_edited(resource, true)`
when changing Resources programmatically. A script assignment alone does not
mark an editor edit. Unattached drafts are tracked when inspected. Embedded data
is saved with every owner that actually serializes it. An instanced scene's
parent need not embed its inherited resources; their source scene remains the
owner. A built-in script buffer whose
owning scene is closed is identified so you can reopen that scene before saving.

Results describe the saved inputs the job read. New editor edits during a
job remain unsaved and are labelled separately; save and rerun to validate them.
A job builds
current Odin code and runs typed checks in a separate bounded process. View
validation instantiates authored scenes there, outside the live game's World.
Their scripts can still run construction/ready code, so use view scenes whose
initialization is appropriate for isolated validation.

The dock's runner (`job.gd`) polls its child process from the editor's frame
callback, so UI waits are nonblocking. It keeps a log per stage and publishes
the report atomically. **Cancel Current Job** and a timeout end the running
build or scene process at once; if the build entry point had started the
compiler, the compiler finishes on its own but nothing is published. For a
project worker, cancellation writes the file that `jobs.py` watches, and
`jobs.py` supplies bounded process-group ownership, per-stage logs and atomic
result publication. Cancellation and failure retain logs and prevent incomplete
content publication. The existing artifact exporter still checks source/build
provenance before replacing data; `--check` detects interrupted artifact/receipt
replacement. Process cleanup ignores missing/dead groups but still signals a
live owned parent if group signalling fails.

## Isolated previews

`preview_controls.gd` is a reusable CanvasLayer controller for Node2D previews.
A preview implements `preview_refresh`, `preview_apply(phase, fraction, speed)`,
`preview_radius` and optionally `preview_range`, `preview_phase`, `preview_message`
and `preview_can_refresh`. The controller offers idle/attack/charge/hurt/death,
scrubbing, 0–4× playback and radius/range guides. It reloads authored resources
before explicit refresh; live-bound enemy views refuse refresh before reloading.

Scrapyard copies validated gameplay display values. Enemy previews also own a
validated appearance Resource copy, so invalid frame/texture/timing edits preserve
the last valid display. Child charge animation follows the preview playback rate.
These clocks/Resources stay outside World. An ability preview depicts its configured
area/status; actual hits, healing, cooldowns and replay behavior are tested in the
isolated encounter and scenario runner.

## Canonical Scrapyard example

See [the walkthrough](../../examples/replay_scrapyard/editor-workflow.md). It covers
Resource-based status references, shared checked extraction, a complete Salvefield
workflow, authored player-character appearances, draft scaffolding with stable IDs
that does not replace existing files, recording verification, and local peers.
Actor drafts preserve the game's existing root binding and compose a generated visual child; rules and feature
assertions remain explicit TODOs. Drafts do not enter the stock catalog automatically.

The UI uses the same commands as CI, including the existing recording verifier and
`replay/testing` correction/takeover helpers. In-memory checkpoint comparison does
not claim to test transport/security/lease failure. The network command runs real
local peers under the chosen latency profile; the framework's separate host-crash
fixture remains available for full migration testing.
