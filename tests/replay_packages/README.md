# Replay Godot package boundaries

```sh
nix develop --command bash tests/replay_packages/run.sh
```

This gate checks that `godot:replay/godot`, which holds Session/Room
orchestration together with the presentation, authoring and input helpers of
the ordinary game path, remains separate from the optional transport, storage,
debug and physics packages. It opens no engine process,
network endpoint, account, or browser. It is included in the 14-gate framework
smoke and the consolidated suite.

It verifies:

- Canonical imports and representative owner operations compile natively and for
  freestanding WASM.
- The value-only surface links a native shared library with `BOX3D_LIBRARY`
  naming a deliberately nonexistent archive, so a native physics dependency
  cannot be hidden by a successful object-only check or a local backend cache.
- Names that belong to the transport, storage and debug packages fail with the
  expected missing-name diagnostic on both targets.
- Compiler documentation exposes at most 348 root declarations: 160 for the
  Session, Party and Room owners, the fourteen Session setup and presentation
  additions, the six Session group declarations, 166 presentation, authoring
  and input declarations (view pools, script bindings, effect and audio routes,
  bake and level helpers, input samplers, signal actions and intents), and
  `Report` and `Entity_View`, which name the definitions and view types those
  helpers return so a starter script needs one Godot-facing Replay import. The
  gate checks the Session, Session group and representative presentation and
  input declarations by name, retains the core session owners, and rejects
  child-package re-exports and the private error writer.
- Core does not import debug/physics. Foundational transport/storage/internal
  wire packages do not import core. Collection and relative imports are checked.

The compiler documentation command in the pinned toolchain returns status 1 even
for valid output. The gate first compiles the imports, then validates the package
header, sections, and declarations; an empty/error listing cannot pass the count.

Set `REPLAY_PACKAGES_OUT` to a fresh directory to retain `result.json`, inventories,
and compiler receipts at a chosen path. No generated declaration baseline is
needed: comparing each feature's actual compiler inventory with core catches
compatibility aliases and future feature re-exports.
