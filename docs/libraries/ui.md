# godot:ui — the lobby, chat box and scoreboard

`godot:ui` builds the lobby, chat box and scoreboard that Kit and Replay games
share. It uses the stock Godot theme and requires no scene assets; theme the
returned nodes or supply your own scenes through
[scene adoption](#adopting-your-own-scenes).

The widgets draw plain values the caller supplies, a [view](#views): a
`Roster` of players and score cells, and a slice of `Chat_Line`s. The package
imports no session, chat or transport code, so the same lobby serves a Kit
game, which gets its views from [kit/boot](../kit/boot.md), and a
[Replay game](#replay-games), which gets them from `replay/godot/ui`. The
launch roles and the Inspector's Session group the lobby starts from are in
[godot:launch](launch.md). Kit's HUD widgets (prompt, inventory, hp, abilities
and the netgraph) are in [kit/hud](../kit/hud.md).

```odin
import gui "godot:ui"
```

The package is `godot:ui`; games import it as `gui`, since `ui` is the usual
name of the field that holds a lobby (`Boot.ui`), and a field cannot share its
name with a package its type comes from.

<a id="mental-model"></a>

## Widget creation, refresh, and ownership

Call `*_make` with a parent node to build controls and receive their handles.
The game connects buttons and input, then calls `*_refresh` when displayed
state changes. Boot refreshes a Kit game's lobby, chat, and scoreboard on
session and chat events; a Replay game refreshes from its frame.
`*_destroy` releases tracking arrays only. The scene owns the nodes and frees
them with their parent.

Refresh procedures reuse row Labels and hide unused rows rather than rebuilding
them on each update.

The public API accepts `string`, so callers can pass `fmt.tprintf` results
without converting to `cstring`. Widget implementations perform the engine
string conversion.

## API by task

**Lobby** provides a title, status line, live roster, and three buttons, plus
optional Name, Solo, Watch and Leave controls in an authored scene:

```odin
lobby_make :: proc(parent: gd.Node, title: string) -> Lobby
lobby_destroy :: proc(l: ^Lobby)
lobby_set_status :: proc(l: ^Lobby, text: string)
lobby_show_menu :: proc(l: ^Lobby, menu: bool, start: bool)
lobby_show_code :: proc(l: ^Lobby, show: bool)   // reveal the join-code field
lobby_code :: proc(l: ^Lobby) -> string          // entered code, trimmed, case kept; temporary allocation
lobby_name :: proc(l: ^Lobby) -> string          // entered display name, trimmed; temporary allocation
lobby_refresh :: proc(l: ^Lobby, roster: Roster)
```

Connect handlers to `Lobby`'s `host_btn`, `join_btn`, and `start_btn`, each a
`gd.Button`. `start_btn` is initially hidden; the game shows it through
`lobby_show_menu` when its start conditions are met. The roster's `can_start`
is the adapter's answer to that question. An authored lobby may also bind
`name_edit` (a LineEdit), `solo_btn`, `watch_btn` and `leave_btn`; each is nil
when the scene binds none. `lobby_show_menu` shows Name, Solo and Watch with
the menu and Leave whenever the menu is hidden; the game connects them.

`lobby_refresh` paints one row per `Roster_Row`, in the roster's order. It
crowns the leader, marks the local player with `(you)`, departed players with
`(away)` and spectators with `(watching)`, and shows the measured ping, or
`host` on the authority's own seat. A row whose `ready` is `.Waiting` or
`.Ready` gets a hollow or filled ready lamp. Games with join codes call
`lobby_show_code` in `ready()` to reveal the code field above Join. The Join
handler reads `lobby_code`; `""` selects address-based joining.
`lobby_code` keeps the case the player typed, so case-sensitive Replay party
invites survive; Kit's `boot_code` uppercases it, since its signaling server mints
uppercase codes.

**Chat box** provides a bounded scrollback of chat log lines plus a `Line_Edit`
(`CHAT_SHOW :: 8` rows painted; the log keeps more):

```odin
chat_make :: proc(parent: gd.Node) -> Chat
chat_destroy :: proc(ch: ^Chat)
chat_show :: proc(ch: ^Chat, visible: bool)
chat_clear_input :: proc(ch: ^Chat)
chat_refresh :: proc(ch: ^Chat, lines: []Chat_Line)  // nil clears the box
chat_submit :: proc(ch: ^Chat, text: gd.String) -> string
chat_sent :: proc(ch: ^Chat)
chat_typing :: proc(ch: ^Chat) -> bool
chat_keys :: proc(ch: ^Chat, talk := "", cancel := "", allowed := true) -> (typing: bool)
```

Chat displays speech as `name: text` and system lines as `* text`. Connect
`chat.input`'s `text_submitted` signal to a handler that calls `chat_submit`
and sends the line it returns (`""` when blank) through the game's chat
channel; `kboot.boot_chat` does both for Kit games. `chat_submit` resets the
box through `chat_sent`, which a handler that receives an Odin string calls
after sending: it clears the input and releases focus so movement keys such
as WASD return to gameplay.

**Scoreboard** displays the roster's columns. For a Kit game those are the
session stat columns the game registered, including measured ping,
damage/kills/deaths recorded through [kit/combat](../kit/combat.md), and
game-specific counters; a Replay game names its own. The widget draws the
cells without declaring them:

```odin
score_make :: proc(parent: gd.Node) -> Score
score_destroy :: proc(sb: ^Score)
score_show :: proc(sb: ^Score, visible: bool)          // show while Tab is held
score_hide :: proc(sb: ^Score, name: string)           // hide a column by name
score_refresh :: proc(sb: ^Score, roster: Roster)
score_keys :: proc(sb: ^Score, board: string, allowed := true) -> (opened: bool)
```

Departed players remain listed with their accumulated stats; spectators have
no row. Some registered columns carry game state that should stay off the
scoreboard, such as Scrapyard's look/iron loadout choices or a ready-up lobby's
ready bit. Call `score_hide` once after declaring those columns. Unknown names
are ignored.

## Keys

Two procedures give a game Enter-to-chat and Tab-for-scores. Call them once
per frame with the names of the game's input actions; `""` skips a key:

```odin
typing := gui.chat_keys(&self.chat, "my_talk", "ui_cancel", allowed = running)

if gui.score_keys(&self.score, "my_scores", allowed = running && !typing) {
    gui.score_refresh(&self.score, my_roster(self)) // the board just appeared
}
```

`chat_keys` shows the chat box and puts the keyboard in it when `talk` is
pressed and `allowed` is true, and gives the keyboard back on `cancel`. The
Enter that sent a line does not open the box again when Enter is also the
talk key: `chat_submit` and `chat_sent` set the box's `sent` flag, and
`chat_keys` clears it at the end of the frame. It returns whether the chat
box has the keyboard this frame, so the game ignores its gameplay keys then.
`score_keys` shows the scoreboard while `board` is held and returns true on
the frame it appears. Kit's `kboot.boot_keys_frame` calls both for Boot's
widgets and repaints the scoreboard; the Replay shell's `shellgd.keys` does the
same for a Replay game.

<a id="views"></a>

## Views

**Views** are the plain values these three widgets draw. Their strings only
need to live for the refresh call; the adapters allocate them from the temp
allocator:

```odin
Ready :: enum u8 {Unknown, Waiting, Ready}  // the ready lamp; Unknown draws none

Roster_Row :: struct {
    id:       int,      // the framework's player id or seat; the widgets ignore it
    name:     string,
    leader:   bool,     // starts the game; wears the crown
    host:     bool,     // runs the authority; reads "host" where a ping would be
    local:    bool,     // "(you)"
    present:  bool,     // false reads "(away)"
    watching: bool,     // a spectator: listed in the lobby, not on the scoreboard
    ready:    Ready,
    ping_ms:  i64,      // 0 = not measured
    cells:    []string, // one scoreboard cell per Roster.columns entry
}

Roster :: struct {
    rows:      []Roster_Row,
    columns:   []string,
    can_start: bool,    // the local player may start the game now
}

Chat_Line :: struct {
    name:   string,     // the speaker as displayed
    text:   string,
    system: bool,       // drawn as "* text"
}
```

### Kit games

A Kit game rarely builds one. Boot repaints its widgets from the session and
comms through these [kit/boot](../kit/boot.md) procedures, which games can
also call:

```odin
kboot.session_roster_view :: proc(s: ^ksess.Session, min_players := 2, ready: ksess.Ready_Proc = nil, allocator := context.temp_allocator) -> gui.Roster
kboot.comms_chat_view :: proc(c: ^kcomms.Comms, allocator := context.temp_allocator) -> []gui.Chat_Line
kboot.session_ping_ms :: proc(s: ^ksess.Session) -> f64
kboot.boot_lobby_refresh :: proc(b: ^Boot, ready: ksess.Ready_Proc = nil)
kboot.boot_score_refresh :: proc(b: ^Boot)
kboot.boot_chat_refresh :: proc(b: ^Boot)
```

`session_roster_view` lists every seat but a dedicated server's in
`Player_Id` join order, crowns the seat holding the authority's transport
seat, reads ping and the stat columns from the stat registry, and sets
`can_start` when the host holds at least `min_players` present players. Pass
the game's ready bit as `ready` (see `ksess.ready_tally`) for ready lamps;
`can_start` then follows `ksess.ready_can_start`:

```odin
kboot.boot_lobby_refresh(&self.boot, my_ready)
gui.lobby_show_menu(&self.boot.ui, false, kboot.session_roster_view(&self.ses, 2, my_ready).can_start)
```

Call `boot_score_refresh` before showing the scoreboard outside
`boot_keys_frame`, which refreshes it itself.

<a id="replay-games"></a>

### Replay games

`rui "godot:replay/godot/ui"` fills the same views from Replay state and
imports nothing from Kit's session, chat or transport packages:

```odin
rui.Seating :: struct {
    names:   []lobby.Name, // seat s is names[s]
    present: r.Seats,   // connected now
    listed:  r.Seats,   // departed seats that keep their row
    ready:    r.Seats,  // drawn as lamps when `ready_up` is set
    ready_up: bool,
    leader:  r.Seat,    // r.NO_SEAT = none
}
rui.lobby_seating :: proc(l: ^lobby.Lobby($N)) -> rui.Seating
rui.lobby_can_start :: proc(l: ^lobby.Lobby($N), seat: r.Seat) -> bool
rui.roster :: proc(seating: rui.Seating, local: r.Seat, host: r.Seat = r.NO_SEAT, pings: ^telemetry.Diagnostics = nil, allocator := context.temp_allocator) -> gui.Roster
rui.session_roster :: proc(s: ^rgd.Session($S, $C, $A, $E, $N), seating: rui.Seating, pings: ^telemetry.Diagnostics = nil, allocator := context.temp_allocator) -> gui.Roster
rui.chat_lines :: proc(c: ^comms.Comms, unnamed := "Observer", allocator := context.temp_allocator) -> []gui.Chat_Line
```

Seats are `r.Seat` values counted from 0 ([Replay seats](../replay/architecture.md#seats)).
A game whose World holds a `replay/lobby` value passes `lobby_seating` and puts
`lobby_can_start` into `can_start`; one with its own seat table builds a
`Seating` from it. `session_roster` reads the local seat from the session and
marks it `host` on the authority; `pings` adds the telemetry round trip. Roster
row ids count seats from 1. Columns, cells and `can_start` remain the game's.
`chat_lines` names a named observer's speech `Name (observer)`.

Replay has no roster events, so a Replay game refreshes from its frame. The
[session shell](https://github.com/wlitwin/odin_godot/blob/main/replay/godot/shell/README.md)
(`replay/godot/shell`) is the stock lobby around a Replay run: it adopts the
game's lobby, chat and scoreboard scenes, runs the keys (`shellgd.keys`),
sends chat through the game's comms (`shellgd.chat_say`, `shellgd.chat_frame`)
and shows the lobby rows that fit the moment. Replay Slopball, Slopball 3D,
Claimball, Speedball and Quickdraw use it; their `ui/` scenes bind Name, Solo,
Host, Join, Watch and Start and keep the game's own address, save and party
controls beside them.

## Adopting your own scenes

Choose **Project → Tools → Create Lobby UI Scenes**. The command creates
editable `res://ui/lobby.tscn`, `chat.tscn` and `scoreboard.tscn`, preserving
existing files. The SDK also includes these scenes under `ui/templates/`.

Each scene has one `OdinUIBindings` child of its Control root. Select
**Bindings** to assign its controls in the Inspector. The pickers filter by
required type, and the node's configuration warning identifies missing,
ambiguous, incorrectly typed or out-of-scene references. Warnings update after
renames, Undo and changes to **Access as Unique Name**. Your root can keep its
own script and its own layout.

The templates use scene-unique references such as `%Host`. Keep one matching
scene-owned name for each such reference. If decorative controls share a name,
choose an explicit path instead, such as `../Column/Host`; paths are relative
to the Bindings node. Nesting ordinary controls is supported. Keep Bindings a
direct child of the widget scene root, including inherited widget scenes.

| Widget | Required bindings | Optional bindings |
| --- | --- | --- |
| Lobby | Title and Status: Label; Players: Control; Host, Join and Start: Button | Code and Name: LineEdit; Solo, Watch and Leave: Button |
| Chat | Lines: Control; Input: LineEdit | — |
| Scoreboard | Grid: GridContainer | — |

An empty optional reference is valid. An assigned one must resolve to its
class. Different roles must use different controls. A compatible widget root
can fill a role too: a GridContainer scoreboard root can bind Grid to `..`.

Players and Lines are list bindings. A container receives one Label per row.
A Label or RichTextLabel receives the rows as lines of plain text instead: a
RichTextLabel Lines gets the whole chat log so it can scroll, with BBCode
turned off at adoption so typed markup stays literal; any other target shows
the last `CHAT_SHOW` lines.

A Kit game assigns the PackedScenes to the Session group's **Scenes** slots, or
passes them through Boot's `Options.lobby_scene`, `chat_scene` and
`score_scene`; see [boot.md](../kit/boot.md). Keep the startup guard:

```odin
if !my_game_net_attach(self, options) {
    return
}
```

Boot validates **all** custom widgets while detached, including scenes that
are not open in the editor. A failure reports the scene and binding, frees the
candidates, leaves UI/comms/transport unpublished and disables processing on
the game node. Correct the scene and Play again. This is refusal before
gameplay; editor warnings do not cancel Godot's F5/F6 launch itself. A Replay
game passes its exported scenes to `shellgd.open`, which refuses the same way.

Custom shells can adopt one widget and handle its owning diagnostic directly:

```odin
lobby, report := gui.lobby_adopt(parent, scene, "My Game")
if report.count > 0 {
    gui.report_binding_error(&report)
    return
}
```

`chat_adopt` and `score_adopt` return the same `(widget, Binding_Report)` pair.
Each validates before attaching nodes. The Replay scrapyard example adopts only
the chat box this way, beside its own lobby and tally, and drives it with
`chat_keys`, `chat_refresh(rui.chat_lines(...))` and `chat_sent`
(`examples/replay_scrapyard/scripts/social.odin`). `prepare_scenes`, `attach_scenes` and
`prepared_destroy` expose the same staged operation for custom multi-widget
owners; Boot and the Replay shell handle that lifetime for ordinary games.

Authored scenes control layout. The widgets create roster/scrollback rows and
score cells, which inherit the scene theme. After successful attach, use each
widget's `root` to connect game-specific controls.

## Worked example (cavecrawl)

```odin
self.ui = gui.lobby_make(self.owner, "C A V E C R A W L")
gui.lobby_set_status(&self.ui, "Host a cave, or join one at localhost")
gd.connect_to(self.ui.host_btn, "pressed", self.owner, "on_host")
gd.connect_to(self.ui.join_btn, "pressed", self.owner, "on_join")
gd.connect_to(self.ui.start_btn, "pressed", self.owner, "on_start")

self.chat = gui.chat_make(self.owner)
gui.chat_show(&self.chat, false)   // hide chat before connecting its input handler
gd.connect_to(self.chat.input, "text_submitted", self.owner, "on_chat")
```

<a id="gotchas"></a>

## Layout and lifecycle constraints

- **Look up the host id.** `kboot.session_roster_view` crowns
  `session_host(s)`. A resumed host keeps its old id (see
  [save.md](../kit/save.md)), so do not hardcode player id 1 as the host.
- **Refresh lists on events.** Boot refreshes the lobby on roster changes, the
  chat box on `Ev_Line`, and the scoreboard on `Ev_Stats_Updated`; a Kit game
  that shows a widget between those events calls `boot_score_refresh` and the
  like first.
- **Release tracking arrays separately from nodes.** `*_destroy` frees the
  Odin arrays used by `lobby`/`chat`/`score` to reuse rows stored in a
  `[dynamic]`. The scene owns their nodes. [`kboot.boot_detach`](../kit/boot.md)
  destroys those arrays before queuing their container subtree for deletion,
  and `shellgd.close` does the same for a Replay game. Freeing only the game
  node releases the nodes but leaks tracking arrays until process exit.
- Position widgets after creation; their initial position is the anchor origin.
- `overlay_attach(layer, node)` adds a full-rect screen overlay (a fade, a
  vignette, a flash) that ignores the mouse and starts transparent; parent it
  on a layer between the playfield and the widgets, such as Kit's
  `Boot.fx_layer`.

Siblings: [launch.md](launch.md) (roles, launch settings, the Session group) ·
[kit/hud](../kit/hud.md) (prompt, inventory, hp, abilities, netgraph) ·
[comms.md](../kit/comms.md) (Kit's chat log) · [session.md](../kit/session.md)
(roster, stats).
