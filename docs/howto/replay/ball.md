<!-- howto: base=build/template/replay -->
# A ball that rolls and bounces

A ball lies on the line. A player who walks into it kicks it; it flies, comes
back off a wall, slows down and stops, in the same place on every machine.
The end of the page says what to use when one ball is not enough: stacks,
slopes, joints, or Godot's own physics bodies.

Starts from [the Replay core](core.md).

## The idea

The starter has no physics engine, and one ball does not need one. Its motion
is a few lines in `step`: a position, a speed, and what changes them each
tick. Because the motion is in the rules, everything Replay does for the
rules it does for the ball: a player who kicks sees it fly at once, a late
message corrects it, a player who joins gets it where it is.

Godot's physics nodes cannot be used for this. The rules run again for past
ticks, and a `RigidBody2D` cannot be set back and stepped again.

## 1. The ball in the World

**In `shared/game/game.odin`**

```odin
// The ball's place and speed are whole numbers of sixteenths of a pixel.
// Whole numbers add up to the same result on every machine, and sixteenths
// let the ball slow down a little at a time.
UNIT :: 16
WALL_LEFT :: 40 * UNIT
WALL_RIGHT :: 600 * UNIT
BALL_START :: 520 * UNIT
BALL_KICK :: 8 * UNIT // speed after a kick, each tick
BALL_DRAG :: 1 // speed lost each tick
BALL_REACH :: 20 // how near a player must be to kick, in pixels

Ball :: struct {
    at:    i32 `replay:"range=640:9600"`,
    speed: i32 `replay:"range=-128:128"`,
}

World :: struct {
    ball:      Ball,
```

**In `shared/game/game.odin`**

```odin
initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
    return {ball = {at = BALL_START}, positions = {220, 420}, coins = 1, pickup = pickup, level = level}
}
```

## 2. Move it every tick

**In `shared/game/game.odin`**

```odin
step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.connected += joins
    w.connected -= leaves

    for seat in w.connected {
        w.positions[seat] = clamp(w.positions[seat] + i32(inputs[seat].move) * 3, 40, 600)
    }

    ball_step(w, inputs)
}
```

At the end of the file:

**In `shared/game/game.odin`**

```odin
// Move the ball one tick: kicks, then the motion, the walls and the drag.
ball_step :: proc(w: ^World, inputs: [SEATS]Control) {
    ball := &w.ball

    // A player who walks into the ball kicks it the way they walk. Two players
    // who kick from both sides cancel out.
    kick: i32

    for seat in w.connected {
        offset := ball.at / UNIT - w.positions[seat]
        move := i32(inputs[seat].move)

        if move != 0 && abs(offset) <= BALL_REACH && offset * move >= 0 {
            kick += move
        }
    }

    if kick != 0 {
        ball.speed = kick * BALL_KICK
    }

    ball.at += ball.speed

    // A wall sends the ball back by as much as it went past.
    if ball.at > WALL_RIGHT {
        ball.at = 2 * WALL_RIGHT - ball.at
        ball.speed = -ball.speed
    } else if ball.at < WALL_LEFT {
        ball.at = 2 * WALL_LEFT - ball.at
        ball.speed = -ball.speed
    }

    // Drag takes the same speed away each tick until the ball rests.
    if ball.speed > 0 {
        ball.speed -= BALL_DRAG
    } else if ball.speed < 0 {
        ball.speed += BALL_DRAG
    }
}
```

A kick of 8 pixels a tick that loses a sixteenth each tick carries the ball
516 pixels in a little over two seconds.

## 3. Show it

**In `scripts/starter.odin`**

```odin
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    ball_presented:   gd.Signal1(f32) `gd:"args=x"`,
```

In `replay_starter_process`, after the loop over the seats:

**In `scripts/starter.odin`**

```odin
    ball, _ := rgd.sample_value(sample, 0, ball_position)
    replay_starter_emit_ball_presented(self, ball)
```

At the end of the file:

**In `scripts/starter.odin`**

```odin
// The ball's place in pixels. It is always on the board, so the key is not
// used.
ball_position :: proc(world: game.World, _: int) -> (f32, bool) {
    return f32(world.ball.at) / game.UNIT, true
}
```

`rgd.sample_value` reads the ball from the two ticks around the moment being
drawn and blends them, so the ball moves smoothly at any frame rate.

**Replace `presentation.gd`**

```gdscript
extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# The ball's mark, made the first time the game reports the ball.
var ball: Polygon2D = null

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.ball_presented.connect(present_ball)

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

func present_ball(x: float) -> void:
	if ball == null:
		ball = Polygon2D.new()
		ball.name = "Ball"
		ball.polygon = PackedVector2Array([Vector2(0, -8), Vector2(8, 0), Vector2(0, 8), Vector2(-8, 0)])
		ball.color = Color(1, 0.6, 0.2)
		ball.position.y = first_player.position.y
		get_parent().add_child(ball)
	ball.position.x = x
```

## Check it

Rebuild, then run a host and a guest (see [the core](core.md#get-it-and-run-it)).
An orange diamond lies on the right. Walk the first player into it: it flies
to the right wall, comes back, rolls through both players and stops near the
left end, at the same spot in both windows. Walk into it from the other side
and it goes the other way.

## Pitfalls

- **Whole numbers, not floats.** The same float sum can come out differently
  on two machines or two builds, and the windows then stop agreeing exactly
  about where the ball is. Integers in a small unit always agree.
- **Stay inside the ranges.** `at` and `speed` have a `range`, and a World
  outside its ranges is invalid. The wall check runs before the tick ends,
  and a kick sets the speed, it does not add to it.
- **A fast ball can skip a thin thing.** The ball moves up to 8 pixels a
  tick. Anything it should hit must be wider than that, or the check must
  look at the whole stretch it moved over.
- **Only the inputs and the World.** A kick reads `inputs`, the same values
  on every machine. Reading a key or a node inside `ball_step` would break
  the game for everyone else.
- **Every build must agree.** Players with and without this change cannot
  play together; the session refuses the join.

## When one ball is not enough

Motion written by hand stops being pleasant at about the point where things
rest on each other. There are two other ways, and both are a different
starting project, not a change to the starter.
[The Replay physics core](core-physics.md) is the first of them as a small
complete game.

| You want | Use | Start from |
| --- | --- | --- |
| Boxes that stack, slopes, joints, a character that walks on things, all predicted and corrected like the ball here | Box3D, a physics engine that Replay can step, set back and step again | [The Replay physics core](core-physics.md), which lists `examples/replay_box3d_hello` in full; `examples/replay_dockyard` is a whole game |
| Godot's own `RigidBody2D` or `RigidBody3D` | Owner observations: one player's window runs the body and sends where it is, and the rules use those values | [Owner observations and engine physics](../../replay/owner-streams.md); `examples/replay_slopball` (2D) and `examples/replay_slopball3d` |

What each costs:

- **Box3D** is a native library the game ships. Every player needs the same
  build of it, and the whole physics world is part of the saved state. Read
  [physics ownership](../../box3d/ownership.md) first, then
  [physics networking](../../replay/box3d-networking.md).
- **Engine physics** is not run again for past ticks. The window that owns a
  body is trusted to report it, and the others see it a moment late. It
  suits a ball that players take turns to own; it does not suit two players
  pushing the same crate at once.

## Related

- A ball that players pick up and carry, with Kit:
  [one ball, many hands](../kit/ball.md).
- Many moving things instead of one: [objects that come and go](spawn.md)
  and [shoot](shoot.md).
- Check the motion without opening a window: [test the rules](rules-test.md).
