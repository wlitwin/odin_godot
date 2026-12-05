package ui

// The lobby, chat box and scoreboard, built from Godot controls (no scene
// assets to install; any script can summon them), for Kit and Replay games
// alike. The LOBBY is a title, a status line, a player list and the
// Host/Join/Start buttons, plus optional Name, Solo, Watch and Leave controls
// in an authored scene. The list paints a Roster (view.odin): names, the
// leader marker (a crown icon), the you-marker, away/watching seats, ready lamps and
// measured ping. The game or its netcode layer wires the buttons and fills
// the roster; this package builds controls and never owns the session flow:
//
//     self.lobby = gui.lobby_make(self.owner, "CAVECRAWL")
//     gd.connect_to(self.lobby.host_btn, "pressed", self.owner, "on_host")
//     ...
//     gui.lobby_refresh(&self.lobby, roster)   // whenever the roster changes
//
// Kit games get the widgets, and their refreshes, through kit/boot. Replay
// games fill the same views with replay/godot/ui. Nothing here imports a
// session, chat or transport package.
//
// The stock build uses the stock Godot theme; games theme the returned nodes.
//
// A game that wants its own lobby, chat or scoreboard authors a scene in the
// editor and hands it over (Kit: Options.lobby_scene / chat_scene /
// score_scene; any game: *_adopt or prepare_scenes + attach_scenes). The
// widget adopts it: it resolves the references on the scene's OdinUIBindings
// child and gives them the same behavior. Everything else in the scene is the
// game's own; the widget never touches a node it was not given.

import gd "godot:godot"
import binding "bindings"
import "core:fmt"
import "core:strings"

// Set a node's "text" property, skipping a nil node: a binding that violates the
// adopt contract has already been reported, so painting it must not also crash.
@(private)
set_text :: proc(obj: gd.Object, text: string) {
    if cast(rawptr)obj != nil {
        gd.set_text(obj, text)
    }
}

// A list binding (the lobby's Players, the chat's Lines) is a text control or
// a container. A Label or RichTextLabel receives the lines as plain text, one
// per row; any other Control receives one Label child per line.
@(private)
list_is_text :: proc(target: gd.Control) -> bool {
    node := cast(gd.Node)target
    return binding.is_class(node, "Label") || binding.is_class(node, "RichTextLabel")
}

// User text must never become markup in an authored RichTextLabel.
@(private)
list_literal :: proc(target: gd.Control) {
    if binding.is_class(target, "RichTextLabel") {
        gd.rich_text_label_set_use_bbcode(cast(gd.Rich_Text_Label)target, false)
    }
}

// Paint `lines` into a list binding. Container rows (Labels) are reused across
// refreshes; extras hide.
@(private)
list_paint :: proc(target: gd.Control, rows: ^[dynamic]gd.Label, lines: []string) {
    if cast(rawptr)target == nil {
        return
    }

    if list_is_text(target) {
        b := strings.builder_make(context.temp_allocator)

        for line, i in lines {
            if i > 0 {
                strings.write_byte(&b, '\n')
            }

            strings.write_string(&b, line)
        }

        set_text(target, strings.to_string(b))
        return
    }

    for line, i in lines {
        row: gd.Label

        if i < len(rows) {
            row = rows[i]
        } else {
            row = gd.new_label()
            gd.add_child(target, row)
            append(rows, row)
        }

        gd.canvas_item_set_visible(row, true)
        set_text(row, line)
    }

    for i in len(lines) ..< len(rows) {
        gd.canvas_item_set_visible(rows[i], false)
    }
}

Lobby :: struct {
    root:      gd.Control, // full-rect CenterContainer under the owner node
    panel:     gd.Control, // the VBox column (title/status/rows/buttons)
    title:     gd.Label,
    status:    gd.Label,
    rows_box:  gd.Control, // the player list: a container of row Labels, or a text control (list_paint)
    host_btn:  gd.Button,
    join_btn:  gd.Button,
    start_btn: gd.Button, // hidden until the game shows it (host, enough players)
    code_edit: gd.Line_Edit, // the join-code field — hidden until lobby_show_code
    code_on:   bool, // the game turned the code field on (menu toggles honor it)
    // Optional controls of an authored scene (nil when the scene binds none;
    // the stock build has none). Name, Solo and Watch show with the menu;
    // Leave shows when the menu does not. The game connects them.
    name_edit: gd.Line_Edit, // the player's display name (lobby_name)
    solo_btn:  gd.Button, // play alone
    watch_btn: gd.Button, // join as a spectator
    leave_btn: gd.Button, // leave the run and return to the menu
    rows:      [dynamic]gd.Label, // reused across refreshes
}

