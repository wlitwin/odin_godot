# Investigate a Quickdraw shot

Set `QD_CAPTURE=1` (Kit) or `RQ_CAPTURE=1` (Replay) in each match process.
Collect the authority log, the shooting client's log, and the other client's
log from one session. Each held trigger sample has a shooter-local ID. Kit
carries it through the tick fact and Replay carries it through the shot
occurrence. Gameplay uses the ordinary validation, ray test and effect path. The Kit example's raw gunner input is now 12 bytes, including the capture
ID and padding, up from six. Replay Quickdraw uses the D4 content identity.
Turning capture off sets the ID to zero and skips the diagnostic logging and
historical reads. The wire layouts stay fixed for the match.

```sh
python3 tests/quickdraw_capture/report.py authority.log shooter.log watcher.log --out shots.json
python3 tests/quickdraw_capture/report.py authority.log shooter.log watcher.log --shot 3:12
```

Find a disputed shot by shooter and sample. Inspect the shooter's sampled
target pose and aim, the accepted tick and actual historical target pose, the
unobstructed ray distance and the distance to the first wall, and the authority's
hit decision. For a miss, an intersection beyond the wall distance identifies
cover. Check the recorded view status and Kit rewind-clamp flag. An unavailable
target or expired view leaves a distinct result. The two feedback entries identify
the game frame in which each player was given the tracer. Replay also records
later updates and cancellations. A large `frame_us` is the local interval between
game callbacks. Compare it with nearby shots to investigate a scheduling hitch.
These observations stop at the game callback. Screen scanout, perceived fairness
and player-to-player timing require their own observations. Each process owns its
clock. Held inputs and missing feedback can produce multiple or incomplete matches.

## Run the comparison

```sh
QUICKDRAW_CAPTURE_OUT=/absolute/fresh/output nix develop --command bash tests/quickdraw_capture/run.sh
```

The runner builds both games separately and uses a dedicated server and two
clients for each. It compares an open-lane duel and a scripted cover crossing.
A raw UDP proxy adds 20 ms one-way delay for the moving target and 65 ms for
the shooter, with up to 6 ms jitter and 1% configured packet loss on each link.
The proxy receipts contain actual packet counts. Each game retains its own
authority, prediction, input scheduling, and presentation policies. The trace
preserves missing joins between inputs, decisions and feedback.

For a human session, have the facilitator select the link conditions and hide the
configuration from both players. Exchange roles and alternate game order. Mark
a shot that looked like a hit and a shot received after reaching cover, then
compare each account with the decision and presentation frames. Record the
build, hardware, actual network, sample ID, each player's response and time a
developer needed to explain the shot. Keep these results separate from bot runs.

The [final macOS capture](macos-final-capture.json.gz) contains the per-shot
records, measured traffic and sampled resident memory. The [earlier cohort](macos-capture.json.gz)
preserves its original build and results. The [optimized native budgets](macos-budgets.json)
measure Kit's core scale fixture and Replay's Quickdraw checkpoint restore.
