package ui

// The CHAT BOX: a bounded scrollback of chat log lines and a line to speak
// into, anchored in the bottom-left corner. Same contract as the lobby: this
// package builds controls; the game (or its netcode layer) wires the input,
// sends what was typed and repaints when the log changes:
//
//     self.chat = gui.chat_make(self.owner)
//     gd.connect_to(self.chat.input, "text_submitted", self.owner, "on_chat")
//     // on_chat(text): say(gui.chat_submit(&self.chat, text))
//     gui.chat_refresh(&self.chat, lines)   // whenever the log changes
//     typing := gui.chat_keys(&self.chat, "talk", "ui_cancel") // once per frame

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
    // A line was submitted this frame. chat_submit and chat_sent set it and
    // chat_keys clears it at the end of the frame, so the Enter that sent a
    // line does not open the box again when Enter is also the talk key.
    sent:      bool,
}

// Build the chat box under `parent`. Call from ready(); show it when the
// session is up (chat with nobody wired is just a text box).
chat_make :: proc(parent: gd.Node) -> Chat {
    ch: Chat
    ch.root = cast(gd.Control)gd.new_v_box_container()
    gd.node_set_name(ch.root, gd.new_string_name_cstring("Chat", true))
    gd.add_child(parent, ch.root)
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
    gd.add_child(ch.root, ch.lines_box)

    ch.input = gd.new_line_edit()
    gd.set_string(ch.input, "placeholder_text", "say something...")
    gd.control_set_custom_minimum_size(cast(gd.Control)ch.input, {240, 0})
    gd.add_child(ch.root, ch.input)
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
    gd.canvas_item_set_visible(ch.root, visible)
}

chat_clear_input :: proc(ch: ^Chat) {
    gd.set_text(ch.input, "")
}

// Repaint from the log, oldest line first: "name: text" for speech, "* text"
// for system lines. A RichTextLabel receives every line as plain text (it
// scrolls); a container or Label shows the last CHAT_SHOW. nil clears it.
chat_refresh :: proc(ch: ^Chat, lines: []Chat_Line) {
    shown := lines

    if !binding.is_class(ch.lines_box, "RichTextLabel") {
        shown = lines[max(0, len(lines) - CHAT_SHOW):]
    }

    texts := make([]string, len(shown), context.temp_allocator)

    for line, i in shown {
        texts[i] = line.system ? fmt.tprintf("* %s", line.text) : fmt.tprintf("%s: %s", line.name, line.text)
    }

    list_paint(ch.lines_box, &ch.rows, texts)
}

// Is the keyboard in the chat box right now? Gate gameplay keys (movement,
// the held scoreboard, ability keys) on it while the player types.
chat_typing :: proc(ch: ^Chat) -> bool {
    return cast(rawptr)ch.input != nil && bool(gd.control_has_focus(cast(gd.Control)ch.input, false))
}

// The whole text_submitted handler, minus the sending: returns the submitted
// line (temp-allocated; "" when blank) for the caller to hand to its chat
// channel, and resets the box as chat_sent does.
chat_submit :: proc(ch: ^Chat, text: gd.String) -> string {
    line := gd.gd_string_to_odin(text, context.temp_allocator)
    chat_sent(ch)
    return line
}

// After a line went out: clear the box and give the keyboard back to the
// game, so a keyboard player's movement keys do not stay in the chat box
// after every message. Also sets `sent` (see Chat.sent).
chat_sent :: proc(ch: ^Chat) {
    chat_clear_input(ch)
    gd.control_release_focus(cast(gd.Control)ch.input)
    ch.sent = true
}

// The chat box's keys, once per frame. `talk` (usually Enter) shows the box
// and puts the keyboard in it, unless `allowed` is false, the keyboard is
// already there, or a line was sent this frame (Chat.sent). `cancel`
// (usually Escape) gives the keyboard back while typing. "" skips a key.
// Returns whether the chat box has the keyboard this frame (it had it at
// frame start, a line was sent this frame, or `talk` just opened the box):
// gate gameplay keys on it.
chat_keys :: proc(ch: ^Chat, talk := "", cancel := "", allowed := true) -> (typing: bool) {
    focused := chat_typing(ch)
    typing = focused || ch.sent

    if cancel != "" && focused && gd.is_action_just_pressed(cancel) {
        gd.control_release_focus(cast(gd.Control)ch.input)
    }

    if talk != "" && allowed && !typing && gd.is_action_just_pressed(talk) {
        chat_show(ch, true)
        gd.control_grab_focus(cast(gd.Control)ch.input, false)
        typing = true
    }

    ch.sent = false
    return
}
