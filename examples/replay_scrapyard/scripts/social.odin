package replay_scrapyard

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import co "godot:replay/comms"
import lb "godot:replay/lobby"
import game "../shared/game"
import flow "../shared/flow"
import inputgd "godot:replay/godot/input"
import rui "godot:replay/godot/ui"
import gui "godot:ui"

Scrap_Social :: struct {
    comms: co.Comms,
    chat: gui.Chat, // the chat box adopted from Chat Scene
    notice: gd.Label, // the chat box's Notice: why a message or ping was not sent
    revision: u64, // the comms history serial the chat box shows
    news_ready: bool,
    news_scope: co.Scope,
    news_tick, news_gaps: u64,
    news_state: flow.News_State,
    news: [64]co.Payload,
    news_count: int,
    pings: [32]Ping_Rig,
    ping_scope: co.Scope,
    ping_received, ping_rejected: u64,
}

// Adopt the chat box (Chat Scene) under the UI layer as UI/Chat, just above
// the shop so the menu and its veil still cover it.
social_ready :: proc(self: ^ReplayScrapyard) -> bool {
    s := &self.social

    if !co.init(&s.comms) {
        return false
    }

    layer := gd.get_node(self.owner, "UI")
    chat, report := gui.chat_adopt(layer, self.chat_scene)

    if report.count > 0 {
        gui.report_binding_error(&report)
        return false
    }

    s.chat = chat
    s.notice = gd.get_node_as(s.chat.root, "Notice", gd.Label)

    if s.notice == nil {
        gd.error("Scrapyard: the Chat Scene needs a Notice label beside Lines and Input")
        return false
    }

    gd.node_move_child(layer, s.chat.root, gd.Int(gd.node_get_index(self.shop, false) + 1))
    inputgd.bind_key("rsy_chat", .Enter)
    inputgd.bind_mouse("rsy_ping", .Middle)
    self.ping_root = gd.new_node2d()
    scenery_name(self.ping_root, "Pings")
    gd.add_child(self.world_node, self.ping_root)
    gd.connect_to(s.chat.input, "text_submitted", self.owner, "on_chat")
    return true
}

// The chat keys, once per frame: Enter opens the talk box when this player
// may speak and the menu is closed, and Escape leaves it, keeping the draft
// and the menu closed. Returns whether the keyboard belongs to the chat box:
// gameplay keys wait while the simulation runs on.
social_input :: proc(self: ^ReplayScrapyard) -> bool {
    if self.menu_input_guard {
        return true
    }

    s := &self.social
    return gui.chat_keys(&s.chat, "rsy_chat", "ui_cancel", !self.menu_open && s.comms.enabled)
}

// Whether the keyboard is in the chat box now: pings and shop keys wait.
social_typing :: proc(self: ^ReplayScrapyard) -> bool {
    return gui.chat_typing(&self.social.chat)
}

social_close :: proc(self: ^ReplayScrapyard) {
    gui.chat_destroy(&self.social.chat)
    co.destroy(&self.social.comms)
}

social_wants_mouse :: proc(self: ^ReplayScrapyard) -> bool {
    panel := self.social.chat.root

    if !gd.canvas_item_is_visible_in_tree(panel) {
        return false
    }

    point := gd.canvas_item_get_local_mouse_position(panel)
    size := gd.control_get_size(panel)
    return point.x >= 0 && point.y >= 0 && point.x <= size.x && point.y <= size.y
}

@(gd_method)
replay_scrapyard_on_chat :: proc(self: ^ReplayScrapyard, text: string) {
    s := &self.social

    if result := co.say(&s.comms, text); result != .None {
        gd.set_text(s.notice, fmt.tprintf("Chat not sent: %v", result))
        return
    }

    gui.chat_sent(&s.chat)
    gd.set_text(s.notice, "")
}

social_news_flush :: proc(s: ^Scrap_Social) {
    for s.news_count > 0 {
        line := s.news[0]

        if co.system(&s.comms, string(line.text[:line.length])) != .None {
            return
        }

        s.news_count -= 1
        copy(s.news[:], s.news[1:s.news_count + 1])
    }
}

social_news :: proc(self: ^ReplayScrapyard) {
    s := &self.social

    if !self.session.authority || !s.comms.enabled {
        return
    }

    timeline := &self.session.server.timeline

    if !s.news_ready || s.news_scope != s.comms.scope {
        frame, ok := r.read(timeline, timeline.confirmed)

        if !ok {
            return
        }

        s.news_ready, s.news_scope, s.news_tick, s.news_state =
            true, s.comms.scope, frame.tick, flow.news_state(&frame.state)
        s.news_count = 0

        if self.room.ready && self.room.migrations > 0 {
            s.news[0], _ = co.text_payload("the keeper is gone — the yard has a new one", true)
            s.news_count = 1
        }
    }

    social_news_flush(s)

    // Reserve one complete tick batch before advancing its observation frontier.
    for _ in 0 ..< 32 {
        if s.news_tick >= timeline.confirmed || len(s.news) - s.news_count < flow.NEWS_BATCH {
            break
        }

        next := s.news_tick + 1
        frame, ok := r.read(timeline, next)

        if !ok {
            // Keep the owned fallback read separate: assigning a multi-result
            // full frame can lower to tens of thousands of scalar WASM locals.
            latest, available := r.read(timeline, timeline.confirmed)

            if !available {
                break
            }

            s.news[s.news_count], _ = co.text_payload("older yard updates were skipped while chat caught up", true)
            s.news_count += 1
            s.news_gaps += 1
            s.news_tick, s.news_state = latest.tick, flow.news_state(&latest.state)
            break
        }

        state := flow.news_state(&frame.state)
        lines, count := flow.news_lines(s.news_state, state)
        copy(s.news[s.news_count:], lines[:count])
        s.news_count += count
        s.news_state, s.news_tick = state, next
    }

    social_news_flush(s)
}

