<!-- howto: base=build/template/replay -->
# Shoot

A player presses a key and a bullet flies the way they last moved. It hits
the other player if it reaches them, and that player's hit count goes up in
every window. A player can fire twice a second.

Starts from [the Replay core](core.md). Bullets are
[objects that come and go](spawn.md): that page explains the pool.

## The idea

A bullet is a value in the World that the rules move one step per tick.
Because every machine runs the same rules on the same World, every machine
has the bullet in the same place on the same tick, and they all agree on
whether it hit. Nothing about a bullet is sent on its own.

There is nothing to do about latency here either. A window that is ahead of
the host predicts the shot, the host applies the request on a tick, and if
that changes the outcome the window runs its ticks again from the host's
result.

| Step | Where in the rules |
| --- | --- |
| A player asks to fire | `action`: refuse while reloading, else add a bullet |
| The bullet flies | `step`: move every bullet one step |
| It hits or leaves | `step`: remove it; a hit raises the player's count |

## 1. The World

**In `shared/game/game.odin`**

```odin
SEATS :: 2
BULLETS :: 8 // how many bullets can fly at once
BULLET_SPEED :: 9 // pixels a bullet moves in one tick
RELOAD_TICKS :: 30 // half a second between a player's shots
HIT_REACH :: 12 // a bullet hits a player this close to it; more than half BULLET_SPEED, so none slips past
MOST_HITS :: 9
```

**In `shared/game/game.odin`**

```odin
// A bullet in flight.
Bullet :: struct {
    x:    i32 `replay:"range=40:600"`,
    way:  i8 `replay:"range=-1:1"`, // -1 flies left, 1 flies right
    from: r.Seat, // who fired it; it does not hit them
}

World :: struct {
    positions: [SEATS]i32 `replay:"range=40:600"`,
    facing:    [SEATS]i8 `replay:"range=-1:1"`, // the way each player last moved
    reload:    [SEATS]u8 `replay:"range=0:30"`, // ticks until each player may fire again
    hits:      [SEATS]u8 `replay:"range=0:9"`, // how often each player has been hit
    bullets:   r.Pool(Bullet, BULLETS),
```

**In `shared/game/game.odin`**

```odin
initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    // The two players start facing each other.
    return {positions = {220, 420}, facing = {1, -1}, coins = 1, pickup = pickup, level = level}
}
```

Firing is a second kind of request:

**In `shared/game/game.odin`**

```odin
// One request. Exactly one of the fields is set (action_invariant).
Action :: struct {
    take: bool, // take the coin from the board
    fire: bool, // fire a bullet the way I face
}
```

**In `shared/game/game.odin`**

```odin
// An action is one request: the pickup or a shot, never both and never
// neither.
action_invariant :: proc(a: Action) -> bool {
    return a.take != a.fire
}
```

## 2. Fire

**In `shared/game/game.odin`**

