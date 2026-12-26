# Snapshot extension compatibility

```sh
nix develop --command bash tests/replay_snapshot_compat/run.sh
```

The `reference/` directory freezes Replay's network runner—the runtime that
schedules simulation steps and manages network input/history—immediately before
the snapshot-parts extension, which splits snapshots for transfer. Its package declaration alone is renamed so both versions
can be linked in one process; the script verifies original and adapted hashes.
Do not silently refresh this reference when changing the current protocol.

The `parts_reference/` snapshot captures the intermediate protocol-7 runner
with fragmentation support. Each reference exercises both mixed pairings and
a current server with a current client. The model contract still matches.
Version 8 changes the wire contract, so mixed pairs must receive an explicit
contract rejection with no installed world. Current pairs advance and validate
snapshots, parts and compression over the delayed memory transport.

The final marker is `REPLAY_SNAPSHOT_COMPAT_ALL_OK` after all six cases.
The observation suite checks the same admission boundary and requires compact
observations and recent facts on the current pair.
