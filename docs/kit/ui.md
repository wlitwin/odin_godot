# kit/ui — stock-theme widgets

`kit/ui` builds a lobby, chat box, scoreboard, interaction prompt, inventory
and hotbar, hp bar, and abilities bar from Godot controls. It uses the stock
Godot theme and requires no scene assets. Theme the returned nodes or supply
custom scenes through [scene adoption](#adopting-your-own-scenes).

Widgets draw plain values the caller supplies. The lobby, chat box and
scoreboard draw a [view](#views): a `Roster` of players and score cells, and
a slice of `Chat_Line`s. `kit/ui` imports no session, chat or transport
package, so the same widgets serve Kit games, which get the views from
[kit/boot](boot.md), and [Replay games](#replay-games). They work with either
Kit replication lane; the netgraph displays both coop and simulation
statistics. HUD examples use coop fields such as kit/combat cooldowns. A
simulation game passes its corresponding fields to the same widgets.

```odin
import kui "godot:kit/ui"
```

<a id="mental-model"></a>

## Widget creation, refresh, and ownership

Call `*_make` with a parent node to build controls and receive their handles.
The game connects buttons and input, then calls `*_refresh` when displayed
state changes. Boot refreshes a Kit game's lobby, chat, and scoreboard on
session and chat events; the local HUD refreshes during frames to show live
values. `*_destroy` releases tracking arrays only. The scene owns the nodes
and frees them with their parent.

Refresh procedures reuse row Labels and hide unused rows rather than rebuilding
them on each update.

The public API accepts `string`, so callers can pass `fmt.tprintf` results
without converting to `cstring`. Widget implementations perform the engine
string conversion.

## API by task

**Lobby** provides a title, status line, live roster, and three buttons:

```odin
lobby_make :: proc(parent: gd.Node, title: string) -> Lobby
lobby_destroy :: proc(l: ^Lobby)
lobby_set_status :: proc(l: ^Lobby, text: string)
lobby_show_menu :: proc(l: ^Lobby, menu: bool, start: bool)
lobby_show_code :: proc(l: ^Lobby, show: bool)   // reveal the join-code field
lobby_code :: proc(l: ^Lobby) -> string          // entered code, trimmed and uppercased; temporary allocation
lobby_refresh :: proc(l: ^Lobby, roster: Roster)
```

Connect handlers to `Lobby`'s `host_btn`, `join_btn`, and `start_btn`, each a
`gd.Button`. `start_btn` is initially hidden; the game shows it through
`lobby_show_menu` when its start conditions are met. The roster's `can_start`
is the adapter's answer to that question.

`lobby_refresh` paints one row per `Roster_Row`, in the roster's order. It
crowns the leader, marks the local player with `(you)`, departed players with
`(away)` and spectators with `(watching)`, and shows the measured ping, or
`host` on the authority's own seat. A row whose `ready` is `.Waiting` or
`.Ready` gets a hollow or filled ready lamp. Relay games call
`lobby_show_code` in `ready()` to reveal the code field above Join. The Join
handler reads `lobby_code`; `""` selects address-based joining.

**Chat box** provides a bounded scrollback of chat log lines plus a `Line_Edit`
(`CHAT_SHOW :: 8` rows painted; the log keeps more):

```odin
chat_make :: proc(parent: gd.Node) -> Chat
chat_destroy :: proc(ch: ^Chat)
chat_show :: proc(ch: ^Chat, visible: bool)
chat_clear_input :: proc(ch: ^Chat)
chat_refresh :: proc(ch: ^Chat, lines: []Chat_Line)  // nil clears the box
chat_submit :: proc(ch: ^Chat, text: gd.String, sent: ^bool = nil) -> string
chat_sent :: proc(ch: ^Chat, sent: ^bool = nil)
chat_typing :: proc(ch: ^Chat) -> bool
```

Chat displays speech as `name: text` and system lines as `* text`. Connect
`chat.input`'s `text_submitted` signal to a handler that calls `chat_submit`
and sends the line it returns (`""` when blank) through the game's chat
channel; `kboot.boot_chat` does both for Kit games. `chat_submit` resets the
box through `chat_sent`, which a handler that receives an Odin string calls
after sending: it clears the input and releases focus so movement keys such
as WASD return to gameplay. The optional `sent` latch prevents the submitting
Enter key from immediately reopening chat when Enter is also bound to "talk".

**Scoreboard** displays the roster's columns. For a Kit game those are the
session stat columns the game registered, including measured ping,
damage/kills/deaths recorded through [kit/combat](combat.md), and
game-specific counters. `kit/ui` draws the cells without declaring them:

```odin
score_make :: proc(parent: gd.Node) -> Score
score_destroy :: proc(sb: ^Score)
score_show :: proc(sb: ^Score, visible: bool)          // show while Tab is held
score_hide :: proc(sb: ^Score, name: string)           // hide a column by name
score_refresh :: proc(sb: ^Score, roster: Roster)
```

Departed players remain listed with their accumulated stats; spectators have
no row. Some registered columns carry game state that should stay off the
scoreboard, such as Scrapyard's look/iron loadout choices or the muster's
ready bit. Call `score_hide` once after declaring those columns. Unknown names
are ignored.

<a id="views"></a>

**Views** are the plain values these three widgets draw. Their strings only
need to live for the refresh call; the adapters allocate them from the temp
allocator:

```odin
Ready :: enum u8 {Unknown, Waiting, Ready}  // the muster lamp; Unknown draws none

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

A Kit game rarely builds one. Boot repaints its widgets from the session and
comms through these [kit/boot](boot.md) procedures, which games can also call:

```odin
kboot.session_roster_view :: proc(s: ^ksess.Session, min_players := 2, ready: ksess.Ready_Proc = nil, allocator := context.temp_allocator) -> kui.Roster
kboot.comms_chat_view :: proc(c: ^kcomms.Comms, allocator := context.temp_allocator) -> []kui.Chat_Line
kboot.session_ping_ms :: proc(s: ^ksess.Session) -> f64
kboot.boot_lobby_refresh :: proc(b: ^Boot, ready: ksess.Ready_Proc = nil)
kboot.boot_score_refresh :: proc(b: ^Boot)
kboot.boot_chat_refresh :: proc(b: ^Boot)
```

`session_roster_view` lists every seat but a dedicated server's in
`Player_Id` join order, crowns the seat holding the authority's transport
seat, reads ping and the stat columns from the stat registry, and sets
`can_start` when the host holds at least `min_players` present players. Pass
the game's ready bit as `ready` (see `ksess.muster_tally`) for ready lamps;
`can_start` then follows `ksess.muster_can_start`:

```odin
kboot.boot_lobby_refresh(&self.boot, my_ready)
kui.lobby_show_menu(&self.boot.ui, false, kboot.session_roster_view(&self.ses, 2, my_ready).can_start)
```

Call `boot_score_refresh` before showing the scoreboard outside
`boot_keys_frame`, which refreshes it itself.

**HUD** provides a prompt, inventory/hotbar, hp, and abilities:

```odin
prompt_make :: proc(parent: gd.Node) -> Prompt
prompt_set :: proc(p: ^Prompt, text: string)           // "" hides the prompt

inv_make :: proc(parent: gd.Node, capacity: int) -> Inv
inv_show :: proc(inv: ^Inv, visible: bool)
inv_refresh :: proc(inv: ^Inv, slots: []kitems.Slot, table: ^kitems.Table, selected := -1)
inv_destroy :: proc(inv: ^Inv)

hp_make :: proc(parent: gd.Node) -> Hp_Bar
hp_refresh :: proc(hb: ^Hp_Bar, current, max_hp: i32)

abilities_make :: proc(parent: gd.Node, capacity: int) -> Abilities_Bar
abilities_refresh :: proc(bar: ^Abilities_Bar, defs: []kcombat.Ability_Def, cds: []u16, resource: i32, tick_hz: int)
abilities_destroy :: proc(bar: ^Abilities_Bar)
```

HUD widgets render text using the stock theme. The hp bar displays
`hp ▓▓▓▓▓▓▓░░░ 70/100`, which a test can read from the node tree. Abilities
display `[rock]` when ready, `[rock 1.2s]` while cooling down, or `[rock $]`
when ready but unaffordable.

Cooldown values count ticks, so pass the rate of the loop that decrements them
as `tick_hz`. Use `session_tick_hz(&ses)` for coop cooldowns or the simulation
lane's rate for simulated cooldowns. This converts the displayed duration to
seconds at the configured rate.

Both ability storage models use `kcombat.Ability_Def` rows. A slot-array game
passes its `Cooldowns` array as `c.cds[:]`; a play-block game gathers its
countdowns beside the same definitions, such as `[]u16{r.slime.cd, r.ignite.cd}`.
Pass `selected` to display the inventory row as a hotbar.

## Adopting your own scenes

Choose **Project → Tools → Create Kit UI Scenes**. The command creates editable
`res://ui/kit_lobby.tscn`, `kit_chat.tscn` and `kit_scoreboard.tscn`, preserving
existing files. The SDK also includes these scenes under `kit/ui/templates/`.

Each scene has one `OdinKitUIBindings` child of its Control root. Select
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
| Lobby | Title and Status: Label; Players: Control; Host, Join and Start: Button | Code: LineEdit |
| Chat | Lines: Control; Input: LineEdit | — |
| Scoreboard | Grid: GridContainer | — |

An empty Code reference is valid. An assigned Code reference must resolve to a
LineEdit. Different roles must use different controls. A compatible widget root can fill
a role too: a GridContainer scoreboard root can bind Grid to `..`.

Players and Lines are list bindings. A container receives one Label per row.
A Label or RichTextLabel receives the rows as lines of plain text instead: a
RichTextLabel Lines gets the whole chat log so it can scroll, with BBCode
turned off at adoption so typed markup stays literal; any other target shows
the last `CHAT_SHOW` lines.

Assign the PackedScenes to your game's exported fields and pass them through
Boot's `Options.lobby_scene`, `chat_scene` and `score_scene`; see
[boot.md](boot.md). Keep the startup guard:

```odin
if !my_game_net_attach(self, options) {
    return
}
```

Boot validates **all** custom widgets while detached, including scenes that
are not open in the editor. A failure reports the scene and binding, frees the
candidates, leaves UI/comms/transport unpublished and disables processing on
the game node. Correct the scene and Play again. This is refusal before
gameplay; editor warnings do not cancel Godot's F5/F6 launch itself.

Custom shells can adopt one widget and handle its owning diagnostic directly:

```odin
lobby, report := kui.lobby_adopt(parent, scene, "My Game")
if report.count > 0 {
    kui.report_binding_error(&report)
    return
}
```

`chat_adopt` and `score_adopt` return the same `(widget, Binding_Report)` pair.
Each validates before attaching nodes. `prepare_scenes`, `attach_scenes` and
`prepared_destroy` expose the same staged operation for custom multi-widget
owners; Boot handles that lifetime for ordinary games.

Authored scenes control layout. Kit creates roster/scrollback rows and score
cells, which inherit the scene theme. After successful attach, use each
widget's `root` to connect game-specific controls.

## Replay games

The lobby, chat box and scoreboard also serve [Replay](../replay/index.md)
games. `rui "godot:replay/godot/ui"` fills the same views from Replay state and
imports nothing from Kit's session, chat or transport packages:

```odin
rui.Seating :: struct {
    names:   []lb.Name, // seat s is names[s]
    present: r.Seats,   // connected now
    listed:  r.Seats,   // departed seats that keep their row
    ready:   r.Seats,   // drawn as lamps when `muster` is set
    muster:  bool,
    leader:  r.Seat,    // r.NO_SEAT = none
}
rui.lobby_seating :: proc(l: ^lb.Lobby($N)) -> rui.Seating
rui.lobby_can_start :: proc(l: ^lb.Lobby($N), seat: r.Seat) -> bool
rui.roster :: proc(seating: rui.Seating, local: r.Seat, host: r.Seat = r.NO_SEAT, pings: ^dg.Diagnostics = nil, allocator := context.temp_allocator) -> kui.Roster
rui.session_roster :: proc(s: ^rgd.Session($S, $C, $A, $E, $N), seating: rui.Seating, pings: ^dg.Diagnostics = nil, allocator := context.temp_allocator) -> kui.Roster
rui.chat_lines :: proc(c: ^co.Comms, unnamed := "Observer", allocator := context.temp_allocator) -> []kui.Chat_Line
```

Seats are `r.Seat` values counted from 0 ([Replay seats](../replay/architecture.md#seats)).
A game whose World holds a `replay/lobby` value passes `lobby_seating` and puts
`lobby_can_start` into `can_start`; one with its own seat table builds a
`Seating` from it. `session_roster` reads the local seat from the session and
marks it `host` on the authority; `pings` adds the telemetry round trip. Roster
row ids count seats from 1. Columns, cells and `can_start` remain the game's.
`chat_lines` names a named observer's speech `Name (observer)`.

Replay has no roster events, so a Replay game refreshes from its frame, and
sends chat itself: its `text_submitted` handler calls `co.say` and then
`kui.chat_sent` on success. Adopt authored scenes with `prepare_scenes` and
`attach_scenes` from exported `PackedScene` fields. `examples/replay_slopball`
does all of this; its `ui/` scenes keep the game's own name, address, Solo,
Watch, save and party controls beside the bound ones.

## Worked example (cavecrawl)

```odin
self.ui = kui.lobby_make(self.owner, "C A V E C R A W L")
kui.lobby_set_status(&self.ui, "Host a cave, or join one at localhost")
gd.connect_to(self.ui.host_btn, "pressed", self.owner, "on_host")
gd.connect_to(self.ui.join_btn, "pressed", self.owner, "on_join")
gd.connect_to(self.ui.start_btn, "pressed", self.owner, "on_start")

self.chat = kui.chat_make(self.owner)
kui.chat_show(&self.chat, false)   // hide chat before connecting its input handler
gd.connect_to(self.chat.input, "text_submitted", self.owner, "on_chat")

// Position the status controls at the top-left.
// Widget creation places them at the anchor origin by default.
gd.control_set_position(cast(gd.Control)self.hud_hp.label, {8, 4}, false)
gd.control_set_position(self.hud_ab.root, {8, 22}, false)
gd.control_set_position(self.inv.root, {8, 40}, false)
```

Refresh the local player's HUD during frame processing. Host mutations do not
produce received-state events, so an event-only refresh would miss them:

```odin
kui.hp_refresh(&self.hud_hp, hp_view(self.me_spel), MAX_HP)
defs := [?]kcombat.Ability_Def{ROCK_ABILITY, HEAL_ABILITY}
kui.abilities_refresh(&self.hud_ab, defs[:], self.me_spel.cds[:], self.me_spel.stamina, ksess.session_tick_hz(&self.ses))
```

<a id="gotchas"></a>

## Layout and lifecycle constraints

- **Set grow directions alongside anchors.** An auto-sizing label at the
  bottom edge can grow downward off-screen. Pair `control_set_anchors_preset`
  with grow directions and anchor-relative offsets, as the prompt does:

  ```odin
  gd.control_set_anchors_preset(cast(gd.Control)p.label, .Preset_Center_Bottom, false)
  gd.control_set_v_grow_direction(cast(gd.Control)p.label, .Grow_Direction_Begin)  // grow upward
  gd.control_set_h_grow_direction(cast(gd.Control)p.label, .Grow_Direction_Both)   // keep centered
  gd.control_set_offset(cast(gd.Control)p.label, .Top, -34)                        // lifted baseline,
  gd.control_set_offset(cast(gd.Control)p.label, .Bottom, -34)                     // tracks resizes
  ```

- **Look up the host id.** `kboot.session_roster_view` crowns
  `session_host(s)`. A resumed host keeps its old id (see [save.md](save.md)),
  so do not hardcode player id 1 as the host.
- **Refresh lists on events.** Boot refreshes the lobby on roster changes, the
  chat box on `Ev_Line`, and the scoreboard on `Ev_Stats_Updated`; a Kit game
  that shows a widget between those events calls `boot_score_refresh` and the
  like first. Refresh the local HUD each frame for live cooldowns and
  host-written state.
- **Release tracking arrays separately from nodes.** `*_destroy` frees the
  Odin arrays used by `lobby`/`chat`/`score`/`inv`/`abilities` to reuse rows
  stored in a `[dynamic]`. The scene owns their nodes.
  [`kboot.boot_detach`](boot.md) destroys those arrays before queuing their
  container subtree for deletion. Freeing only the game node releases the
  nodes but leaks tracking arrays until process exit. Call `boot_detach` while
  the game process remains alive.
- **`prompt`/`hp` need no `*_destroy`.** Each holds only a Label node freed
  with its parent. A `netgraph` holds a Label and a fixed sparkline array;
  `netgraph_destroy` zeroes it for consistent teardown calls. The game owns
  its custom netgraph, while Boot supplies its data through `boot_net_stats`.
- Position widgets after creation; their initial position is the anchor origin.

## Netgraph

Create a network overlay with `netgraph_make`, control its visibility with
`netgraph_show`, and update it with `netgraph_refresh(ng, Net_Stats{...})`:

```
net  42ms  jit 6ms  loss 1.2%  ok
rate rx 120p/s 3.2k/s · tx 48p/s 0.4k/s
rx 3.2k state 2.1 stream 0.8 app16 0.2 · tx 0.4k cmd 0.3
sim  lead 4t  resim ▁▁▂▁▇▁▁…  rec 128  gap 2  ack 3t  rw 12t  cpu 0.42ms  cq 0
snap full 2% delta 98% rows 428 quiet 2100 defer 3 aoi 900 18.2k
warn  rclamp 3▲
```

The first row shows RTT from the replicated ping stat (`kboot.session_ping_ms`) plus
jitter and loss from [ENet's per-peer statistics](netgd.md#traffic-and-link-stats).
Clients obtain the host connection's values through `netgd.wire_link_quality`.
The quality label prioritizes loss, then jitter, then RTT. The rate row reports
the last completed one-second packet and byte window.

The traffic row groups bytes by message kind. Supply
`Net_Stats.traffic = netgd.wire_traffic(&boot.wire)` as an opaque value so
`kit/ui` remains independent of the transport package. The simulation row
shows input lead and gaps, age of the last fully applied snapshot acknowledgement,
the authority's rewind envelope, replay cost since refresh, and command queue
pressure. The snapshot row shows full/delta proportions, unchanged-row
suppression, budget deferrals, AOI culling, and bytes.

The resimulation sparkline shows bursts of client replay work. A flat baseline
means no recent replay; lost inputs and contested prediction errors can produce
spikes even when correction smoothing hides their visible effect. Every field
is optional; coop games leave `sim` false. Use
[`kboot.boot_net_stats(&boot)`](boot.md) for Boot's coop statistics and the
simulation projection when `boot_lane` is installed.

The `warn` row appears when diagnostic counters are nonzero. It includes
`guard_hits` for client writes to authority-owned fields, `input_drops` for
dropped simulation inputs, `cmd_capped` for commands refused by the per-player
cap, and `rewind_clamped` for queries limited by measured-link bounds,
render-hint limits, or the absolute rewind configuration.

`boot_net_stats` fills malformed-message, access/predicate, traffic-budget,
and write-guard counters for every game. An installed lane adds simulation
counters. The overlay prints each nonzero count and marks increases since the
previous refresh with ▲. A single clamp before timing settles can be normal;
a count still rising a minute into play needs investigation. The change marker
distinguishes current failures from accumulated startup counts.

Siblings: [session.md](session.md) (roster, stats, `session_tick_hz`) ·
[comms.md](comms.md) (the chat log) · [combat.md](combat.md) (`Ability_Def`, cooldowns) ·
[items.md](items.md) (`Slot`, `Table`) · [netgd.md](netgd.md) (the shim + gauge the
netgraph draws).
