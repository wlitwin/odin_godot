# kit/hud — HUD and network-health widgets

`kit/hud` builds an interaction prompt, inventory and hotbar, hp bar,
abilities bar, and a network-health overlay (the netgraph) from Godot controls.
It uses the stock Godot theme and requires no scene assets. The lobby, chat
box and scoreboard are in [`godot:ui`](../libraries/ui.md), which Kit and
Replay games share.

```odin
import khud "godot:kit/hud"
```

Each widget follows the same contract as the lobby widgets: `*_make` with a
parent node builds controls and returns their handles, `*_refresh` repaints
from plain values, and `*_destroy` releases tracking arrays only. The scene
owns the nodes and frees them with their parent.

## HUD widgets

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

### Worked example (cavecrawl)

```odin
// Position the status controls at the top-left.
// Widget creation places them at the anchor origin by default.
gd.control_set_position(self.hud_hp.label, {8, 4}, false)
gd.control_set_position(self.hud_ab.root, {8, 22}, false)
gd.control_set_position(self.inv.root, {8, 40}, false)
```

Refresh the local player's HUD during frame processing. Host mutations do not
produce received-state events, so an event-only refresh would miss them:

```odin
khud.hp_refresh(&self.hud_hp, hp_view(self.me_spel), MAX_HP)
defs := [?]kcombat.Ability_Def{ROCK_ABILITY, HEAL_ABILITY}
khud.abilities_refresh(&self.hud_ab, defs[:], self.me_spel.cds[:], self.me_spel.stamina, ksess.session_tick_hz(&self.ses))
```

### Layout and lifecycle constraints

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

- **Refresh the local HUD each frame** for live cooldowns and host-written
  state.
- **`prompt`/`hp` need no `*_destroy`.** Each holds only a Label node freed
  with its parent. A `netgraph` holds a Label and a fixed sparkline array;
  `netgraph_destroy` zeroes it for consistent teardown calls. The game owns
  its custom netgraph, while Boot supplies its data through `boot_net_stats`.
- `inv` and `abilities` keep their cells in a `[dynamic]`; call their
  `*_destroy` when the game releases them.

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
`kit/hud` remains independent of the transport package. The simulation row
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

Siblings: [godot:ui](../libraries/ui.md) (lobby, chat box, scoreboard) ·
[session.md](session.md) (roster, stats, `session_tick_hz`) ·
[combat.md](combat.md) (`Ability_Def`, cooldowns) · [items.md](items.md)
(`Slot`, `Table`) · [netgd.md](netgd.md) (the link simulation and traffic
counters the netgraph draws).
