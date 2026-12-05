# Replay session shell

The session shell is the lobby around a Replay game's Session or Room. It
adopts the game's lobby, chat and scoreboard scenes (the stock widgets of
[`godot:ui`](../../../docs/libraries/ui.md) that Kit games use too), reads the
game's launch settings, keeps the player profile, runs invite parties, keeps
the browser save slot, and drives the lobby controls that present them. The
game keeps its World, its Session and Room, its roster, the rules for who may
start, and every gameplay decision. Replay Slopball, Slopball 3D, Claimball,
Speedball and Quickdraw use it.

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
    env            = "RSL",              // launch-setting prefix
    name           = "slopball",         // storage name
    title          = "S L O P B A L L",  // the lobby's title
    content        = game.CONTENT,
    port           = 49570,              // default gameplay port
    player         = "Kicker",           // display name before the player picks one
    slot           = "pitch",            // default browser save slot
    chat_key       = "chat",             // Enter opens chat (bound when the Input Map lacks it)
    score_key      = "scores",           // Tab shows the scoreboard while held
    observer_names = true,               // observers speak under their display names
}
```

Add a `shell: Shell` field, the three scene slots and the Session group to the
game's script, and call the shell at four points:

```odin
My_Game :: struct {
    owner:       gd.Node2d,
    lobby_scene: gd.Packed_Scene `gd:"export"`,
    chat_scene:  gd.Packed_Scene `gd:"export"`,
    score_scene: gd.Packed_Scene `gd:"export"`,
    settings:    rgd.Settings `gd:"prefix=session"`, // session_role, session_port, session_address
    shell:       Shell,
    // ...
}

// _ready:
shellgd.open(
    &self.shell,
    SHELL,
    game.model(),
    self.owner,
    self.status,
    {self.lobby_scene, self.chat_scene, self.score_scene},
    persist = self.bot == "",
    settings = &self.settings,
)

// _process; the game opens a run for each Launch:
if run, ok := shellgd.frame(&self.shell, self.session, self.ready); ok {
    connect(self, run)
}

// after the game updates its own lobby controls each frame:
shellgd.status(&self.shell, self.session, &self.room, self.ready, playing)

// _exit_tree, after closing the Room or Session:
shellgd.close(&self.shell)
```

`self.ready` is the game's own "a run is open" flag and `playing` whether the
match has started, which hides the lobby. Keep the Shell at a stable address,
as a field of the script, and do not copy it once open. The widgets are
`self.shell.lobby`, `self.shell.chat` and `self.shell.score`; the game paints
the roster into them with `gui.lobby_refresh` and `gui.score_refresh`
(`rui.session_roster` builds it) and shows Start with `gui.lobby_show_menu`.

## Open a run

A `Launch` names the role, whether the player chose it in the lobby
(`manual`), whether it resumes a save (`resume`), and whether a party granted
it (`party`). The examples name it `run`, which leaves `launch` to the
`godot:launch` package. The game's connect procedure:

1. returns unless `shellgd.launch_allowed(&shell, run)`, which also explains
   an unready profile or a direct browser multiplayer launch in the notice;
2. copies `rgd.SESSION_OPTIONS`, sets `role = run.role`, gets the identity
   from `shellgd.profile_connect(&shell, name)`, which also stores the name,
   and passes the options through `shellgd.launch_options(&shell, options)`,
   which adds the simulated link and the WebRTC signaling server from the
   launch settings below;
3. for `run.party`, opens its Room with `shellgd.room_options(&shell,
   options)`, which replaces the token with the party grant's and takes the
   epoch from the room.

`open` connects the lobby's Solo, Host, Join and Watch buttons to the owner's
`on_entry` method with the button's `Entry` as argument. The handler calls
`shellgd.enter`:

```odin
@(gd_method)
my_game_on_entry :: proc(self: ^My_Game, which: gd.Int) {
    if run, ok := shellgd.enter(&self.shell, shellgd.Entry(which), self.ready); ok {
        connect(self, run)
    }
}
```

Without a party service `enter` returns a direct Launch for the button's role.
With one, Host creates a party and Join and Watch join one with the pasted
invite; the granted run arrives later from `frame`. Solo always returns a
direct solo Launch.

The launch role is the `role` setting, else `open`'s `role`, else the Session
group's **Role** (`rgd.settings_role`); Lobby shows the lobby. A launch role
waits until the profile has loaded and, for `resume=1` on web, until the save
slot has been read; `frame` returns it then.

## Chat, scores and keys

```odin
// _process, before gameplay reads its keys:
captured := shellgd.keys(&self.shell, &self.comms, self.ready)

