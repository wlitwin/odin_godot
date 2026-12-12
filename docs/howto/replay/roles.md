<!-- howto: notes of build/template/replay -->
# Start as host, guest, alone, watcher or server

The Replay starter reads its role and connection settings when it starts.
This page lists them. No code changes: the starter already reads them.

Uses [the Replay core](core.md) as it is.

## The roles

| `role` | What the window does |
| --- | --- |
| `solo` (the starter's setting) | Plays alone, with no network. The same rules run. |
| `host` | Plays and accepts other players. |
| `join` | Connects to a host and plays. |
| `watch` | Connects and watches; it has no player. |
| `serve` | Runs the game with no local player, as a server. |

```sh
"$GODOT" --path . -- --role=host
"$GODOT" --path . -- --role=join --address=192.168.1.20
"$GODOT" --path . -- --role=watch
"$GODOT" --headless --path . -- --role=serve
```

## The settings

| Setting | Meaning | When it is not given |
| --- | --- | --- |
| `role` | See above. | The **Role** row of the Session group; the starter saves Solo. |
| `port` | The port to host on or connect to. | The **Port** row; the starter saves 49480. |
| `address` | The host to connect to. | The **Address** row; the starter saves `127.0.0.1`. |
| `latency` | Milliseconds added to everything this window receives. | none |
| `jitter` | Milliseconds of further random delay. | none |
| `loss` | Percent of packets that never arrive, decimals allowed. | none |
| `duplicate` | Percent of packets that arrive twice, decimals allowed. | none |

## Where a setting can be written

The first of these that has a value wins.

| Place | Example |
| --- | --- |
| An environment variable with the starter's prefix | `REPLAY_STARTER_ROLE=join REPLAY_STARTER_PORT=49481` |
| The command line, after `--` | `-- --role=join --port=49481` |
| The page address, in a browser build | `?role=join` |
| The Session group of the root node, in the Inspector | **Role**, **Port**, **Address** |

The prefix is the second argument of the call that reads the settings:

**In `scripts/starter.odin`**

```odin
    options, problem := rgd.settings_options(&self.settings, "REPLAY_STARTER")
```

A second call, a few lines further down, reads the four link settings with
the same prefix:

**In `scripts/starter.odin`**

```odin
    options = rgd.settings_link(options, "REPLAY_STARTER")
```

An unknown role or a port that is not a number stops the starter before it
opens a session, and the status label says which value was refused.

## Two windows from the editor

1. Choose **Debug > Customize Run Instances...**.
2. Check **Enable Multiple Instances** and set the count to 2.
3. Give the first row the launch arguments `-- --role=host` and the second
   `-- --role=join`.
4. Press **Run Project**.

## Try a bad connection

```sh
"$GODOT" --path . -- --role=host --latency=60 &
"$GODOT" --path . -- --role=join --latency=60 --jitter=20 --loss=2
```

What to look for: your own player still moves at once, the other player is
smooth, and a coin both players ask for ends in exactly one bag. For a moment
the slower window may show the coin in its own bag and then lose it; that is
a correction, and the rules need no code for it.

## Things to know

- **Every window needs the same build.** A session refuses a player whose
  rules or World differ.
- **These are direct connections.** `address` is a machine you can reach.
  Playing over the Internet needs a way for players to find and reach each
  other; see [networking](../../replay/networking.md).
- **A seat that was left stays empty.** See [when a player leaves](leaves.md).

## Related

- The same settings and units in a Kit game:
  [`godot:launch`](../../libraries/launch.md#settings-with-one-meaning-in-both-frameworks).
- The starter's settings in full:
  [Connect a Godot session](../../replay/godot.md#run-two-roles).
