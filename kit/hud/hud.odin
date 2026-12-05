package kit_hud

// Kit's HUD widgets: the interact prompt ("E - open chest"), the inventory grid and
// hotbar, the health bar and the ability bar. They follow the same contract as the
// lobby widgets in godot:ui: they build controls and never own game flow. The game
// decides what the prompt says (usually from kinter.pick each frame) and when things
// repaint (state deltas, cast attempts).

import gd "godot:godot"
import kitems "godot:kit/items"
import "base:intrinsics"
import "core:fmt"
import "core:strings"

// Set a node's "text" property, skipping a nil node.
@(private)
set_text :: proc(obj: gd.Object, text: string) {
    if cast(rawptr)obj != nil {
        gd.set_text(obj, text)
    }
}

// ---- interact prompt -------------------------------------------------------------

Prompt :: struct {
    label: gd.Label, // centered above the bottom edge
}

prompt_make :: proc(parent: gd.Node) -> Prompt {
    p: Prompt
    p.label = gd.new_label()
    gd.node_set_name(p.label, gd.new_string_name_cstring("Prompt", true))
    gd.add_child(parent, p.label)
    gd.control_set_anchors_preset(cast(gd.Control)p.label, .Preset_Center_Bottom, false)
    // The presets set anchors only. An auto-sizing label at the exact bottom edge
    // would grow downward and off screen, so grow upward from a raised baseline
    // (offsets are relative to the anchor, so this follows the bottom edge on resize)
    // and keep the center as the text changes width.
    gd.control_set_v_grow_direction(cast(gd.Control)p.label, .Grow_Direction_Begin)
    gd.control_set_h_grow_direction(cast(gd.Control)p.label, .Grow_Direction_Both)
    gd.control_set_offset(cast(gd.Control)p.label, .Top, -34)
    gd.control_set_offset(cast(gd.Control)p.label, .Bottom, -34)
    gd.canvas_item_set_visible(p.label, false)
    return p
}

// What the player could use right now; "" hides the prompt.
prompt_set :: proc(p: ^Prompt, text: string) {
    set_text(p.label, text)
    gd.canvas_item_set_visible(p.label, text != "")
}

// ---- inventory grid / hotbar -------------------------------------------------------

// One row of slot cells. With `selected` it also works as a hotbar (the selection
// marker is text, like everything here: stock theme, no art).
Inv :: struct {
    root:  gd.Control, // HBox
    cells: [dynamic]gd.Label,
}

inv_make :: proc(parent: gd.Node, capacity: int) -> Inv {
    inv: Inv
    inv.root = cast(gd.Control)gd.new_h_box_container()
    gd.node_set_name(inv.root, gd.new_string_name_cstring("Inventory", true))
    gd.add_child(parent, inv.root)

    for _ in 0 ..< capacity {
        cell := gd.new_label()
        gd.add_child(inv.root, cell)
        append(&inv.cells, cell)
    }

    return inv
}

inv_destroy :: proc(inv: ^Inv) {
    delete(inv.cells)
    inv^ = {}
    // The node tree itself belongs to the scene (freed with the owner).
}

inv_show :: proc(inv: ^Inv, visible: bool) {
    gd.canvas_item_set_visible(inv.root, visible)
}

// ---- hp bar ---------------------------------------------------------------

HP_CELLS :: 10

// Hp_Bar, not Health_Bar: the prefix is the type's snake-case name, so `hp_*` is this
// widget's whole API in one search.
Hp_Bar :: struct {
    label: gd.Label,
}

hp_make :: proc(parent: gd.Node) -> Hp_Bar {
    hb: Hp_Bar
    hb.label = gd.new_label()
    gd.node_set_name(hb.label, gd.new_string_name_cstring("Health", true))
    gd.add_child(parent, hb.label)
    return hb
}

// Text blocks over the stock theme: "hp ▓▓▓▓▓▓▓░░░ 70/100". There is no art to install,
// and a test can read the exact fill back out of the tree. A play.Health block feeds
// this directly: `khud.hp_refresh(&hb, r.health.hp, r.health.max)`, with no casts.
// The widget takes plain ints on purpose (so that no layer owns it), and the hp type
// is i32 end to end, from the replicated field through kcombat's difference
// arithmetic to here.
hp_refresh :: proc(hb: ^Hp_Bar, current, max_hp: i32) {
    filled := 0

    if max_hp > 0 {
        filled = clamp(int((current * HP_CELLS + max_hp - 1) / max_hp), 0, HP_CELLS)
    }

    b := strings.builder_make(context.temp_allocator)
    strings.write_string(&b, "hp ")

    for i in 0 ..< HP_CELLS {
        strings.write_string(&b, i < filled ? "\xE2\x96\x93" : "\xE2\x96\x91") // ▓ / ░
    }

    fmt.sbprintf(&b, " %d/%d", current, max_hp)
    gd.set_text(hb.label, strings.to_string(b))
}

