# godot:launch — launch roles, launch settings and the Session group

`godot:launch` holds what Kit and Replay games share about starting an
instance: the five launch roles and their words, the lookup of a launch
setting, and the rows of the Inspector's **Session** group that both
frameworks show (Role, Port, Address). The lobby that the roles open is
[godot:ui](ui.md).

```odin
import "godot:launch"
```

## Launch roles

A launch role says what an instance does when it starts, before anyone
presses a lobby button:

| Word | `launch.Role` | Kit (`kboot`) | Replay (`rgd.Session_Role`) |
| --- | --- | --- | --- |
| unset | `.Lobby` | wait for the lobby's buttons | the game shows its lobby; a game with none plays Solo |
| `solo` | `.Solo` | play alone with no network | `.Solo` |
| `host` | `.Host` | host, as the Host button does | `.Host` |
| `join` | `.Join` | join, as the Join button does | `.Client` |
| `watch` | `.Watch` | take a spectator seat | `.Observer` |
| `serve` | `.Serve` | run a dedicated authority | `.Server` |

```odin
launch.role_parse :: proc(text: string) -> (role: Role, ok: bool) // "" reads as .Lobby
launch.role :: proc(env: string) -> Role                          // the `role` setting; an unknown word warns and reads as .Lobby
launch.ROLE_WORDS                                                 // [Role]string
rgd.session_role :: proc(role: launch.Role) -> (rgd.Session_Role, bool) // .Lobby has none
```

## Launch settings

A launch setting is a value chosen when an instance starts, such as its role,
port or player name. With the prefix `env = "MY"`, the setting `port` is read
from the first of:

1. the environment variable `MY_PORT`;
2. the command-line argument `--port=4243` or `--port 4243` (arguments after
   Godot's `--` first);
3. in a web build, `?port=` in the page URL.

```odin
launch.setting :: proc(env: string, name: string, fallback := "", env_key := "") -> string
launch.setting_int :: proc(env: string, name: string, fallback: int, env_key := "") -> int
launch.source :: proc(env: string, name: string, env_key := "") -> string // "MY_PORT or --port", for messages
```

`setting` returns `fallback` when the setting is unset, and always when `env`
and `env_key` are both empty: a game without a prefix reads no launch
settings. `setting_int` returns `fallback` when the setting is unset, and also
when it is not an integer, after a warning that names the value and where it
came from. Kit's `boot_setting`, Kit's `Options.env` and the Replay shell's
`Config.env` all read settings this way; see
[Kit's launch settings](../kit/boot.md#launch-settings) and the
[Replay shell's](https://github.com/wlitwin/odin_godot/blob/main/replay/godot/shell/README.md#launch-settings).

## The Session group

`launch.Settings` holds the three rows every framework shows at the top of the
Inspector's **Session** group:

```odin
Settings :: struct {
    role:    Role `gd:"export,group=Session"`,
    port:    int `gd:"export,range=0:65535"`,
    address: gd.String `gd:"export"`,
}
```

Each framework's own settings struct embeds it first with `using`, and a game
script declares one field of that struct. The scene stores the rows under the
same property names in both frameworks: `session_role`, `session_port`,
`session_address`. Zero means unset on every row: Lobby, port 0, an empty
address.

**Kit.** `kboot.Settings` adds Title, Status, Legend, Min Players, Relay,
Profile, Tick Rate, Max FPS, Keep V-Sync and the Scenes slots. A Kit script
names the field `session`, so the property names follow from it:

```odin
My_Game :: struct {
    owner:   gd.Node2d,
    boot:    kboot.Boot,
    ses:     ksess.Session,
    comms:   kcomms.Comms,
    session: kboot.Settings, // session_role, session_port, session_title, ...
}
```

The generated attach merges the group with `kboot.settings_merge`; see
[Session settings in the Inspector](../kit/boot.md#session-settings-in-the-inspector).

**Replay.** `rgd.Settings` holds the shared rows. A Replay script usually names
its Session `session`, so the settings field takes another name and the
`prefix=session` tag gives its properties Kit's names (see
[nested exports](../authoring-guide.md#nested-exports)):

```odin
My_Game :: struct {
    owner:    gd.Node2d,
    settings: rgd.Settings `gd:"prefix=session"`, // session_role, session_port, session_address
    session:  Session,
}

// _ready
options, problem := rgd.settings_options(&self.settings, "MY")

if problem != "" {
    show_status(fmt.tprintf("Cannot start: %s.", problem))
    return
}

_ = rgd.session_open(&self.session, initial, model, options)
```

`rgd.settings_options(s, env, options = rgd.SESSION_OPTIONS)` returns
`options` with the role, port and address merged in the order Kit uses. Each
value comes from the first of:

1. the launch setting of the same name (`MY_ROLE` or `--role`, `MY_PORT` or
   `--port`, `MY_ADDRESS` or `--address`);
2. `options`, when that field differs from `rgd.SESSION_OPTIONS` (a value the
   code set);
3. the scene's row, when it is set;
4. `rgd.SESSION_OPTIONS`: the Solo role, its port and `127.0.0.1`.

A bad value gives one message that names it and where it came from, such as
`port "70000" is not a number from 1 to 65535 (MY_PORT or --port)` or
`role "client" is not solo, host, join, watch or serve (MY_ROLE or --role)`;
the options must not be opened then. `rgd.settings_role(s, env, code)` reads
the launch role alone, with `.Lobby` meaning "show the lobby", for a game
with a lobby. The Replay starter (`build/template/replay`) and the session
shell's `shellgd.open(..., settings = &self.settings)` use both.

A game that cannot play every role refuses the others by name rather than
playing a different one. The Replay examples without a lobby (`replay_hello`'s
Network scene, `replay_duel`, `replay_box3d` and `replay_box3d_authoring`)
declare the Session group, store Role Host in their scenes so that pressing Play
hosts, and stop with a message such as `a duel plays host, join or watch, not
solo` for a role they lack. The examples with their own lobby
(`replay_cavecrawl`, `replay_scrapyard`, `replay_dockyard`) read the `role`
setting alone with `launch.role` or `rgd.settings_role(nil, env)` and show the
lobby when it is unset.

## What a lobby script imports

A lobby script takes its widgets and views from `godot:ui` and its role words
and settings rows from `godot:launch`; its framework's packages supply only the
session behind them (the Kit session and comms, or the Replay session, comms
and shell). Kit's `examples/cavecrawl/scripts/net.odin`, the cave's lobby and
connection handlers:

```odin
import gd "godot:godot"
import "godot:gdext"
import kboot "godot:kit/boot"
import kcombat "godot:kit/combat"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import netgd "godot:kit/netgd"
import ksave "godot:kit/save"
import ksess "godot:kit/session"
import steamgd "godot:kit/steamgd"
import gui "godot:ui"
import "core:fmt"
import "core:strconv"
```

Replay's `examples/replay_slopball/scripts/ui.odin`:

```odin
import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import co "godot:replay/comms"
import dg "godot:replay/telemetry"
import net "godot:replay/net"
import own "godot:replay/owned"
import game "../shared/pitch"
import debuggd "godot:replay/godot/debug"
import inputgd "godot:replay/godot/input"
import scenegd "godot:replay/godot/scene"
import shellgd "godot:replay/godot/shell"
import rui "godot:replay/godot/ui"
import gui "godot:ui"
```

Neither imports the other framework, and both lobbies are `gui.Lobby`.

Siblings: [ui.md](ui.md) (lobby, chat box, scoreboard) ·
[Kit boot](../kit/boot.md) · [Replay in Godot](../replay/godot.md).
