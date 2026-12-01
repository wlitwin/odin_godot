package kit_ui

// The CHAT BOX: a bounded scrollback of chat log lines and a line to speak
// into, anchored in the bottom-left corner. Same contract as the lobby —
// kit/ui builds controls; the game (or its netcode layer) wires the input,
// sends what was typed and repaints when the log changes:
//
//     self.chat = kui.chat_make(self.owner)
//     gd.connect_to(cast(gd.Object)self.chat.input, "text_submitted", self.owner, "on_chat")
//     // on_chat(text): say(kui.chat_submit(&self.chat, text))
//     kui.chat_refresh(&self.chat, lines)   // whenever the log changes

import gd "godot:godot"
import binding "bindings"
import "core:fmt"

// Rows painted into a container or a Label; a RichTextLabel scrolls the whole log.
CHAT_SHOW :: 8

Chat :: struct {
    root:      gd.Control, // bottom-left VBox under the owner node
    lines_box: gd.Control, // a container of row Labels, or a text control (list_paint)
    input:     gd.Line_Edit,
    rows:      [dynamic]gd.Label, // reused across refreshes
}

// Build the chat box under `parent`. Call from ready(); show it when the
// session is up (chat with nobody wired is just a text box).
chat_make :: proc(parent: gd.Node) -> Chat {
    ch: Chat
    ch.root = cast(gd.Control)gd.new_v_box_container()
    gd.node_set_name(cast(gd.Node)ch.root, gd.new_string_name_cstring("Chat", true))
    gd.add_child(parent, cast(gd.Node)ch.root)
    // A bottom-LEFT column, not bottom-wide — the bottom edge is shared real
    // estate (prompt, legends). Pinned a strip above the edge; grow=Begin
    // means new lines push the box UP from that pinned bottom, the classic
    // chat shape. Offsets are anchor-relative, so it tracks window resizes.
    gd.control_set_anchors_preset(ch.root, .Preset_Bottom_Left, false)
    gd.control_set_v_grow_direction(ch.root, .Grow_Direction_Begin)
    gd.control_set_offset(ch.root, .Left, 8)
    gd.control_set_offset(ch.root, .Top, -30)
    gd.control_set_offset(ch.root, .Bottom, -30)

    ch.lines_box = cast(gd.Control)gd.new_v_box_container()
    gd.add_child(cast(gd.Node)ch.root, cast(gd.Node)ch.lines_box)

    ch.input = gd.new_line_edit()
    gd.set_string(cast(gd.Object)ch.input, "placeholder_text", "say something...")
    gd.control_set_custom_minimum_size(cast(gd.Control)ch.input, {240, 0})
    gd.add_child(cast(gd.Node)ch.root, cast(gd.Node)ch.input)
    return ch
}

// Validate while detached, then transfer the complete widget to its parent.
@(require_results)
chat_adopt :: proc(parent: gd.Node, scene: gd.Packed_Scene) -> (Chat, Binding_Report) {
    prepared, report := prepare_scenes(nil, scene, nil)
    defer prepared_destroy(&prepared)

    if report.count > 0 {
        return {}, report
    }

    if scene == nil {
        return chat_make(parent), {}
    }

    widget := prepared.widgets[.Chat]
    prepared.widgets[.Chat] = {}
    return chat_bind(parent, widget), {}
}

@(private)
chat_bind :: proc(parent: gd.Node, widget: binding.Result) -> Chat {
    ch := Chat {
        root      = cast(gd.Control)widget.root,
        lines_box = cast(gd.Control)widget.nodes[.Lines],
        input     = cast(gd.Line_Edit)widget.nodes[.Input],
    }
    list_literal(ch.lines_box)
    gd.add_child(parent, widget.root)
    return ch
}

chat_destroy :: proc(ch: ^Chat) {
    delete(ch.rows)
    ch^ = {}
    // The node tree itself belongs to the scene (freed with the owner).
}

chat_show :: proc(ch: ^Chat, visible: bool) {
    gd.set_bool(cast(gd.Object)ch.root, "visible", visible)
}

chat_clear_input :: proc(ch: ^Chat) {
    gd.set_string(cast(gd.Object)ch.input, "text", "")
}

// Repaint from the log, oldest line first: "name: text" for speech, "* text"
// for system lines. A RichTextLabel receives every line as plain text (it
// scrolls); a container or Label shows the last CHAT_SHOW. nil clears it.
chat_refresh :: proc(ch: ^Chat, lines: []Chat_Line) {
    shown := lines

    if !binding.is_class(cast(gd.Node)ch.lines_box, "RichTextLabel") {
        shown = lines[max(0, len(lines) - CHAT_SHOW):]
    }

    texts := make([]string, len(shown), context.temp_allocator)

    for line, i in shown {
        texts[i] = line.system ? fmt.tprintf("* %s", line.text) : fmt.tprintf("%s: %s", line.name, line.text)
    }

    list_paint(ch.lines_box, &ch.rows, texts)
}

// Is the keyboard IN the chat box right now? The predicate every game (and
// seven examples) re-derived as `gd.control_has_focus(boot.chat.input)` to
// gate its own hotkeys — movement, the held scoreboard, ability keys — off
// while typing.
chat_typing :: proc(ch: ^Chat) -> bool {
    return cast(rawptr)ch.input != nil && bool(gd.control_has_focus(cast(gd.Control)ch.input, false))
}

// The whole text_submitted handler, minus the sending: returns the submitted
// line (temp-allocated; "" when blank) for the caller to hand to its chat
// channel, and resets the box as chat_sent does.
chat_submit :: proc(ch: ^Chat, text: gd.String, sent: ^bool = nil) -> string {
    line := gd.gd_string_to_odin(text, context.temp_allocator)
    chat_sent(ch, sent)
    return line
}

// After a line went out: clear the box and PUT THE KEYS BACK ON THE WHEEL.
// The focus release is the part that gets forgotten: without it a keyboard
// player's WASD stays trapped in the chat box after every message. `sent`
// (the game's latch) stops the submitting Enter from immediately re-opening
// chat when the game binds Enter to "talk".
chat_sent :: proc(ch: ^Chat, sent: ^bool = nil) {
    chat_clear_input(ch)
    gd.control_release_focus(cast(gd.Control)ch.input)

    if sent != nil {
        sent^ = true
    }
}
