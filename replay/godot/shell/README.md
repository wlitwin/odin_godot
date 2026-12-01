# Replay session shell

The session shell is the lobby around a Replay game's Session or Room. It reads
the game's launch settings, keeps the player profile, runs invite parties,
keeps the browser save slot, and drives the lobby controls that present them.
The game keeps its World, its Session and Room, its own lobby logic, and every
gameplay decision. Replay Slopball, Slopball 3D, Claimball, Speedball and
Quickdraw use it.

```odin
import shellgd "godot:replay/godot/shell"
```

It builds on [Party](../party.md), [browser checkpoints](../browser_checkpoint.md)
and the [storage](../storage/README.md) profile helpers. Native builds also link
the optional SQLite credential store (`godot:replay/godot/provision_sqlite`).

## Configure a game

Declare the shell's fixed facts once, beside the game's Session and Room types:

```odin
Shell :: shellgd.Shell(game.World, game.Control, game.Action, game.Event, game.SEATS)

SHELL :: shellgd.Config {
    env     = "RSL",          // launch-setting prefix
    name    = "slopball",     // storage name
    content = game.CONTENT,
    port    = 49570,          // default gameplay port
    player  = "Kicker",       // display name before the player picks one
    slot    = "pitch",        // default browser save slot
}
```

Add a `shell: Shell` field to the game's script and call the shell at four
points:

```odin
// _ready, after the lobby is in the scene tree:
shellgd.open(&self.shell, SHELL, game.model(), self.owner, self.status, persist = self.bot == "", role = "")

// _process; the game opens a run for each Launch:
if launch, ok := shellgd.frame(&self.shell, self.session, self.ready); ok {
    connect(self, launch)
}

// after the game updates its own lobby controls each frame:
shellgd.status(&self.shell, self.session, &self.room, self.ready)

// _exit_tree, after closing the Room or Session:
shellgd.close(&self.shell)
```

`self.ready` is the game's own "a run is open" flag. Keep the Shell at a stable
address, as a field of the script, and do not copy it once open.

## Open a run

A `Launch` names the role, whether the player chose it in the lobby
(`manual`), whether it resumes a save (`resume`), and whether a party granted
it (`party`). The game's connect procedure:

1. returns unless `shellgd.launch_allowed(&shell, launch)`, which also explains
   an unready profile or a direct browser multiplayer launch in the notice;
2. copies `rgd.SESSION_OPTIONS`, sets `role = launch.role`, and gets the identity
   from `shellgd.profile_connect(&shell, name)`, which also stores the name;
3. for `launch.party`, opens its Room with `shellgd.room_options(&shell,
   options)`, which replaces the token with the party grant's and takes the
   epoch from the room.

The lobby's Solo, Host, Join and Watch handlers call
`shellgd.enter(&shell, .Host, ready)`. Without a party
service it returns a direct Launch for the button's role. With one, Host creates
a party and Join and Watch join one with the pasted invite; the granted run
arrives later from `frame`. Solo always returns a direct solo Launch.

`open`'s `role` is the role to launch when the `role` setting is unset. A
launch role waits until the profile has loaded and, for `resume=1` on web,
until the save slot has been read; `frame` returns it then.

## Saves

`shellgd.save(&shell, session, &room)` saves the runs the shell owns: a party
Room publishes its checkpoint, and a solo run on web writes the browser slot.
The game handles native file saves itself, reading the path from
`shellgd.save_path(&shell)` and recording the result in `shell.saved_tick` and
`shell.saved_hash`, where the shell records its own completed saves. To resume
on web, `shellgd.saved_checkpoint(&shell, role)` returns the slot's checkpoint.
`shellgd.leave(&shell)` refuses to leave while a browser save is writing and
clears the save record otherwise.

## Scene contract

`open` finds these controls under the owner node and reports every missing or
mistyped path together. The game may use the same controls for its own logic.

