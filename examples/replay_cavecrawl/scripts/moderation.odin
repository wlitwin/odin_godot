package replay_cavecrawl

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import lb "godot:replay/lobby"

Cave_Moderation :: struct {
    panel:            gd.Control,
    players:          gd.Option_Button,
    button:           gd.Base_Button,
    notice:           gd.Label,
    roster:           r.Seats,
    pending, removed: bool,
    names:            [4]lb.Name,
    bindings:         [4]net.Connection,
}

cave_moderation_ready :: proc(self: ^ReplayCave) {
    m := &self.moderation
    m.panel = gd.get_node_as(self.owner, "Lobby/Panel/Column/Moderation", gd.Control)
    m.players = gd.get_node_as(m.panel, "Players", gd.Option_Button)
    m.button = gd.get_node_as(m.panel, "Remove", gd.Base_Button)
    m.notice = gd.get_node_as(m.panel, "Notice", gd.Label)
    gd.connect_to(m.button, "pressed", self.owner, "on_remove_player")
}

// The roster's item ids are player numbers, counted from 1.
@(gd_method)
replay_cave_on_remove_player :: proc(self: ^ReplayCave) {
    chosen := gd.option_button_get_selected_id(self.moderation.players)

    if chosen > 0 && chosen <= 4 && self.session.authority {
        seat := r.Seat(chosen - 1)
        connection, live := net.server_seat_connection(&self.session.server, seat)

        if !live || connection != self.moderation.bindings[seat] {
            gd.set_text(self.moderation.notice, "The player connection changed. Select the player again.")
            return
        }

        replay_cave_kick(self, gd.Int(chosen))
    }
}

// Host operation, not a gameplay RPC available to guests. Room removal requires
// coordinator acknowledgment; direct sessions use their durable checkpoint ban.
// `player` counts from 1, as players are numbered on screen.
@(gd_method)
replay_cave_kick :: proc(self: ^ReplayCave, player: gd.Int) {
    if !self.ready ||
       !self.session.authority ||
       self.moderation.pending ||
       player < 1 ||
       player > 4 ||
       r.Seat(player - 1) == rgd.session_seat(self.session) {
        return
    }

    seat := r.Seat(player - 1)
    error := self.room.ready ? rgd.room_remove(&self.room, seat) : net.server_kick(&self.session.server, seat, true)

    if error != .None {
        gd.set_text(self.moderation.notice, fmt.tprintf("Could not remove player: %v", error))
        return
    }

    self.moderation.pending = self.room.ready
    gd.set_text(
        self.moderation.notice,
        self.room.ready ? "Removing player…" : "Player removed. Rejoining this session is blocked.",
    )
}

cave_moderation_removed :: proc(self: ^ReplayCave) -> bool {
    if !self.ready {
        return false
    }

    removed := self.room.ready && self.room.removed

    if !self.session.authority && self.session.client.phase == .Rejected {
        removed = removed || self.session.client.rejection == .Banned || self.session.client.rejection == .Removed
    }

    if !removed {
        return false
    }

    replay_cave_on_leave(self)
    self.moderation.removed = true
    gd.set_text(self.lobby_status, "You were removed from this party. Rejoining is blocked.")
    gd.print("REPLAY_CAVE_REMOVED")
    return true
}

cave_moderation_frame :: proc(self: ^ReplayCave) {
    m := &self.moderation
    available := self.ready && self.session.authority && (!self.room.ready || self.room.phase == .Hosting)
    gd.canvas_item_set_visible(m.panel, available)

    if !available {
        return
    }

    if m.pending && (self.room.removal.phase == .Removed || self.room.removal.phase == .Failed) {
        m.pending = false
        gd.set_text(
            m.notice,
            self.room.removal.phase == .Removed ? "Player removed. Rejoining this party is blocked." : "Removal could not be confirmed. Try again after reconnecting.",
        )
    }

    frame, ok := rgd.session_authority_state(self.session)

    if !ok {
        return
    }

    live_seats: r.Seats
    bindings: [4]net.Connection

    for seat in r.Seat(0) ..< 4 {
        connection, live := net.server_seat_connection(&self.session.server, seat)

        if live {
            live_seats += {seat}
            bindings[seat] = connection
        }
    }

    if live_seats != m.roster || m.names != frame.state.lobby.names || m.bindings != bindings {
        chosen := gd.option_button_get_selected_id(m.players)
        gd.option_button_clear(m.players)
        index := 0
        selected := 0
        names := frame.state.lobby.names

        for seat in live_seats {
            number := r.seat_number(seat)
            text := gd.new_string_odin(fmt.tprintf("%s (seat %d)", lb.text(&names[seat]), number))
            gd.option_button_add_item(m.players, text, gd.Int(number))
            gd.free_string(text)

            if chosen == i32(number) {
                selected = index
            }

            index += 1
        }

        if index > 0 {
            gd.option_button_select(m.players, gd.Int(selected))
        }

        m.roster, m.names, m.bindings = live_seats, frame.state.lobby.names, bindings
    }

    gd.base_button_set_disabled(m.button, m.pending || live_seats == {})
}