// A screen overlay (a fade, a vignette, a full-rect flash): mouse-invisible,
// transparent at first, and anchored full-rect with the offsets reset too.
// set_anchors_preset alone keeps the node's first rect, which parks a 512px
// texture in the top-left quadrant and leaves a zero-size ColorRect at
// nothing. Parent it on a layer between the playfield and the widgets, such as
// kit/boot's fx_layer.
overlay_attach :: proc(layer: gd.Node, node: gd.Control) {
    gd.control_set_mouse_filter(node, .Mouse_Filter_Ignore)
    gd.canvas_item_set_modulate(cast(gd.Canvas_Item)node, {1, 1, 1, 0})
    gd.add_child(layer, node)
    gd.control_set_anchors_and_offsets_preset(node, .Preset_Full_Rect, .Preset_Mode_Minsize, 0)
}

// Build the lobby under `parent` (any node in the tree). Call from ready().
lobby_make :: proc(parent: gd.Node, title: string) -> Lobby {
    l: Lobby

    l.root = cast(gd.Control)gd.new_center_container()
    gd.node_set_name(l.root, gd.new_string_name_cstring("Lobby", true))
    gd.add_child(parent, l.root)
    gd.control_set_anchors_preset(l.root, .Preset_Full_Rect, false)

    // Full-rect anchors bind to a Control parent — under a plain Node (the
    // usual game root) they bind to NOTHING and the lobby quietly hugs the
    // top-left corner. Size the root to the viewport outright; the anchors
    // still handle the Control-parent case, and the CenterContainer finally
    // gets to do its one job everywhere. (Sized once: the lobby is transient.)
    if vp := gd.node_get_viewport(parent); cast(rawptr)vp != nil {
        gd.control_set_size(l.root, gd.viewport_get_visible_rect(vp).size, false)
    }

    l.panel = cast(gd.Control)gd.new_v_box_container()
    gd.add_child(l.root, l.panel)

    l.title = gd.new_label()
    set_text(l.title, title)
    gd.add_child(l.panel, l.title)

    l.status = gd.new_label()
    gd.set_text(l.status, "")
    gd.add_child(l.panel, l.status)

    l.rows_box = cast(gd.Control)gd.new_v_box_container()
    gd.node_set_name(l.rows_box, gd.new_string_name_cstring("Players", true))
    gd.add_child(l.panel, l.rows_box)

    l.host_btn = gd.new_button()
    gd.set_text(l.host_btn, "Host")
    gd.add_child(l.panel, l.host_btn)

    l.code_edit = gd.new_line_edit()
    gd.set_string(l.code_edit, "placeholder_text", "join code")
    gd.add_child(l.panel, l.code_edit)
    gd.canvas_item_set_visible(l.code_edit, false)

    l.join_btn = gd.new_button()
    gd.set_text(l.join_btn, "Join")
    gd.add_child(l.panel, l.join_btn)

    l.start_btn = gd.new_button()
    gd.set_text(l.start_btn, "Start")
    gd.add_child(l.panel, l.start_btn)
    gd.canvas_item_set_visible(l.start_btn, false)

    return l
}

// Adopt an editor-authored scene with an OdinUIBindings child. Failure
// returns an empty widget and an owning diagnostic; no node is published.
@(require_results)
lobby_adopt :: proc(parent: gd.Node, scene: gd.Packed_Scene, title: string) -> (Lobby, Binding_Report) {
    prepared, report := prepare_scenes(scene, nil, nil)
    defer prepared_destroy(&prepared)

    if report.count > 0 {
        return {}, report
    }

    if scene == nil {
        return lobby_make(parent, title), {}
    }

    widget := prepared.widgets[.Lobby]
    prepared.widgets[.Lobby] = {}
    return lobby_bind(parent, widget, title), {}
}

