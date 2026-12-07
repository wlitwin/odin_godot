<!-- howto: base=examples/hello_net -->
# Keep the game going when the host leaves

The host's window closes or crashes. A few seconds later one of the other
players has become the host, everyone else has rejoined them, and the game
carries on with the same squares, scores and seats. Nobody has to do
anything.

Starts from [the Kit core](core.md). You declare four hooks.

## How it works

| When | What happens | Your part |
| --- | --- | --- |
| Every five seconds | The host sends a copy of the whole game to the player who has been there longest, its successor. Entities, the roster and the scores are in it. | Add what only the host knows (`_backup`). |
| The host is lost | Every window notices: at once when the host quit, after 6 to 9 seconds when its process was killed or its network failed. | |
| On the successor | It becomes the host from its copy and starts listening where the old host did. | Take back what only the host knew (`_took_over`). |
| On the others | They rejoin the successor and get their seats and squares back. | Tell the player (`_migrating`). |
| On all | The old game's entities are removed and created again from the copy. | Forget your own notes about entities (`_wiped`). |

The game is as it was when the last copy was made: up to five seconds are
lost.

## 1. Something only the host knows

The core has no such thing, so this page adds one: a count of seconds that
the host keeps and shows. `backup` on a field puts it in the copy.

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // Something only the host keeps: how long the game has run. `backup`
    // puts it in the copy of the game that the host sends to its successor.
    seconds:       i32 `gd:"backup"`,
    ticks:         int,
    // A line of text for this window only.
    hint:          gd.Label `gd:"onready=Hint"`,
}
```

**In `scripts/hello.odin`**

```odin
// The host's fixed step: count the seconds the game has run. This number is
// on no entity, so no other window has it.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    self.ticks += 1

    if self.ticks >= ksess.session_tick_hz(&self.ses) {
        self.ticks = 0
        self.seconds += 1
        gd.set_text(self.hint, fmt.tprintf("Hosting for %d s", self.seconds))
    }
}
```

Add a **Label** named `Hint` under the root of `hello.tscn`:

**In `hello.tscn`**

```ini
[node name="Hint" type="Label" parent="."]
offset_left = 8.0
offset_top = 332.0
offset_right = 400.0
offset_bottom = 355.0
```

## 2. The four hooks

**In `scripts/hello.odin`**

```odin
// On the host, every few seconds: write what only the host knows into the
// copy that goes to its successor. Entities, the roster and the scores are
// already in that copy. hello_net_backup_write is generated from the fields
// tagged `backup`.
@(gd_hook)
hello_net_backup :: proc(self: ^HelloNet, w: ^knet.Writer) {
    hello_net_backup_write(self, w)
}
```

**In `scripts/hello.odin`**

```odin
// On the successor, once, when it has become the host: read the same values
// back, in a game that now holds every entity as the old host last sent it.
@(gd_hook)
hello_net_took_over :: proc(self: ^HelloNet, r: ^knet.Reader) {
    if hello_net_backup_read(self, r) {
        gd.set_text(self.hint, fmt.tprintf("Hosting for %d s", self.seconds))
    }
}
```

**In `scripts/hello.odin`**

```odin
// On every window, when the old game is taken down before the new host's
// copy arrives: forget anything this script keeps about entities itself.
// The entities are removed and created again for you.
@(gd_hook)
hello_net_wiped :: proc(self: ^HelloNet) {
}
```

**In `scripts/hello.odin`**

```odin
// On every window, at each step of the hand-over: say what is going on.
@(gd_hook)
hello_net_migrating :: proc(self: ^HelloNet, step: kboot.Migrate_Step, target: string, try: int) {
    switch step {
    case .Taking_Over:
        gd.set_text(self.hint, "The host left. You are the host now.")
    case .Reconnecting, .Joining_Room:
        gd.set_text(self.hint, "The host left. Rejoining...")
    case .No_Successor, .No_Backup, .Reconnect_Failed, .Raise_Failed, .Resume_Corrupt, .Gave_Up:
        gui.lobby_set_status(&self.boot.ui, "The host left and the game could not continue")
    }
}
```

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import actors "actors"
import gd "godot:godot"
```

**In `scripts/hello.odin`**

```odin
import ksess "godot:kit/session"
import gui "godot:ui"
```

| `step` | Meaning |
| --- | --- |
| `.Taking_Over` | This window is the successor and is becoming the host. |
| `.Reconnecting`, `.Joining_Room` | This window is rejoining the successor (native, web). |
| `.No_Successor`, `.No_Backup` | Nobody could take over: the host was lost before a copy had gone out, or there was nobody else. |
| `.Reconnect_Failed`, `.Raise_Failed`, `.Resume_Corrupt`, `.Gave_Up` | The hand-over was tried and failed. |

## What belongs in the copy

| Value | Already in the copy | Needs `backup` |
| --- | --- | --- |
| Entities and their fields, the roster, names, scores, a locked room, bans | yes | |
| Host-only timers and counters, what an AI is doing, what is queued to spawn | | yes |

A `backup` field can be a number, a struct of plain values, a fixed array, a
map of plain values or a dynamic array of them.

## Check it

Build, then start a host and two guests with tokens:

```sh
$GODOT --path . -- --role=host &
$GODOT --path . -- --role=join --token=grace &
$GODOT --path . -- --role=join --token=lin
```

Wait until the host's line reads at least `Hosting for 6 s`, then close the
host's window. After a few seconds one guest reads `Hosting for ...` with a
count that carries on, the other reads `The host left. Rejoining...` and
then moves again, and both squares still answer their keys.

## Pitfalls

- **A game that declares none of the hooks does not hand over.** Its players
  return to the lobby and the game is over
  ([when the host leaves](host-leaves.md)). This page declares all four; a
  misnamed hook is a build error.
- **Up to five seconds are lost.** The successor has the last copy, not the
  last moment. Do not promise players an exact resume.
- **Host-only state is gone unless it is in the copy.** A wave timer that
  lives in a plain field restarts at zero on the new host. Tag it `backup`.
- **Not with the simulation core.** Handing over a running game is available
  for the co-op core only; a game where the host moves everyone restarts
  instead ([the simulation core](core-sim.md)).
- **Not with a dedicated server.** A `serve` process has no successor; when
  it ends, the game ends.
- **The old host's square stays.** Their seat is kept like any player's who
  left ([players who leave](leaving.md)); they can come back as a guest.

## Related

- When no hand-over is wanted or possible: [when the host leaves](host-leaves.md).
- The rules in full:
  [`kit/session`: backup hosting and resume](../../kit/session.md#backup-hosting-and-resume).
- Saving a game to a file and loading it later uses the same copy:
  [`kit/save`](../../kit/save.md).
