<!-- howto: starter=build/template/replay -->
# The Replay core project

Every Replay how-to page starts from the Replay starter: two players on a
line and one coin to take. It ships with the addon, so you copy it instead of
typing it in. This page shows how to get it, how to run it, and the two files
that the pages change.

The [Replay tutorial](../../replay/godot.md) explains the starter in full.

## Get it and run it

In an empty game folder that contains `addons/odin_godot/`:

```sh
cp -R addons/odin_godot/template/replay/. .
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh "$PWD"
"$GODOT" --headless --editor --path . --import
"$GODOT" --path .
```

In a checkout of the repository, copy `build/template/replay` and
`examples/survivors/odin_godot.gdextension` into a new folder and build it
with `bash build/build_scripts.sh <folder>`.

The arrow keys walk your player; Space takes the coin when you stand next to
it. To run two players on one machine:

```sh
"$GODOT" --path . -- --role=host &
"$GODOT" --path . -- --role=join
```

## How a Replay game is split

| Part | File | What it holds |
| --- | --- | --- |
| The rules | `shared/game/game.odin` | The `World` (everything the game remembers), what a player can hold down (`Control`) and ask for (`Action`), and the two procedures that change the World: `step` and `action`. No Godot. |
| The script | `scripts/starter.odin` | Opens the session, reads the keys, hands them to the session every frame, and shows the World it gets back. |
| The view | `presentation.gd`, `main.tscn` | The nodes, moved by signals from the script. |
| Effects | `scripts/effects.odin`, `effects/` | The flash and sound of a pickup. |
| Level and settings | `scripts/level.odin`, `scripts/pickup_def.odin`, `data/pickup.tres` | Values read from the scene and a Resource before the session opens. |

The rules never read a key, a node or the clock. Replay runs them again with
corrected inputs whenever a late message changes the past, so everything they
depend on has to be in the World or in the inputs.

## The rules

**File `shared/game/game.odin`**

```odin
//gd:replay_model
package starter_game

import r "godot:replay"

SEATS :: 2

Pickup_Rules :: struct {
    reach: i32 `replay:"range=1:96"`,
}

DEFAULT_PICKUP :: Pickup_Rules {
    reach = 24,
}

// Where main.tscn places things. The script reads the Coin node's position
// before the Session opens (scripts/level.odin), so the scene is the only place
// it is written.
Level :: struct {
    coin: i32 `replay:"range=40:600"`, // the coin's x
}

World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats,
    coins:     u8 `replay:"range=0:1"`,
    bags:      [SEATS]u8 `replay:"range=0:1"`,
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}

Control :: struct {
    move: i8 `replay:"range=-1:1"`,
}

Action :: struct {
    take: bool,
}

Event :: struct {
    seat: r.Seat,
}

// Event key of a pickup. The taking seat is the event source, and one accepted
// action takes at most one coin.
PICKUP_KEY :: 1

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level}
}

step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }
}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if !value.take ||
       seat not_in w.connected ||
       w.coins == 0 ||
       abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins -= 1
    w.bags[seat] += 1
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

// An action is one request: the pickup.
action_invariant :: proc(a: Action) -> bool {
    return a.take
}

// The one coin is either on the board or in one bag.
world_invariant :: proc(w: World) -> bool {
    total := u32(w.coins)

    for bag in w.bags {
        total += u32(bag)
    }

    return total == 1
}
```

| Name | Meaning |
| --- | --- |
| `World` | The whole state of the game. Replay copies it, sends it and restores it. |
| `` `replay:"range=a:b"` `` | The values a field may hold. The build writes the checks. |
| `` `replay:"content"` `` | A value that is fixed for the session and must be the same in every build that plays together. |
| `Control` | What a player holds down this tick. Sent every tick. |
| `Action` | A single request, sent once. |
| `Event` | Something that happened and should be shown: a flash, a sound. |
| `step` | Runs once per tick, 60 times a second, for everyone at once. |
| `action` | Runs once per request. Returning false refuses it. |
| `world_invariant`, `action_invariant` | Rules a range cannot state. A World that breaks them is refused. |
| `r.Seat`, `r.Seats` | A player's place, counted from 0, and a set of them. |