// ---- abilities bar ----------------------------------------------------------------

// Abilities_Bar (plural) follows the `abilities_*` procedures the same way Hp_Bar
// follows `hp_*`. The plural is accurate: one bar repaints every slot and is never a
// per-ability widget. kcombat.Ability_Def stays singular because it is one ability.
Abilities_Bar :: struct {
    root:  gd.Control, // HBox
    cells: [dynamic]gd.Label,
}

abilities_make :: proc(parent: gd.Node, capacity: int) -> Abilities_Bar {
    bar: Abilities_Bar
    bar.root = cast(gd.Control)gd.new_h_box_container()
    gd.node_set_name(bar.root, gd.new_string_name_cstring("Abilities", true))
    gd.add_child(parent, bar.root)

    for _ in 0 ..< capacity {
        cell := gd.new_label()
        gd.add_child(bar.root, cell)
        append(&bar.cells, cell)
    }

    return bar
}

abilities_destroy :: proc(bar: ^Abilities_Bar) {
    delete(bar.cells)
    bar^ = {}
}

// Repaint from the definitions and the replicated cooldown array: "[rock]" ready,
// "[rock 1.2s]" cooling down, "[rock $]" ready but unaffordable. Cooldowns count
// network ticks, so pass `session_tick_hz(&ses)` to make the seconds shown correct at
// any configured rate (the default only matches a session left at knet's 20 Hz; a
// 60 Hz game that omits it shows cooldowns 3 times too long).
//
// Both ability models feed this one widget: kcombat.Ability_Def is the definition
// type at every layer. A slot-array game passes its Cooldowns bundle (`c.cds[:]`); a
// game that uses play blocks gathers its blocks' countdowns into a local array beside
// the same definition rows:
//
//     khud.abilities_refresh(&bar, defs, []u16{r.slime.cd, r.ignite.cd}, gold, hz)
//
// (kit/hud never imports play, because the dependency points from play to kit, and
// it does not need to: the shared definition table connects the two.) The bar reads
// only each definition's `name: string` and `cost: i32`, so it accepts any such row
// type without importing kit/combat (which would pull Kit's session into every game
// that uses kit/hud).
//
// tick_hz is required (pass ksess.session_tick_hz(&ses), or the lane's rate in a
// simulation game): a default of 20 would show a 60 Hz game's cooldowns 3 times too
// long, so procedures that render seconds never guess the tick rate.
abilities_refresh :: proc(
    bar: ^Abilities_Bar,
    defs: []$Def,
    cds: []u16,
    resource: i32,
    tick_hz: int,
) where intrinsics.type_has_field(Def, "name"),
    intrinsics.type_has_field(Def, "cost") {
    for cell, i in bar.cells {
        if i >= len(defs) {
            gd.set_text(cell, "")
            continue
        }

        text: string

        switch {
        case i < len(cds) && cds[i] > 0:
            text = fmt.tprintf("[%s %.1fs]", defs[i].name, f32(cds[i]) / f32(tick_hz))
        case resource < defs[i].cost:
            text = fmt.tprintf("[%s $]", defs[i].name)
        case:
            text = fmt.tprintf("[%s]", defs[i].name)
        }

        gd.set_text(cell, text)
    }
}

// Repaint from a slot array: "torch x3", "-" when empty, with the selected cell in
// brackets. Call it when the bag changes (a state delta, a confirmed command).
inv_refresh :: proc(inv: ^Inv, slots: []kitems.Slot, table: ^kitems.Table, selected := -1) {
    for cell, i in inv.cells {
        body: string

        if i < len(slots) && slots[i].item != kitems.ITEM_NONE {
            body = fmt.tprintf("%s x%d", kitems.items_name(table, slots[i].item), slots[i].count)
        } else {
            body = "-"
        }

        gd.set_text(cell, i == selected ? fmt.tprintf("[%s]", body) : fmt.tprintf(" %s ", body))
    }
}
