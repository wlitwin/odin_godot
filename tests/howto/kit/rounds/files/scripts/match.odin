//gd:extends Label
//gd:class Match
package hello_net

import "core:fmt"
import gd "godot:godot"
import knet "godot:kit/net"

Phase :: enum u8 {
    Playing = 0,
    Over    = 1,
}

// Everything about the round that must change together. One field means one
// change callback with the whole old and new value. A replicated struct may
// not contain hidden padding, so the last byte is spelled out.
Clock :: struct {
    round:    u16,
    seconds:  u16, // left in this phase
    phase:    Phase,
    reserved: u8,
}

// The state of the match: one entity, spawned once by the host. Its scene is
// the label that shows the clock.
Match :: struct {
    owner:  gd.Label,
    net_id: knet.Net_Id,
    clock:  Clock `gd:"replicate"`,
}

// The match, once it has reached this window.
match_now :: proc(game: ^HelloNet) -> (^Match, bool) {
    rows := match_all(&game.boot)

    if len(rows) == 0 {
        return nil, false
    }

    return rows[0].entity, true
}

// Runs on every window when the clock changes.
@(gd_hook)
match_clock_edge :: proc(self: ^Match, old, new: Clock) {
    match_show(self)
}

// Runs on every window when the match first appears there.
@(gd_hook)
match_born :: proc(game: ^HelloNet, self: ^Match, id: knet.Net_Id, owner: knet.Player_Id) {
    match_show(self)
}

match_show :: proc(self: ^Match) {
    clock := self.clock

    if clock.phase == .Playing {
        gd.set_text(self.owner, fmt.tprintf("Round %d   %d", clock.round, clock.seconds))
    } else {
        gd.set_text(self.owner, fmt.tprintf("Round %d is over", clock.round))
    }
}