// the chat box's text_submitted (open connects it to `on_chat`):
@(gd_method)
my_game_on_chat :: proc(self: ^My_Game, text: string) {
    shellgd.chat_say(&self.shell, &self.comms, text)
}

// each frame of a run, after rgd.session_comms_frame:
shellgd.chat_frame(&self.shell, &self.comms, self.ready)
```

`keys` runs Enter-to-chat, Escape and the held scoreboard on `Config.chat_key`
and `Config.score_key` through the widgets' own keys (`gui.chat_keys`,
`gui.score_keys`), and returns whether the keyboard belongs to a text field
this frame. `chat_say` sends the line through the game's comms, resets the
box, and explains a refusal in the chat notice; with `observer_names`, an
observer waits until the room accepts the name it speaks under. `chat_frame`
repaints the box from the comms history, reports failed sends, and shows the
box once it has lines.

## Saves

`shellgd.save(&shell, session, &room)` saves the runs the shell owns: a party
Room publishes its checkpoint, and a solo run on web writes the browser slot.
The game handles native file saves itself, reading the path from
`shellgd.save_path(&shell)` and recording the result in `shell.saved_tick` and
`shell.saved_hash`, where the shell records its own completed saves. To resume
on web, `shellgd.saved_checkpoint(&shell, role)` returns the slot's checkpoint.
`shellgd.leave(&shell)` refuses to leave while a browser save is writing; it
otherwise clears the save record and empties and hides the chat box and
scoreboard, and the game then closes its Room or Session.

## Scene contract

`open` adopts the three scenes under the owner's `UI` CanvasLayer, below the
game's own controls there, and reports every invalid binding, missing path or
mistyped control together. The lobby scene binds Title, Status (the lobby
notice), Players, Host, Join and Start, and the optional Name, Solo and Watch;
the shell requires those three. The chat scene binds Lines and Input, the
scoreboard Grid. With the lobby scene's root named `Lobby` and the others
`Chat` and `Scoreboard`, the remaining controls are found at these paths. The
game may use the same controls for its own logic.

| Path | Type | Shell use |
| --- | --- | --- |
| `UI/Lobby/Column/Name` | Container | The Name row, shown before a run |
| `UI/Lobby/Column/Address`, `…/Address/Value`, `…/Address/Port` | Container, LineEdit, SpinBox | Hidden for parties, on web and during a run; filled from `address` and `port` |
| `UI/Lobby/Column/Buttons` | Container | The entry buttons' row, shown before a run |
| `UI/Lobby/Column/Saved`, `…/Saved/Label`, `…/Saved/Path` | Container, Label, LineEdit | Save file or browser slot name |
| `UI/Lobby/Column/Resume`, `…/Resume/Solo`, `…/Resume/Host` | Container, Button | Resume a saved run |
| `UI/Lobby/Column/Party`, `…/Party/Code` | Container, LineEdit | Party box and invite |
| `UI/Lobby/Column/Party/Choices/Watch`, `Rejoin`, `Copy` | BaseButton | Observer toggle, rejoin or retry recovery, copy invite |
| `UI/Chat/Column/Notice` | Label | Chat and browser profile errors during a run |
| `UI/Save`, `UI/SaveNotice` | Button, Label | Native, party and browser saves |
| `UI/Leave` | Button | Shown during a run; disabled while a browser save writes |
| `UI/CopyInvite` | Button | Copy invite during a party run |
| `UI/Handoff`, `UI/Recovery` | Button, Label | Room host handoff and backup status |

The status label passed to `open` shows the lobby prompt. `open` connects
these to methods the game's script defines:

| Control | Method |
| --- | --- |
| Solo, Host, Join, Watch | `on_entry(which)` |
| Start | `on_start` |
| Leave | `on_leave` |
| Chat input | `on_chat(text)` |
| Save, Resume Solo, Resume Host | `on_save`, `on_resume_solo`, `on_resume_host` |
| Rejoin; Copy and CopyInvite | `on_rejoin_party`; `on_copy_party` |
| Handoff | `handoff` |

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

`status` shows the Name, Address and entry rows before a run and Leave during
one, the native save file and resume rows before a run, and the Save button
to a direct run's authority; it disables the entry and resume buttons during a
run, while the profile loads and while `can_enter` is false. `shellgd.notice`
writes the lobby notice, and `shellgd.focused` reports whether one of the
shell's text fields has focus. `party_probe`, `browser_save_probe` and
`profile_hash` answer test and tool queries; expose them as one-line
`@(gd_method)` procedures when a harness needs them.

## Launch settings

`launch.setting(SHELL.env, "bot")` and `launch.setting_int(SHELL.env, "goals", 3)`
read any setting (see [godot:launch](../../../docs/libraries/launch.md)): with
`env = "RSL"`, the `bot` setting is the `RSL_BOT` environment variable, else
`--bot=…` after `--` on the command line, else `?bot=` in the page URL on web.
`setting_int` returns the fallback when the setting is unset, and also, with a
warning, when it is not an integer.

The shell reads these settings itself:

| Setting | Default | Meaning |
| --- | --- | --- |
| `role` | `open`'s `role`, else the Session group's Role | Launch without the lobby: `solo` (play alone), `host` (play and accept players), `join` (connect as a player), `watch` (connect as a spectator) or `serve` (a dedicated server with no local player). Any other value is explained in the lobby notice and the lobby shows |
| `resume` | `0` | `1` resumes the saved run for the launch role |
| `name` | saved name | Display name for this instance |
| `token` | none | Explicit identity; keeps the profile in memory only |
| `persist` | `1` | `0` keeps the profile in memory only |
| `profile` | `user://replay_<name>_identity` | Native identity file; the display name is stored beside it in `.name` |
| `address`, `port` | `Config.port`, else the Session group, else `127.0.0.1` and `rgd.SESSION_OPTIONS.port` | Direct-session address and port fields |
| `signaling` | none | The signaling server's URL for a direct WebRTC session (`options.rtc.url`, through `launch_options`); Kit's join codes read the same setting |
| `latency`, `jitter` | `0` | Simulated one-way receive delay and extra random delay, in milliseconds (`launch_options`) |
| `loss`, `duplicate` | `0` | Simulated packet loss and duplication, in percent with decimals allowed (`launch_options`); `burst` and `bandwidth`, which Kit reads, are reported in a warning and ignored |
| `save` | `user://<name>.replay` | Native save file |
| `save_slot` | `Config.slot` | Browser save slot |
| `room_service` | none | Party service URL; enables parties |
| `room_local` | `0` | `1` allows the loopback WS development service |
| `room_address` | `127.0.0.1` | Native gameplay address advertised to the party |
| `room_ca` | none | Native PEM certificate trusted for the party service |
| `rooms_db` | `user://<name>_rooms.sqlite3` | Native party credential database |
| `room_relay` | `0` | `1` uses TURN relay credentials from the party service |
| `room_checkpoint_ms` | `0` | Automatic party save interval |
| `coord_port` | `0` | A coordinated test room: the resume buttons stay disabled |
| `<ENV>_ICE_JSON` | none | Native RTC ICE servers, environment variable only |

Browser records use the namespace `replay-<name>` for the identity, display
name and save slots, and `replay-<name>-rooms` for party credentials. Browser
builds read ICE servers from the page's `replayIceConfig`. An ICE configuration
that fails validation stops the party with a notice that names where it came
from and why, such as `The ICE configuration in RSL_ICE_JSON is invalid:
iceServers must be an array of at most 8 server objects.`
(`transportgd.rtc_ice_message`).