// Pump outside the simulation and even during fenced/reconnect frames.
social_frame :: proc(self: ^ReplayScrapyard) {
    s := &self.social
    frame, ok := rgd.session_authority_state(self.session)
    names: [game.SEATS]lb.Name

    if ok {
        for p, i in frame.state.players {
            names[i] = flow.news_name(p.profile.name, i + 1)
        }
    }

    observer_name: lb.Name

    if self.session.role == .Observer {
        value := gd.line_edit_get_text(self.name_edit)
        observer_name, _ = lb.name(gd.gd_string_to_odin(value))
        gd.free_string(value)
    }

    rgd.session_comms_frame(&s.comms, self.session, ok ? names[:] : nil, observer_name)
    social_news(self)

    for {
        receipt, found := co.poll_result(&s.comms)

        if !found {
            break
        }

        if receipt.result != .None {
            gd.set_text(
                s.notice,
                fmt.tprintf("%s not sent: %v", receipt.value.kind == .Marker ? "Ping" : "Message", receipt.result),
            )
            // Restore the failed text when the user has not begun another message.
            value := gd.line_edit_get_text(s.chat.input)
            defer gd.free_string(value)

            if receipt.value.kind == .Say && gd.string_length(&value) == 0 {
                gd.set_text(s.chat.input, string(receipt.value.text[:receipt.value.length]))
            }
        }
    }

    pings_frame(self, ok ? &frame.state : nil)
    gui.chat_show(&s.chat, s.comms.bound)
    gd.line_edit_set_editable(s.chat.input, s.comms.enabled && !self.menu_open)
    // The talk box stays left of the lobby and climbs above the shop counter
    // on a clear floor.
    width := f32(360)

    if gd.canvas_item_is_visible_in_tree(self.lobby) {
        width = min(width, max(f32(120), gd.control_get_global_rect(self.lobby).position.x - 16))
    }

    gd.control_set_offset(s.chat.root, .Right, gd.Float(8 + width))
    climb := ok && frame.state.stage == .Clear ? gd.control_get_size(self.shop).y + 30 : f32(0)
    gd.control_set_offset(s.chat.root, .Top, gd.Float(-174 - climb))
    gd.control_set_offset(s.chat.root, .Bottom, gd.Float(-30 - climb))

    if s.revision != s.comms.history_serial {
        lines := rui.chat_lines(&s.comms)

        // A player's line without a stamped name reads as the runner's number.
        for &line, i in lines {
            entry := &s.comms.lines[i]

            if !line.system && entry.name.length == 0 && entry.seat != r.NO_SEAT {
                line.name = fmt.tprintf("runner %d", r.seat_number(entry.seat))
            }
        }

        gui.chat_refresh(&s.chat, lines)
        s.revision = s.comms.history_serial
    }
}

@(gd_method)
replay_scrapyard_chat_probe :: proc(self: ^ReplayScrapyard, key: string) -> gd.Int {
    s := &self.social

    switch key {
    case "ready":
        return gd.Int(s.comms.enabled)
    case "named_observer":
        return gd.Int(s.comms.local.spectator && s.comms.local.observer_name_allowed)
    case "lines":
        return gd.Int(s.comms.line_count)
    case "pending":
        return gd.Int(s.comms.pending_count)
    case "rejected":
        return gd.Int(s.comms.rejected)
    case "sequence":
        return gd.Int(s.comms.last_id.sequence)
    case "history_serial":
        return gd.Int(s.comms.history_serial)
    case "display_revision":
        return gd.Int(s.revision)
    case "scope_drops":
        return gd.Int(s.comms.scope_drops)
    case "duplicates":
        return gd.Int(s.comms.duplicates)
    case "result":
        return gd.Int(s.comms.last_result)
    case "outbox":
        count := 0

        for peer in s.comms.peers {
            count += peer.count
        }

        return gd.Int(count)
    case "news_gaps":
        return gd.Int(s.news_gaps)
    case "typing":
        return gd.Int(social_typing(self))
    case "pings":
        return gd.Int(s.ping_received)
    case "ping_rejected":
        return gd.Int(s.ping_rejected)
    case "active_pings":
        count := 0

        for rig in s.pings {
            if rig.node != nil {
                count += 1
            }
        }

        return gd.Int(count)
    }

    return -1
}