## The script

**File `scripts/starter.odin`**

```odin
//gd:extends Node2D
//gd:class ReplayStarter
package scripts

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import game "../shared/game"

Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)

ReplayStarter :: struct {
    owner:            gd.Node2d,
    player_presented: gd.Signal3(int, f32, bool) `gd:"args=index,x,connected"`,
    board_presented:  gd.Signal4(int, u8, u8, bool) `gd:"args=player,first_bag,second_bag,coin_visible"`,
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    pickup_flash:     gd.Packed_Scene `gd:"export"`,
    pickup_sound:     gd.Audio_Stream `gd:"export"`,
    flash_seconds:    f64 `gd:"export,range=0.05:4:0.05,default=0.45"`,
    // The Session group (Role, Port, Address), stored as session_role,
    // session_port and session_address: what pressing Play does when the
    // matching launch setting is unset.
    settings:         rgd.Settings `gd:"prefix=session"`,
    effect_anchor:    gd.Node2d `gd:"onready=Effects"`,
    coin:    ^PickupView `gd:"onready=Coin"`,
    effects: Starter_Effects,
    session: Session,
    ready:   bool,
    drive:   i8,
    manual:  bool,
}

replay_starter_ready :: proc(self: ^ReplayStarter) {
    if self.coin == nil {
        replay_starter_emit_status_reported(self, "Cannot start: Coin needs the PickupView script.")
        gd.print("REPLAY_STARTER_ERROR Coin needs the PickupView script.")
        return
    }

    rules, level, report := starter_content(self.coin)

    if report.error != .None {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", rgd.report_message(&report)))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s: %s", rgd.report_path(&report), rgd.report_message(&report)))
        return
    }

    // The role, port and address: the REPLAY_STARTER_ROLE, _PORT and _ADDRESS
    // environment variables, else `-- --role=host` and the like on the command
    // line, else on web the page URL query (`?role=host`), else the Session
    // group in the Inspector.
    options, problem := rgd.settings_options(&self.settings, "REPLAY_STARTER")

    if problem != "" {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s.", problem))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s", problem))
        return
    }

    // The link settings: REPLAY_STARTER_LATENCY and _JITTER in milliseconds,
    // _LOSS and _DUPLICATE in percent, or `--latency=60` and the like. They
    // make this window's connection worse, to try the game on a bad one.
    options = rgd.settings_link(options, "REPLAY_STARTER")

    options.network.content = game.content(game.initial(level, rules))

    if error := rgd.session_open(
        &self.session,
        r.Frame(game.World){state = game.initial(level, rules)},
        game.model(),
        options,
    ); error != .None {
        detail := rgd.session_setup_message(&self.session)
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v: %s", error, detail))
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", detail))
        return
    }

    if !effects_open(
        &self.effects,
        self.effect_anchor,
        self.pickup_flash,
        self.pickup_sound,
        self.flash_seconds,
        options.network.epoch,
    ) {
        replay_starter_emit_status_reported(
            self,
            "Cannot start pickup effects. Check Pickup Flash and Pickup Sound in the Inspector.",
        )
        gd.error("REPLAY_STARTER_ERROR pickup effects could not initialize")
        rgd.session_close(&self.session)
        return
    }

    self.ready = true
}

replay_starter_process :: proc(self: ^ReplayStarter, dt: f64) {
    if !self.ready {
        return
    }

    control := game.Control {
        move = self.drive,
    }

    if !self.manual {
        control.move = rgd.sample_axis("move_left", "move_right")
    }

    if gd.is_action_just_pressed("take") {
        replay_starter_take(self)
    }

    if error := rgd.session_frame(&self.session, dt, control); error != .None {
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v", error))
        return
    }

    if !rgd.presentation_frame(&self.effects.presentation, &self.session, dt) {
        gd.error("REPLAY_STARTER_ERROR effect presentation failed")
        return
    }

    sample, available := rgd.session_render_sample(&self.session)

    if !available {
        replay_starter_emit_status_reported(self, rgd.session_wait_message(&self.session))
        return
    }

    for seat in r.Seat(0) ..< game.SEATS {
        x, connected := rgd.sample_value(sample, seat, seat_position)
        replay_starter_emit_player_presented(self, int(seat), x, connected)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}

// A seat's position, present while that seat is connected.
seat_position :: proc(world: game.World, seat: r.Seat) -> (f32, bool) {
    return f32(world.positions[seat]), seat in world.connected
}

// The status line names the local player as people count, from 1 (0 while
// watching).
starter_board :: proc(self: ^ReplayStarter, seat: r.Seat, world: game.World) {
    replay_starter_emit_board_presented(self, r.seat_number(seat), world.bags[0], world.bags[1], world.coins != 0)
}

replay_starter_finalize :: proc(self: ^ReplayStarter) {
    self.ready = false

    if rgd.session_close(&self.session) != .None {
        gd.error("REPLAY_STARTER_ERROR Session cleanup remains pending")
    }

    effects_close(&self.effects)
}

@(gd_method)
replay_starter_move :: proc(self: ^ReplayStarter, direction: gd.Int) {
    self.manual = true
    self.drive = i8(clamp(direction, -1, 1))
}

@(gd_method)
replay_starter_take :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{take = true})
    }
}

// Observations for automated checks. "seat" counts players from 1, as the
// status label does (0 for none); "x" reads the local player's position.
@(gd_method)
replay_starter_probe :: proc(self: ^ReplayStarter, key: string) -> gd.Int {
    frame, ok := rgd.session_authority_state(&self.session)

    if key == "ready" {
        return gd.Int(ok)
    }

    if !ok {
        return -1
    }

    seat := rgd.session_seat(&self.session)

    switch key {
    case "seat":
        return gd.Int(r.seat_number(seat))
    case "coin":
        return gd.Int(frame.state.coins)
    case "bag1":
        return gd.Int(frame.state.bags[0])
    case "bag2":
        return gd.Int(frame.state.bags[1])
    case "x":
        return seat == r.NO_SEAT ? -1 : gd.Int(frame.state.positions[seat])
    case "tick":
        return gd.Int(frame.tick)
    }

    return -1
}
```

