<!-- howto: base=build/template/replay -->
# Objects that come and go

A player presses a key and plants a flag where they stand. Up to eight flags
stand at once, and each is gone five seconds after it was planted. Every
window shows the same flags in the same places.

Starts from [the Replay core](core.md).

## The idea

A World has a fixed size, so things that come and go live in a pool:
`r.Pool(Flag, 8)` is room for eight flags. `r.pool_insert` puts a value in a
free slot, `r.pool_remove` frees the slot again, and which slots are in use
is part of the World: it is sent to a player who joins and restored when
ticks run again.

| To | Call |
| --- | --- |
| add an object | `r.pool_insert(&w.flags, value)`; false when the pool is full |
| visit every object | `for flag, id in r.pool_each(&w.flags, &cursor)` |
| remove one | `r.pool_remove(&w.flags, id)` |
| look one up later | `r.pool_get(&w.flags, id)`; false once it was removed |

## 1. The flag and its pool

**In `shared/game/game.odin`**

```odin
SEATS :: 2
FLAGS :: 8 // how many flags can stand at once
FLAG_TICKS :: 300 // a flag stands for five seconds, at 60 ticks a second
```

**In `shared/game/game.odin`**

```odin
// A flag a player planted. It stands where they stood and counts down.
Flag :: struct {
    x:    i32 `replay:"range=40:600"`,
    left: u16 `replay:"range=1:300"`, // ticks until it is removed
}

World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    // The flags that stand now. A pool has room for FLAGS values; which of
    // its slots are in use is part of the World like everything else.
    flags:     r.Pool(Flag, FLAGS),
```

Planting is a second kind of request:

**In `shared/game/game.odin`**

```odin
// One request. Exactly one of the fields is set (action_invariant).
Action :: struct {
    take:  bool, // take the coin from the board
    plant: bool, // plant a flag where I stand
}
```

**In `shared/game/game.odin`**

```odin
// An action is one request: the pickup or a flag, never both and never
// neither.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.plant
}
```

## 2. Plant one, and let each run out

**In `shared/game/game.odin`**

```odin
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if value.plant {
        if seat not_in w.connected {
            return false
        }

        // pool_insert reports false when every slot is in use; the request
        // is then refused and nothing changes.
        _, planted := r.pool_insert(&w.flags, Flag{x = w.positions[seat], left = FLAG_TICKS})
        return planted
    }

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
```

**In `shared/game/game.odin`**

```odin
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }

    // Count every flag down and remove the ones that have run out. Removing
    // the value the loop is on is allowed; it is not visited again.
    cursor: r.Pool_Cursor

    for flag, id in r.pool_each(&w.flags, &cursor) {
        flag.left -= 1

        if flag.left == 0 {
            r.pool_remove(&w.flags, id)
        }
    }
}
```

## 3. Ask to plant

Add an input action named `plant` in **Project > Project Settings > Input
Map** and give it the F key.

**In `scripts/starter.odin`**

```odin
    if gd.is_action_just_pressed("plant") {
        replay_starter_plant(self)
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

    for slot in 0 ..< game.FLAGS {
        x, standing := rgd.sample_value(sample, slot, flag_position)
        replay_starter_emit_flag_presented(self, slot, x, standing)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}
```

At the end of the file:

**In `scripts/starter.odin`**

```odin
// Ask to plant a flag. A key, a button or a test calls this; the rule in
// shared/game decides.
@(gd_method)
replay_starter_plant :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{plant = true})
    }
}
```

## 4. Show them

The script tells the view about every slot of the pool on every frame, the
way the starter reports each player: where the flag is, and whether the slot
holds one.

**In `scripts/starter.odin`**

```odin
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    // One call per pool slot each frame: where its flag stands, and whether
    // the slot holds a flag at all.
    flag_presented:   gd.Signal3(int, f32, bool) `gd:"args=slot,x,standing"`,
```

**In `scripts/starter.odin`**

```odin
    for slot in 0 ..< game.FLAGS {
        x, standing := rgd.sample_value(sample, slot, flag_position)
        replay_starter_emit_flag_presented(self, slot, x, standing)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}
```

At the end of the file:

**In `scripts/starter.odin`**

```odin
// The flag in one slot of the pool, present while the slot is in use.
flag_position :: proc(world: game.World, slot: int) -> (f32, bool) {
    return f32(world.flags.values[slot].x), world.flags.alive[slot]
}
```

The view keeps one mark per slot and shows or hides it:

**Replace `presentation.gd`**

```gdscript
extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# One mark per pool slot, made the first time the slot is reported.
var flags: Array[Polygon2D] = []

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.flag_presented.connect(present_flag)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	status.text = "REPLAY STARTER · %s · bags %d / %d\nArrows move · Space takes the coin near the center" % [who, first_bag, second_bag]

func show_status(message: String) -> void:
	status.text = message

func present_flag(slot: int, x: float, standing: bool) -> void:
	while flags.size() <= slot:
		var mark := Polygon2D.new()
		mark.polygon = PackedVector2Array([Vector2(-5, 10), Vector2(5, 10), Vector2(0, -16)])
		mark.color = Color(0.95, 0.85, 0.3)
		mark.position.y = first_player.position.y
		get_parent().add_child(mark)
		flags.append(mark)
	flags[slot].position.x = x
	flags[slot].visible = standing
```

## Referring to one object later

`r.pool_insert` also returns a handle, an `r.Handle(Flag)`. Keep it in the
World when the rules need a particular object again, for example the flag a
player is carrying. `r.pool_get` gives the value back while the object
exists, and reports false after it was removed, even when its slot holds
another object by then. Do not keep the pointer `pool_get` returns; it is
good for the current call only.

## Check it

Rebuild, then run a host and a guest (see [the core](core.md#get-it-and-run-it)).
Press F in one window: a flag appears under that player in both windows and
is gone five seconds later. Walk and press F again while the first still
stands: two flags. A ninth flag while eight stand is refused; nothing
happens until one runs out.

## Pitfalls

- **A pool is as large as you declare it.** Decide what a full pool means.
  Here the request is refused; a game could remove the oldest flag instead.
- **Ranges apply to the objects that exist.** `left` is 1 to 300 while a
  flag stands. Remove the flag on the tick it reaches zero, as `step` does,
  so no standing flag is ever outside its range.
- **A slot is not an object.** The view above shows one mark per slot. A
  slot that is freed and used again holds a different flag. A view that
  animates each object's arrival should compare handles, which change when
  a slot is reused.
- **The flag stands where the player was on the tick the request was
  applied.** For a moving player that can be a step away from where their
  square is drawn at the key press.
- **Do not create or free nodes from the rules.** The rules change the
  pool; the view follows it, as with everything else in the World.
- **Every build must agree.** Players with and without this change cannot
  play together; the session refuses the join.

## Related

- A countdown for a single thing: [make something happen after a delay](respawn.md).
- A second kind of request, step by step: [let a player ask for something](second-request.md).
- A random place for a new object: [use random numbers](random.md).
- What belongs in the World: [World and history](../../replay/architecture.md).