```odin
action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    if value.fire {
        if seat not_in w.connected || w.reload[seat] > 0 {
            return false
        }

        // A full pool refuses the shot, and then no reload time starts.
        bullet := Bullet {
            x    = w.positions[seat],
            way  = w.facing[seat],
            from = seat,
        }

        if _, fired := r.pool_insert(&w.bullets, bullet); !fired {
            return false
        }

        w.reload[seat] = RELOAD_TICKS
        return true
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

## 3. Fly and hit

**In `shared/game/game.odin`**

```odin
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)

        if inputs[seat].move != 0 {
            w.facing[seat] = inputs[seat].move
        }

        if w.reload[seat] > 0 {
            w.reload[seat] -= 1
        }
    }

    // Move every bullet one step. A bullet that leaves the room or reaches a
    // player other than its shooter is removed; the player's hits go up.
    cursor: r.Pool_Cursor

    for bullet, id in r.pool_each(&w.bullets, &cursor) {
        next := bullet.x + i32(bullet.way) * BULLET_SPEED

        if next < 40 || next > 600 {
            r.pool_remove(&w.bullets, id)
            continue
        }

        bullet.x = next

        for seat in w.connected {
            if seat == bullet.from || abs(w.positions[seat] - next) > HIT_REACH {
                continue
            }

            w.hits[seat] = min(w.hits[seat] + 1, MOST_HITS)
            r.pool_remove(&w.bullets, id)
            break
        }
    }
}
```

## 4. The key, and what the view needs

Add an input action named `fire` in **Project > Project Settings > Input
Map** and give it the X key.

**In `scripts/starter.odin`**

```odin
    if gd.is_action_just_pressed("fire") {
        replay_starter_fire(self)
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

    for slot in 0 ..< game.BULLETS {
        x, flying := rgd.sample_value(sample, slot, bullet_position)
        replay_starter_emit_bullet_presented(self, slot, x, flying)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}
```

The script reports every slot of the bullet pool each frame, and the hit
counts with the rest of the board:

**In `scripts/starter.odin`**

```odin
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    // One call per pool slot each frame: where its bullet is, and whether
    // the slot holds a bullet at all.
    bullet_presented: gd.Signal3(int, f32, bool) `gd:"args=slot,x,flying"`,
    hits_presented:   gd.Signal2(u8, u8) `gd:"args=first,second"`,
```

**In `scripts/starter.odin`**

```odin
    for slot in 0 ..< game.BULLETS {
        x, flying := rgd.sample_value(sample, slot, bullet_position)
        replay_starter_emit_bullet_presented(self, slot, x, flying)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}
```

**In `scripts/starter.odin`**

```odin
starter_board :: proc(self: ^ReplayStarter, seat: r.Seat, world: game.World) {
    replay_starter_emit_board_presented(self, r.seat_number(seat), world.bags[0], world.bags[1], world.coins != 0)
    replay_starter_emit_hits_presented(self, world.hits[0], world.hits[1])
}
```

At the end of the file:

**In `scripts/starter.odin`**

```odin
// The bullet in one slot of the pool, present while the slot is in use.
bullet_position :: proc(world: game.World, slot: int) -> (f32, bool) {
    return f32(world.bullets.values[slot].x), world.bullets.alive[slot]
}
```

**In `scripts/starter.odin`**

```odin
// Ask to fire. A key, a button or a test calls this; the rule in shared/game
// decides.
@(gd_method)
replay_starter_fire :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{fire = true})
    }
}
```

## 5. The view

**Replace `presentation.gd`**

```gdscript
extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# One mark per pool slot, made the first time the slot is reported.
var bullets: Array[Polygon2D] = []
var hits := [0, 0]

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.bullet_presented.connect(present_bullet)
	session.hits_presented.connect(present_hits)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	status.text = "REPLAY STARTER · %s · bags %d / %d · hit %d / %d\nArrows move · Space takes the coin near the center · X fires" % [who, first_bag, second_bag, hits[0], hits[1]]

func show_status(message: String) -> void:
	status.text = message

func present_bullet(slot: int, x: float, flying: bool) -> void:
	while bullets.size() <= slot:
		var mark := Polygon2D.new()
		mark.polygon = PackedVector2Array([Vector2(-3, -3), Vector2(3, -3), Vector2(3, 3), Vector2(-3, 3)])
		mark.color = Color(1, 1, 1)
		mark.position.y = first_player.position.y
		get_parent().add_child(mark)
		bullets.append(mark)
	bullets[slot].position.x = x
	bullets[slot].visible = flying

func present_hits(first: int, second: int) -> void:
	hits = [first, second]
```

`rgd.sample_value` blends a bullet's position between two ticks, so it moves
smoothly on screen although the rules move it nine pixels at a time.

## Check it

Rebuild, then run a host and a guest (see [the core](core.md#get-it-and-run-it)).
The players start facing each other. Press X in one window: a white square
flies to the other player and the status line's `hit` count for that player
goes up in both windows. Hold a direction and tap X quickly: at most two
bullets a second leave.

## Pitfalls

- **Keep the step smaller than twice the reach.** A bullet that moves 30
  pixels a tick past a player 12 pixels wide can be on one side on one tick
  and on the other side on the next. Here it moves 9 and reaches 12.
- **Start the reload only for a shot that was fired.** The rule checks the
  pool first. A refused request must leave the World as it was.
- **A bullet does not hit its shooter.** It starts on top of them. Without
  `from` it would hit on its first step.
- **Remove what leaves the room.** A bullet whose position goes out of its
  range makes the World invalid; the rule removes it before that.
- **A hit is something that happened.** To flash or play a sound for it,
  report it with `r.emit` where the count goes up
  ([show something when the game changes](effects.md)).
- **Every build must agree.** Players with and without this change cannot
  play together; the session refuses the join.

## Related

- The same game with Kit, where the host decides and the others watch:
  [fire projectiles](../kit/projectiles.md) and
  [shoot with an instant hit](../kit/hitscan.md).
- The pool, handles and slots: [objects that come and go](spawn.md).
- Bullets that bounce or collide with shapes need physics in the World:
  [physics networking](../../replay/box3d-networking.md).
