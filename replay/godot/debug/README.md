# Replay developer tools

Import `debuggd "godot:replay/godot/debug"` for optional Godot inspection tools:
the diagnostic overlay, local history scrubber, copied field editor, recording
export and recording playback. Enable them explicitly from the application's
presentation lifecycle.

The overlay samples runtime counters and runs bounded audits on request. The
scrubber and field editor return inspection/branch commands and detached values;
the application owns pausing and deciding when to branch. Recording export writes
only after an explicit request. Playback validates a recording before presenting
its frames and returning a command to resume gameplay.

## All local tools as one owner

A game that runs one local `replay.Timeline` can enable every tool with one
`Debug_Tools(World, Input, Event)` field:

```odin
// When the tools are requested:
debuggd.debug_tools_open(&debug, owner, RECORDING_CONTEXT, recording_model(), path)

// First in each render frame:
frame, branch := debuggd.debug_tools_frame(&debug, &timeline, &clock, dt)
if branch {
    restart_from(frame) // the game's own reset, under a new presentation epoch
}
if debuggd.debug_tools_owns_frame(&debug) {
    // Paint, but neither advance nor act on gameplay input.
}

// When painting:
shown, showing, ok := debuggd.debug_tools_shown_frame(&debug) // paint `shown` while showing

// Before the game replaces its timeline, and at teardown:
debuggd.debug_tools_end(&debug, &clock)
debuggd.debug_tools_close(&debug)
```

The owner wires the overlay, history dock, field editor, recording export and
playback together. While the dock or a loaded recording is open it pauses the
game's clock, and it restores the earlier pause state when that tool closes.
What to do with a branch frame, transient effects and buffered input stays with
the game. Replay Hello gates its `replay.Control_Capture` with `.Inspecting`
while a tool owns the frame, so controls held through inspection count only
after release. A game on a Session uses the overlay alone with
`debug_session_frame`, as Replay Cavecrawl does.

Keep tool owners at stable addresses and destroy them before their parent node
exits. Callbacks and imported-file operations borrow their owner. Local tools
depend on the public Session lifecycle, input bindings and storage adapters;
games import each feature they use.

`session_diagnostics_enable` and `session_diagnostics_frame` connect the optional
engine-free telemetry owner to a Session's admitted application lane. Continue
its frame call while gameplay is fenced so stale measurements are cleared.

See [overlay](debug.md), [scrubber](scrubber.md),
[recordings](../../diagnostic/recording.md) and
[playback](../../diagnostic/playback.md). File-selection and persistence owners
live in `storagegd "godot:replay/godot/storage"`.
