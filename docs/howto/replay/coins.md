<!-- howto: base=build/template/replay -->
# Complete example: coins for two

Two players on a line. A coin lies between them and comes back three seconds
after it is taken; a player can hand a coin to the other; the first with
three coins wins. This page is the whole game beyond what the starter ships:
the rules, the script and the view in full, with the explanation in the
comments.

| Part of the game | Mechanism | Explained in |
| --- | --- | --- |
| Walking | a `Control` field, applied in `step` | [the core](core.md) |
| Taking and giving | two kinds of `Action` and their rules | [a request](second-request.md) |
| The coin coming back | a timer field in the `World` | [after a delay](respawn.md) |
| A leaving player | the `leaves` set in `step` | [when a player leaves](leaves.md) |
| The winner on screen | a signal from the script to the view | this page |

## Set up

Start from [the Replay core project](core.md) and replace the three files
below. In **Project > Project Settings > Input Map**, add the action `give`
(G) beside the starter's actions.

## The rules

**Replace `shared/game/game.odin`**

```odin
//gd:replay_model
package starter_game

// The rules of a small game: two players on a line, one coin that comes back
// three seconds after it is taken, and the first player with three coins
// wins. A player can also hand a coin to the other player.
//
// Nothing in this file touches Godot, the network or the clock. Replay runs
// these procedures on every machine, and runs them again with corrected
// inputs when a late message changes the past, so everything they depend on
// is in the World or in the inputs.

import r "godot:replay"

SEATS :: 2
REFILL_TICKS :: 180 // three seconds at 60 ticks a second
WIN_COINS :: 3

Pickup_Rules :: struct {
    reach: i32 `replay:"range=1:96"`,
}

DEFAULT_PICKUP :: Pickup_Rules {
    reach = 24,
}

// Where main.tscn places things, read once before the session opens
// (scripts/level.odin).
Level :: struct {
    coin: i32 `replay:"range=40:600"`, // the coin's x
}

// Everything the game remembers. Replay copies it, sends it and restores it.
// A `range` tag says which values a field may hold; the build writes the
// checks. `content` marks values that are fixed for a session and must be the
// same in every build that plays together.
World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    connected: r.Seats, // the seats that have a player right now
    coins:     u8 `replay:"range=0:1"`, // on the board
    bags:      [SEATS]u8 `replay:"range=0:3"`,
    refill:    u16 `replay:"range=0:180"`, // ticks until the coin is back; 0 while it is on the board
    winner:    r.Seat, // r.NO_SEAT until somebody has WIN_COINS
    pickup:    Pickup_Rules `replay:"content"`,
    level:     Level `replay:"content"`,
}

// What a player holds down. Sent every tick.
Control :: struct {
    move: i8 `replay:"range=-1:1"`,
}

// What a player asks for. Sent once. Exactly one field is set.
Action :: struct {
    take: bool, // take the coin from the board
    give: bool, // hand a coin from my bag to the other player
}

// Something that happened and should be shown: here, a pickup.
Event :: struct {
    seat: r.Seat,
}

// Tells pickups apart from other kinds of event.
PICKUP_KEY :: 1

initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {positions = {220, 420}, coins = 1, winner = r.NO_SEAT, pickup = pickup, level = level}
}

// Once per tick, for everyone at once. `joins` and `leaves` are the seats
// that came and went on this tick.
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    // A player who leaves loses their coins; the coin on the board keeps
    // coming back, so the other player can still win.
    for seat in leaves {
        w.bags[seat] = 0
    }

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }

    // A timer is a field that counts down. It reaches zero on the same tick
    // on every machine.
    if w.refill > 0 {
        w.refill -= 1

        if w.refill == 0 {
            w.coins = 1
        }
    }
}

// Once per request. Returning false refuses it and leaves the World as it
// was, so test everything before changing anything.
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if seat not_in w.connected || w.winner != r.NO_SEAT {
        return false
    }

    if value.give {
        other := r.Seat(1) - seat // the other of the two seats

        if other not_in w.connected ||
           w.bags[seat] == 0 ||
           abs(w.positions[seat] - w.positions[other]) > w.pickup.reach {
            return false
        }

        w.bags[seat] -= 1
        coin_received(w, other)
        return true
    }

    if w.coins == 0 || abs(w.positions[seat] - w.level.coin) > w.pickup.reach {
        return false
    }

    w.coins = 0
    w.refill = REFILL_TICKS
    coin_received(w, seat)
    // For the view: a flash and a sound where the coin was.
    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
    return true
}

// A coin lands in a bag, and may win the game.
coin_received :: proc(w: ^World, seat: r.Seat) {
    w.bags[seat] += 1

    if w.bags[seat] == WIN_COINS {
        w.winner = seat
    }
}

// Which requests make sense at all: one thing at a time.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.give
}

// What must always be true of a World, beyond the ranges: the coin is on the
// board exactly when no refill is counting down.
world_invariant :: proc(w: World) -> bool {
    return (w.coins == 1) == (w.refill == 0)
}
```

## The script

It opens the session, reads the keys, sends requests, and tells the view
what to show. The parts that this game adds are the `winner_presented`
signal, the `give` key and method, and the `winner` probe.

**Replace `scripts/starter.odin`**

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
    winner_presented: gd.Signal1(int) `gd:"args=player"`,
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

    if gd.is_action_just_pressed("give") {
        replay_starter_give(self)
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
    // The winner as people count players: 1 or 2, and 0 while nobody has won.
    replay_starter_emit_winner_presented(self, r.seat_number(world.winner))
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

// Ask to hand a coin to the other player. A key, a button or a test calls
// this; the rule in shared/game decides.
@(gd_method)
replay_starter_give :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{give = true})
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
    case "winner":
        return gd.Int(r.seat_number(frame.state.winner))
    }

    return -1
}
```

## The view

**Replace `presentation.gd`**

```gdscript
extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

var winner := 0

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.winner_presented.connect(present_winner)
	session.status_reported.connect(show_status)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	var result := "first to 3 wins" if winner == 0 else "player %d wins" % winner
	status.text = "COINS · %s · bags %d / %d · %s\nArrows move · Space takes the coin · G gives one away" % [who, first_bag, second_bag, result]

func present_winner(player: int) -> void:
	winner = player

func show_status(message: String) -> void:
	status.text = message
```

## What runs where

| Code | Runs on | When |
| --- | --- | --- |
| `step` | every machine that simulates | once per tick, and again when a tick is replayed |
| `action` | the asking window as a prediction, the host as the decision | once per request, and again when its tick is replayed |
| `replay_starter_process` | every window | every frame |
| `starter_board` | every window | every frame, with the World to show |
| `presentation.gd` | every window | when the script emits a signal |

## Check it

Rebuild and run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Take the coin three times, or collect one and give it away first: the status
line names the winner in both windows, and after that the coin stays where
it is.

## Where to take it next

- Check the winning rule, or two players reaching for the last coin on the
  same tick, without starting the game: [test the rules](rules-test.md).
- A flash and a sound for the hand-over, like the pickup has:
  [presentation](../../replay/presentation.md).
- Rounds, a lobby and returning players:
  [recovery](../../replay/recovery.md).
