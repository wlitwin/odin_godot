<!-- howto: notes of examples/hello_net -->
# Start as host, guest, alone, watcher or server

The same build of the game can host, join, play alone, watch or run as a
server. Which one it does is the `role` setting. This page lists the roles and
every other setting a window can be started with. No code changes: the core
already reads them.

Uses [the Kit core](core.md) as it is.

## The roles

| `role` | What the window does | Gets a square | On the roster |
| --- | --- | --- | --- |
| *(none)* | Shows the lobby and waits for **Host** or **Join**. | after Host or Join | after Host or Join |
| `host` | Hosts and plays. | yes | yes, as player 1 |
| `join` | Joins the host at `address` and plays. | yes | yes |
| `solo` | Plays alone with no network. The same game code runs; this window is the host of a session with nobody else in it. | yes | yes |
| `watch` | Joins and watches. It receives the whole game and sends nothing: the host ignores commands and movement from it. It can enter a full room. | no | yes, marked as watching |
| `serve` | Hosts without playing: a server with no window to play in. Players join it like any host. | no | no |

```sh
$GODOT --path . -- --role=host                       # host and play
$GODOT --path . -- --role=join --address=192.168.1.20  # join a host on the network
$GODOT --path . -- --role=solo                       # play alone
$GODOT --path . -- --role=watch                      # watch the game on this machine
$GODOT --headless --path . -- --role=serve           # a server; no window
```

## Every launch setting

| Setting | Meaning | When it is not given |
| --- | --- | --- |
| `role` | See above. | The **Role** row of the Session group, else the lobby. |
| `port` | The port to host on or join. | The **Port** row, else 4242. |
| `address` | The host to join. | The **Address** row, else `127.0.0.1` (this machine). |
| `name` | The player's name. | `player` |
| `token` | Who this player is. The same token later takes the same seat back. | A value kept in the player's user folder. |
| `signaling` | The address of a signaling server, which turns on join codes. | The **Signaling** row, else none. |
| `code` | A join code to join by. | The lobby's code field. |
| `latency`, `jitter`, `loss`, `burst`, `bandwidth` | A simulated bad connection ([test under bad network conditions](network-conditions.md)). | A perfect connection. |

## Where a setting can be written

The first of these that has a value wins.

| Place | Example | Typical use |
| --- | --- | --- |
| An environment variable, with the game's prefix | `HELLO_ROLE=join HELLO_NAME=Grace` | test scripts, servers |
| The command line, after `--` | `-- --role=join --name=Grace` | shortcuts, the editor's run instances |
| The page address, in a browser build | `?role=join&name=Grace` | links to a web game |
| The Session group in the Inspector | **Role**, **Port**, **Address**, **Signaling** | what pressing Play does |

The prefix is the `env` passed to the attach call:

**In `scripts/hello.odin`**

```odin
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }
```

With `env` empty, no launch setting is read at all.

## Two windows from the editor

1. Choose **Debug > Customize Run Instances...**.
2. Check **Enable Multiple Instances** and set the count to 2.
3. Give the first row the launch arguments `-- --role=host` and the second
   `-- --role=join`.
4. Press **Run Project**.

## What your own code must keep in mind

- **Not every seat is a player.** A watcher and a server hold a seat but have
  no square. The core's default start and `kboot.boot_player_seats` already
  skip them. In your own loops over `ksess.session_roster`, skip records with
  `spectator` or `dedicated` set.
- **The host may not be a player.** With `serve`, `self.ses.is_host` is true
  on a machine with no square and nobody at the keyboard. Code that says "the
  host's player" is wrong there; use `player_mine`, which then finds nothing.
- **Solo runs your host code.** In `solo`, the window is its own host: the
  host step, commands and spawns all run, with nobody to send to. Nothing
  needs a separate single-player path.
- **A server cannot hand the game over.** When a `serve` process ends, the
  game ends ([when the host leaves](host-leaves.md)).

## Reading a setting of your own

A game reads its own settings the same way, for example a level name:

| Call | Reads |
| --- | --- |
| `launch.setting("HELLO", "level", "meadow")` | `HELLO_LEVEL`, else `--level=`, else `?level=`, else `meadow` |
| `launch.setting_int("HELLO", "rounds", 3)` | the same, as a number |

Import `godot:launch` for these.

## Related

- All of this in full: [launch settings](../../kit/boot.md#launch-settings)
  and [`godot:launch`](../../libraries/launch.md).
- The Session group's rows:
  [session settings in the Inspector](../../kit/boot.md#session-settings-in-the-inspector).
- Join codes and a signaling server: [`kit/netgd`](../../kit/netgd.md).