@(private)
lobby_bind :: proc(parent: gd.Node, widget: binding.Result, title: string) -> Lobby {
    l := Lobby {
        root      = cast(gd.Control)widget.root,
        title     = cast(gd.Label)widget.nodes[.Title],
        status    = cast(gd.Label)widget.nodes[.Status],
        rows_box  = cast(gd.Control)widget.nodes[.Players],
        host_btn  = cast(gd.Button)widget.nodes[.Host],
        join_btn  = cast(gd.Button)widget.nodes[.Join],
        start_btn = cast(gd.Button)widget.nodes[.Start],
        code_edit = cast(gd.Line_Edit)widget.nodes[.Code],
        name_edit = cast(gd.Line_Edit)widget.nodes[.Name],
        solo_btn  = cast(gd.Button)widget.nodes[.Solo],
        watch_btn = cast(gd.Button)widget.nodes[.Watch],
        leave_btn = cast(gd.Button)widget.nodes[.Leave],
    }
    set_text(l.title, title)
    gd.canvas_item_set_visible(l.start_btn, false)
    show(l.leave_btn, false)
    list_literal(l.rows_box)
    gd.add_child(parent, widget.root)
    return l
}

lobby_destroy :: proc(l: ^Lobby) {
    delete(l.rows)
    l^ = {}
    // The node tree itself belongs to the scene (freed with the owner).
}

lobby_set_status :: proc(l: ^Lobby, text: string) {
    set_text(l.status, text)
}

// Once connected/hosting, the menu buttons make no sense; the player who
// starts the game sees Start when the roster allows it (Roster.can_start).
// The optional Name, Solo and Watch controls follow the menu, and Leave shows
// whenever the menu does not.
lobby_show_menu :: proc(l: ^Lobby, menu: bool, start: bool) {
    gd.canvas_item_set_visible(l.host_btn, menu)
    gd.canvas_item_set_visible(l.join_btn, menu)
    gd.canvas_item_set_visible(l.start_btn, start)
    show(l.code_edit, menu && l.code_on)
    show(l.name_edit, menu)
    show(l.solo_btn, menu)
    show(l.watch_btn, menu)
    show(l.leave_btn, !menu)
}

// Show or hide an optional control; nothing to do when the scene has none.
@(private)
show :: proc(item: gd.Canvas_Item, visible: bool) {
    if cast(rawptr)item != nil {
        gd.canvas_item_set_visible(item, visible)
    }
}

// Reveal the join-code field (above the Join button in the stock build; the
// adopted contract's optional "Code" node). Games with a signaling server show it once
// in ready(); Join then reads lobby_code — empty means join by address.
lobby_show_code :: proc(l: ^Lobby, show: bool) {
    l.code_on = show

    if cast(rawptr)l.code_edit != nil {
        gd.canvas_item_set_visible(l.code_edit, show)
    }
}

// What the player typed in the code field, with surrounding spaces trimmed
// and its case kept: "" when blank or the lobby has no field. A caller whose
// codes are uppercase uppercases it (Kit's boot_code does). Temp-allocated.
lobby_code :: proc(l: ^Lobby) -> string {
    return field_text(l.code_edit)
}

// What the player typed in the optional Name field, with surrounding spaces
// trimmed: "" when blank or the lobby has no field. Temp-allocated.
lobby_name :: proc(l: ^Lobby) -> string {
    return field_text(l.name_edit)
}

@(private = "file")
field_text :: proc(edit: gd.Line_Edit) -> string {
    if cast(rawptr)edit == nil {
        return ""
    }

    return strings.trim_space(gd.get_text(edit))
}

// Repaint the player list from a roster, in its row order: the leader
// marked with a crown icon, the local player marked "(you)", departed players "(away)",
// spectators "(watching)", a ready lamp on present players while the game
// counts them, and the ping once measured ("host" stands in for the
// authority's own seat, which has none). Call whenever the roster changes.
lobby_refresh :: proc(l: ^Lobby, roster: Roster) {
    lines := make([]string, len(roster.rows), context.temp_allocator)

    for row, i in roster.rows {
        lines[i] = lobby_row_text(row)
    }

    list_paint(l.rows_box, &l.rows, lines)
}

@(private = "file")
lobby_row_text :: proc(row: Roster_Row) -> string {
    crown := row.leader ? "\xF0\x9F\x91\x91 " : ""
    you := row.local ? "  (you)" : ""
    lamp := ""
    suffix := ""

    if row.watching {
        suffix = "  (watching)" // a seat in the room, not in the game
    } else if !row.present {
        suffix = "  (away)"
    } else {
        switch row.ready {
        case .Unknown:
        case .Waiting:
            lamp = "\xE2\x97\x8B " // hollow: not ready
        case .Ready:
            lamp = "\xE2\x97\x8F " // filled: ready
        }

        if row.ping_ms > 0 {
            suffix = fmt.tprintf("  %dms", row.ping_ms)
        } else if row.host {
            suffix = "  host"
        }
    }

    return fmt.tprintf("%s%s%s%s%s", lamp, crown, row.name, you, suffix)
}
