<!-- howto: base=examples/hello_net -->
# Send a message to one player

A player presses a key to nudge the player nearest to them. Only that player
sees "Grace nudged you". Nobody else receives anything, and nothing about the
game changes.

Starts from [the Kit core](core.md).

## When a message is the right tool

| The thing | Use |
| --- | --- |
| A value everyone should see and newcomers should receive | a `replicate` field |
| A request that changes the game | a [command](commands.md) |
| A moment for everyone to see | an [event](effects.md) |
| Something for one player only, with nothing to remember: a nudge, a whisper, a private hint | a message (this page) |

A message is delivered to the players who are there when it is sent. A player
who joins a second later never receives it.

## 1. Declare the message

A message is a struct, a route number, and a procedure that receives it.

**In `scripts/hello.odin`**

```odin
// A nudge from one player to another. A message is a small struct of
// fixed-size fields with no gaps between them.
Nudge :: struct {
    to:   u8, // the player it is for
    from: u8, // filled in by the host, which knows who sent it
}

// The route number of the message. Kit uses 0, 2 and 3 itself.
TAG_NUDGE :: u8(4)
```

**In `scripts/hello.odin`**

```odin
// Runs when a nudge message arrives. On the host, `from` is the player whose
// connection it came on, so the host can trust it and stamps it on the
// message. On a client the message came from the host, and `from` is not set.
@(gd_message = "TAG_NUDGE")
hello_net_nudge :: proc(self: ^HelloNet, from: knet.Player_Id, msg: Nudge) {
    nudge := msg

    if self.ses.is_host {
        nudge.from = u8(from)
    }

    nudge_deliver(self, nudge)
}
```

From the procedure's name the build generates two ways to send:

| Call | Sends to |
| --- | --- |
| `hello_net_nudge_send(&self.ses, msg, ksess.HOST_PEER)` | the host (the only place a client can send to) |
| `hello_net_nudge_send(&self.ses, msg, ksess.BROADCAST_PEER)` | everyone, from the host |
| `hello_net_nudge_send_to(&self.ses, player, msg)` | one player, from the host |

## 2. Send it

Add an input action named `nudge` in **Project > Project Settings > Input
Map** and give it the N key, and a **Label** named `Hint` under the root of
`hello.tscn`.

**In `hello.tscn`**

```ini
[node name="Hint" type="Label" parent="."]
offset_left = 8.0
offset_top = 332.0
offset_right = 400.0
offset_bottom = 355.0
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // A line of text for this window only.
    hint:          gd.Label `gd:"onready=Hint"`,
}
```

**In `scripts/hello.odin`**

```odin
    // Nudge the nearest other player. A client's messages go to the host,
    // which passes this one on; the host delivers its own directly.
    if gd.is_action_just_pressed("nudge") {
        if target, found := nearest_other(self, player); found {
            nudge := Nudge {
                to   = target.pid,
                from = player.pid,
            }

            if self.ses.is_host {
                nudge_deliver(self, nudge)
            } else {
                hello_net_nudge_send(&self.ses, nudge, ksess.HOST_PEER)
            }
        }
    }
}
```

The last brace closes `hello_net_process`.

**In `scripts/hello.odin`**

```odin
// The square nearest to `me` that is not `me`.
nearest_other :: proc(self: ^HelloNet, me: ^actors.Player) -> (^actors.Player, bool) {
    best: ^actors.Player
    best_distance := max(f32)

    for row in player_all(&self.boot) {
        other := row.entity
        distance := abs(other.x - me.x) + abs(other.y - me.y)

        if other != me && distance < best_distance {
            best, best_distance = other, distance
        }
    }

    return best, best != nil
}
```

## 3. Deliver it

**In `scripts/hello.odin`**

```odin
// Show a nudge that is for this window's player, or, on the host, pass on
// one that is for somebody else.
nudge_deliver :: proc(self: ^HelloNet, nudge: Nudge) {
    if knet.Player_Id(nudge.to) == self.ses.me {
        name := "someone"

        if sender, known := ksess.session_player(&self.ses, knet.Player_Id(nudge.from)); known {
            name = sender.name
        }

        gd.set_text(self.hint, fmt.tprintf("%s nudged you", name))
    } else if self.ses.is_host {
        hello_net_nudge_send_to(&self.ses, knet.Player_Id(nudge.to), nudge)
    }
}
```

**In `scripts/hello.odin`**

```odin
import "core:fmt"
import actors "actors"
import gd "godot:godot"
```

## The path of one nudge

| Step | Machine |
| --- | --- |
| Grace presses N; her window sends `Nudge{to = Lin}` to the host | Grace |
| `hello_net_nudge` runs with `from = Grace`, taken from the connection; the host stamps it and sends the message on to Lin | host |
| `hello_net_nudge` runs; the message is for this player; the hint is set | Lin |

## Check it

Build and start three windows with names (`--name=Ada`, `--name=Grace`,
`--name=Lin`). Move two squares together and press N in one: the other
window shows who nudged, and the third shows nothing.

## Pitfalls

- **Clients talk to the host only.** A client cannot send to another client.
  The host receives the message and decides whether to pass it on, which is
  also where you refuse a player who nudges fifty times a second.
- **Trust `from`, not the message.** On the host, `from` is taken from the
  connection. A `from` field inside the message is whatever the sender wrote,
  so the host overwrites it.
- **No gaps in the struct.** A message crosses the wire as its bytes. Use
  fixed-size fields and order them so that the compiler adds no padding; the
  build refuses a struct with hidden bytes, a pointer or a string.
- **Not for state.** "The score is now 5" as a message leaves a newcomer
  without the score. Put state in a field.
- **Pick route numbers from 4 up.** Kit uses 0 (chat), 2 (large data) and 3
  (the simulation lane).

## Related

- Text between players: [chat](chat.md) already does it.
- Sending something large, such as a level file or a replay:
  [`kit/xfer`](../../kit/xfer.md).
- The rules in full: [`kit/net`: typed app messages](../../kit/net.md#typed-app-messages).
