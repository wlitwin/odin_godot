<!-- howto: base=examples/hello_net -->
# Follow your own player with the camera

Each window's camera stays on that window's own square. Two players in the
same game see different parts of the floor.

Starts from [the Kit core](core.md). Nothing here goes over the network: what
a player looks at is local.

## 1. One camera in the scene

Add a **Camera2D** named `Camera` under the root of `hello.tscn`:

**In `hello.tscn`**

```ini
[node name="Camera" type="Camera2D" parent="."]
position = Vector2(320, 180)
zoom = Vector2(2, 2)
position_smoothing_enabled = true
```

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The one camera of this window; hello.tscn has it as a Camera2D node.
    camera:        gd.Camera2d `gd:"onready=Camera"`,
}
```

## 2. Move it to your own square each frame

`player_mine` is this window's own square, so the same lines do the right
thing in every window.

**In `scripts/hello.odin`**

```odin
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)

    // Each window keeps its own camera on its own square. Nothing is sent:
    // where a player looks is that window's business.
    gd.node2d_set_position(self.camera, {player.x, player.y})
}
```

The last brace closes `hello_net_process`.

## Other things a camera can follow

| Follow | Use |
| --- | --- |
| This window's own square | `player_mine(&self.boot)` (this page) |
| A watcher's view of some player | `player_owned_by(&self.boot, seat)` for a seat the watcher picks |
| The whole group | the average of `player_all(&self.boot)` positions |

## Check it

Build and [run two windows](core.md#run-two-windows). Walk in each window:
its own square stays in the middle of that window while the floor moves.

## Pitfalls

- **Do not make the camera a child of the player's scene.** Every square in
  every window would bring a camera, and the last one to appear would win.
  Keep one camera per window and move it.
- **The lobby, chat and scoreboard do not move.** They are on their own
  layer, so a moving camera leaves them in place. Put your own interface
  nodes on a CanvasLayer for the same reason.
- **Follow the displayed position.** `player.x` and `player.y` are what the
  node shows; for another player's square they are already the smoothed
  values, so a camera that follows them is smooth too.

## Related

- Screen shake and other camera effects: [`kit/fx`](../../kit/fx.md).
