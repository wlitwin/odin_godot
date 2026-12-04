# Editor workflow acceptance

`REPLAY_WORKFLOW_OUT=/absolute/fresh/output nix develop --command bash tests/replay_editor_workflow/run.sh`

The gate builds an isolated project and tests enemy/ability refresh and rejected
edits, real
ability admission/casting/recording, existing editor scenes, and the actual editor
plugin's validate/clickable issue/fix/bake workflow. Commands then create/build/
preview actor and ability drafts, refuse overwrite, run a draft correction and
checkpoint takeover, and launch two real peers at 150 ms. Tests check cancellation
and preservation, and run model/native/WASM regressions. Logs survive failures.

`ui.gd` additionally exercises the full F6 workbench UI: preview → encounter →
recording → preview → correction command. Recording files are development artifacts
under the project's user data directory; verification uses the existing recording
CLI. This does not claim browser execution of native editor/Python jobs.

`generic.sh` (the `replayauthoringeditor` check) covers the dock's built-in
actions in a second project. `contracts_test.py` runs the dock's GDScript
manifest and report checks and `replay/editor/manifest.py` over the same files
and requests and requires the same answers. `generic_editor.py` then opens an
editor whose PATH has no Python (`minimal_path.py`) and checks declared actions,
validation, clickable issues, preview, a scene timeout and cancellation. It
asserts that the dock started only the build entry point and Godot.
`save_inputs.sh` (the `replaysaveinputs` check) covers saving and a project
Python worker.
