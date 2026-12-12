# A small Replay game with a Box3D world

Two balls, one for each player, and a crate on a floor. The arrow keys roll
your ball, Space jumps, and whatever falls off the floor is put back. Every
window steps the same Box3D world; a window runs ahead on its own keys and is
corrected when the host disagrees.

[The Replay physics core](../../docs/howto/replay/core-physics.md) lists this
project in full and explains it.

## Run it

Inside `nix develop`, from the repository root:

```sh
bash examples/replay_box3d_hello/play.sh
```

The script copies the Box3D authoring addon into the project, builds the
Box3D library the first time, builds the game and starts it as a host. Once
that window is open, a second player joins from another terminal:

```sh
"$GODOT" --path examples/replay_box3d_hello -- --role=join
```

`play.sh --editor` opens the project in the editor. `-- --role=solo` plays
alone. The launch settings carry the prefix `HELLO_PHYSICS`
(`HELLO_PHYSICS_ROLE`, `HELLO_PHYSICS_PORT`, `HELLO_PHYSICS_ADDRESS`,
`HELLO_PHYSICS_LATENCY` and the other link settings).

## The files

| File | What it holds |
| --- | --- |
| `content/world.tscn` | The physics world: the floor, the balls and the crate, with their shapes and what they look like |
| `shared/game/game.odin` | The rules: what a key does to a body, when a jump is allowed, what happens off the floor |
| `scripts/hello.odin` | The script: opens the session, feeds it the keys, moves each body's node |
| `main.tscn` | The script's node, the world, a camera, a light and the status label |

`tests/howto/replay/core-physics` plays it with two windows as part of the
`howto` check.
