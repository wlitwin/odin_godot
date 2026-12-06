package ui

// The SCOREBOARD: players × the roster's columns. For a Kit game those are the
// session's stat registry: ping (auto-fed), damage/kills/deaths (kit/combat),
// a game's own counters; a Replay game names its own. The widget renders the
// cells it is handed and declares nothing. score_keys shows it while a key
// (usually Tab) is held.

import gd "godot:godot"
import binding "bindings"
import "core:fmt"

Score :: struct {
    root:     gd.Control, // centered PanelContainer (background + auto-size)
    grid:     gd.Control, // the GridContainer inside it: real columns, so names
    // and tallies line up in a proportional font
    cells:    [dynamic]gd.Label, // header + rows, row-major, reused across refreshes
    hidden:   [dynamic]string, // column names the game keeps off the board (score_hide)
    authored: bool, // scene-adopted: the scene's anchors own position (skip the hand-centering)
}

score_make :: proc(parent: gd.Node) -> Score {
    sb: Score
    // A PanelContainer gives the overlay a themed background and sizes
    // itself to its content. Centering is done BY HAND in score_refresh:
    // anchor presets only mean something under a Control parent, and these
    // widgets attach to whatever plain Node the game hands them — under one
    // of those, ".Preset_Center" quietly measures a zero rect and the board
    // sits in the top-left corner. High z-index: an
    // on-demand overlay reads on TOP of the HUD it happens to cover.
    sb.root = cast(gd.Control)gd.new_panel_container()
    gd.node_set_name(sb.root, gd.new_string_name_cstring("Scoreboard", true))
    gd.add_child(parent, sb.root)
    gd.canvas_item_set_z_index(cast(gd.Canvas_Item)sb.root, 10)
    grid := gd.new_grid_container()
    gd.control_add_theme_constant_override(cast(gd.Control)grid, gd.new_string_name_cstring("h_separation", true), 22)
    sb.grid = cast(gd.Control)grid
    gd.add_child(sb.root, sb.grid)
    gd.canvas_item_set_visible(sb.root, false)
    return sb
}

// Validate while detached, then transfer the complete widget to its parent.
@(require_results)
score_adopt :: proc(parent: gd.Node, scene: gd.Packed_Scene) -> (Score, Binding_Report) {
    prepared, report := prepare_scenes(nil, nil, scene)
    defer prepared_destroy(&prepared)

    if report.count > 0 {
        return {}, report
    }

    if scene == nil {
        return score_make(parent), {}
    }

    widget := prepared.widgets[.Scoreboard]
    prepared.widgets[.Scoreboard] = {}
    return score_bind(parent, widget), {}
}

@(private)
score_bind :: proc(parent: gd.Node, widget: binding.Result) -> Score {
    sb := Score {
        root = cast(gd.Control)widget.root,
        grid = cast(gd.Control)widget.nodes[.Grid],
    }
    sb.authored = true
    gd.canvas_item_set_visible(sb.root, false)
    gd.add_child(parent, widget.root)
    return sb
}

score_destroy :: proc(sb: ^Score) {
    delete(sb.cells)
    delete(sb.hidden)
    sb^ = {}
    // The node tree itself belongs to the scene (freed with the owner).
}

score_show :: proc(sb: ^Score, visible: bool) {
    gd.canvas_item_set_visible(sb.root, visible)
}

// The scoreboard's key, once per frame: shows the board while `board`
// (usually Tab) is held, unless `allowed` is false (pass false while the
// player types in chat, or before a game is running), and hides it on
// release. Returns true on the frame the board appears: repaint it then with
// score_refresh, since a roster painted only on events can be stale. "" does
// nothing.
score_keys :: proc(sb: ^Score, board: string, allowed := true) -> (opened: bool) {
    if board == "" {
        return
    }

    if gd.is_action_just_released(board) {
        score_show(sb, false)
    }

    if allowed && gd.is_action_just_pressed(board) {
        score_show(sb, true)
        opened = true
    }

    return
}

// Hide a column by name. Some stat columns carry game state, not score — a
// loadout choice replicated through the registry (scrapyard's look/iron,
// a ready-up lobby's ready bit) has no business on the board. Call once after
// the columns are declared; unknown names are a harmless no-op.
score_hide :: proc(sb: ^Score, name: string) {
    append(&sb.hidden, name)
}

@(private = "file")
score_hidden :: proc(sb: ^Score, name: string) -> bool {
    for h in sb.hidden {
        if h == name {
            return true
        }
    }

    return false
}

// Repaint players × columns in the roster's row order. Spectators have no
// row; departed players stay listed — their tallies survive disconnects by
// design. A row with fewer cells than columns pads with blanks.
score_refresh :: proc(sb: ^Score, roster: Roster) {
    names := roster.columns
    shown := 0

    for name in names {
        if !score_hidden(sb, name) {
            shown += 1
        }
    }

    gd.grid_container_set_columns(cast(gd.Grid_Container)sb.grid, gd.Int(1 + shown))

    next := 0

    cell :: proc(sb: ^Score, next: ^int, text: string, numeric: bool) {
        l: gd.Label

        if next^ < len(sb.cells) {
            l = sb.cells[next^]
        } else {
            l = gd.new_label()
            gd.add_child(sb.grid, l)
            append(&sb.cells, l)
        }

        next^ += 1
        gd.canvas_item_set_visible(l, true)
        gd.set_text(l, text)
        gd.label_set_horizontal_alignment(l, numeric ? .Right : .Left)
    }

    cell(sb, &next, "player", false)

    for name in names {
        if score_hidden(sb, name) {
            continue
        }

        cell(sb, &next, name, true)
    }

    for row in roster.rows {
        if row.watching {
            continue
        } // watchers keep no score

        cell(sb, &next, row.name, false)

        for name, column in names {
            if score_hidden(sb, name) {
                continue
            }

            cell(sb, &next, column < len(row.cells) ? row.cells[column] : "", true)
        }
    }

    for i in next ..< len(sb.cells) {
        gd.canvas_item_set_visible(sb.cells[i], false)
    }

    // Center in the viewport by hand (see score_make): position from the
    // panel's own minimum size, which reflects THIS refresh's content even
    // before a layout pass has resized the control. An ADOPTED scene anchors
    // itself, and the widget must not fight the game's layout.
    if !sb.authored {
        need := gd.control_get_combined_minimum_size(sb.root)
        vp := gd.viewport_get_visible_rect(gd.node_get_viewport(sb.root))
        gd.control_set_position(sb.root, {(vp.size.x - need.x) * 0.5, (vp.size.y - need.y) * 0.5}, false)
    }
}