| Call | Meaning |
| --- | --- |
| `rgd.session_open` | Starts the session in the role the settings ask for. |
| `rgd.session_frame(&self.session, dt, control)` | Once per frame: sends this player's `Control` and advances the game. |
| `rgd.session_issue(&self.session, action)` | Sends one `Action`. |
| `rgd.session_render_sample`, `rgd.sample_value` | The World to draw this frame, with positions blended between two ticks. |
| `rgd.present_values` | Hands the World to a procedure that updates the view. |
| `rgd.session_authority_state` | The latest state the host has confirmed. |
| `replay_starter_move`, `_take`, `_probe` | Methods a test or a GDScript calls: drive the player, ask for the coin, read a value. |

## Where to change what

| I want to… | Change |
| --- | --- |
| Remember something new | a field in `World`, with its range |
| Let a player hold a new control | a field in `Control`, and the sampling in `replay_starter_process` |
| Let a player ask for something new | a field in `Action`, the rule in `action`, and a method that calls `rgd.session_issue` |
| Make something happen over time | `step` |
| Show something new | `starter_board` and a signal, and the nodes in `presentation.gd` |

## Related

- Why the rules are separate, and what a correction is:
  [Replay overview](../../replay/index.md) and
  [World and history](../../replay/architecture.md).
- The same starter, step by step: [Connect a Godot session](../../replay/godot.md).
- A longer worked change: [Add a shared-key door](../../replay/locked-door.md).