| Path | Type | Shell use |
| --- | --- | --- |
| `UI/Lobby/Column/Name/Value` | LineEdit | Saved or `name` display name |
| `UI/Lobby/Column/Address`, `…/Address/Value`, `…/Address/Port` | Container, LineEdit, SpinBox | Hidden for parties and on web; filled from `address` and `port` |
| `UI/Lobby/Column/Buttons/Solo`, `Host`, `Join`, `Watch` | Button | Relabelled, disabled or hidden for parties and on web |
| `UI/Lobby/Column/Saved`, `…/Saved/Label`, `…/Saved/Path` | Container, Label, LineEdit | Save file or browser slot name |
| `UI/Lobby/Column/Resume`, `…/Resume/Solo`, `…/Resume/Host` | Container, Button | Browser Resume solo |
| `UI/Lobby/Column/Party`, `…/Party/Code` | Container, LineEdit | Party box and invite |
| `UI/Lobby/Column/Party/Choices/Watch`, `Rejoin`, `Copy` | BaseButton | Observer toggle, rejoin or retry recovery, copy invite |
| `UI/Lobby/Column/Notice` | Label | Lobby notice |
| `UI/Chat/Column/Notice` | Label | Browser profile errors during a run |
| `UI/Save`, `UI/SaveNotice` | Button, Label | Party and browser saves |
| `UI/Leave` | Button | Disabled while a browser save writes |
| `UI/CopyInvite` | Button | Copy invite during a party run |
| `UI/Handoff`, `UI/Recovery` | Button, Label | Room host handoff and backup status |

The status label passed to `open` shows the lobby prompt. `open` connects
Rejoin to `on_rejoin_party`, Copy and CopyInvite to `on_copy_party`, and Handoff
to `handoff` on the owner. Define them on the game's script:

```odin
@(gd_method)
my_game_on_rejoin_party :: proc(self: ^MyGame) {
    shellgd.party_rejoin(&self.shell, &self.room, self.ready)
}

@(gd_method)
my_game_on_copy_party :: proc(self: ^MyGame) {
    shellgd.party_copy(&self.shell)
}

@(gd_method)
my_game_handoff :: proc(self: ^MyGame) -> bool {
    return rgd.room_handoff(&self.room) == .None
}
```

`shellgd.focused` reports whether one of the shell's text fields has focus, so
the game can ignore gameplay keys. `party_probe`, `browser_save_probe` and
`profile_hash` answer test and tool queries; expose them as one-line
`@(gd_method)` procedures when a harness needs them.

## Launch settings

`shellgd.setting(SHELL, "bot")` and `shellgd.setting_int(SHELL, "goals", 3)`
read any setting through `gd.launch_param`: with `env = "RSL"`, the `bot`
setting is the `RSL_BOT` environment variable, else `--bot=…` after `--` on the
command line, else `?bot=` in the page URL on web. `setting_int` returns the
fallback when the setting is unset and -1 when it is not an integer.

The shell reads these settings itself:

| Setting | Default | Meaning |
| --- | --- | --- |
| `role` | `open`'s `role` | Launch without the lobby: `solo` (play alone), `host` (play and accept players), `join` (connect as a player), `watch` (connect as a spectator) or `serve` (a dedicated server with no local player). Any other value is ignored and the lobby shows |
| `resume` | `0` | `1` resumes the saved run for the launch role |
| `name` | saved name | Display name for this instance |
| `token` | none | Explicit identity; keeps the profile in memory only |
| `persist` | `1` | `0` keeps the profile in memory only |
| `profile` | `user://replay_<name>_identity` | Native identity file; the display name is stored beside it in `.name` |
| `address`, `port` | `127.0.0.1`, `Config.port` | Direct-session address and port fields |
| `save` | `user://<name>.replay` | Native save file |
| `save_slot` | `Config.slot` | Browser save slot |
| `room_service` | none | Party service URL; enables parties |
| `room_local` | `0` | `1` allows the loopback WS development service |
| `room_address` | `127.0.0.1` | Native gameplay address advertised to the party |
| `room_ca` | none | Native PEM certificate trusted for the party service |
| `rooms_db` | `user://<name>_rooms.sqlite3` | Native party credential database |
| `room_relay` | `0` | `1` uses relay credentials from the party service |
| `room_checkpoint_ms` | `0` | Automatic party save interval |
| `<ENV>_ICE_JSON` | none | Native RTC ICE servers, environment variable only |

Browser records use the namespace `replay-<name>` for the identity, display
name and save slots, and `replay-<name>-rooms` for party credentials. Browser
builds read ICE servers from the page's `replayIceConfig`.
