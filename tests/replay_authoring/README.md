# Replay feature authoring

Run `REPLAY_AUTHORING_OUT=/absolute/fresh/directory nix develop --command bash tests/replay_authoring/run.sh`.
The suite registers it as `replayauthoring`.

It checks the authoring path a Replay game feature takes, using Replay Scrapyard
and its Stormcaller enemy:

- the stock content table matches its source (`examples/replay_scrapyard/tools/stock.py --check`);
- definitions, schemas and schema evolution (`tests/replay_definitions`,
  `tests/replay_schema`, `tests/replay_evolution`);
- scenario helpers, including correction and takeover comparisons, and the
  real-peer helper (`tests/replay_scenarios`);
- the Stormcaller model and its native and WASM corpus (`tests/replay_stormcaller`);
- an isolated, imported copy of the game with authored scenes and negative
  registrations (`tests/replay_editor`);
- the content export of that copy (`artifact.py`): editing a nested Resource
  changes the exported catalog, while a stale or invalid definition, stale
  generated bindings or a stale extractor build are refused and leave the last
  valid export in place;
- Stormcaller under real peers in that copy.

It prints `REPLAY_AUTHORING_OK`. See
[authoring tools](../../examples/replay_scrapyard/authoring-tools.md) for what each
part covers. `bench/` measures stock content loading.

The Kit and Replay versions of one feature are compared in
`tests/replay_weapon_authoring`.
