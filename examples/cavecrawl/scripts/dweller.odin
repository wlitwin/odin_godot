//gd:extends Node2D
//gd:class Dweller
package cavecrawl_scripts

// A hostile cave dweller, showing Kit's NPC pattern: there is no special NPC
// machinery. It is an ordinary entity owned by the host player, so the host's
// AI step (host.odin) writes x/y the way any owner writes streamed fields, and
// every client interpolates the motion. Its mood is one replicated byte (every
// peer shows the same 🦇/😈/💨), and the same rocks that hit spelunkers hit
// it. The body is entities/dweller.tscn.

import gd "godot:godot"
import kai "godot:kit/ai"
import kcombat "godot:kit/combat"
import knet "godot:kit/net"

DWELLER_IDLE :: u8(0)
DWELLER_CHASE :: u8(1)
DWELLER_FLEE :: u8(2)

Dweller :: struct {
    owner:        gd.Node2d,
    glyph:        gd.Label `gd:"onready=Glyph"`,
    net_id:       knet.Net_Id,
    x, y:         f32 `gd:"owner"`, // the host owns it: the AI writes, clients interpolate
    hp:           i32 `gd:"replicate"`,
    state:        u8 `gd:"replicate"`, // its mood, on every screen
    predicted_hp: kcombat.Predicted_Hp, // local only: impacts seen here before the real hp arrives
    rx, ry:       f32, // scratch: where THIS screen draws it (see dweller_process)
}

dweller_process :: proc(self: ^Dweller, delta: f64) {
    // Interpolation smooths remote screens, but the authority's own screen is
    // only as smooth as the writer, and the AI writes x/y in 20 Hz tick steps.
    // So every screen moves the node toward the simulated position at the
    // dweller's own speed (plus slack so it never falls behind): on clients
    // this follows the already-smooth stream, and on the host it smooths out
    // the steps. Same approach as the rocks: simulate on ticks, draw on the
    // frame clock, with no role branch. (cave_place set rx/ry to the
    // simulated position when the dweller spawned.)
    glide := DWELLER_SPEED * f32(knet.DEFAULT_TICK_HZ) * 1.5 * f32(delta)
    p, _ := kai.step_toward({self.rx, self.ry, 0}, {self.x, self.y, 0}, glide)
    self.rx, self.ry = p.x, p.y
    gd.node2d_set_position(self.owner, {self.rx, self.ry})
    glyph := "\xF0\x9F\xA6\x87" // 🦇

    switch self.state {
    case DWELLER_CHASE:
        glyph = "\xF0\x9F\x98\x88" // 😈
    case DWELLER_FLEE:
        glyph = "\xF0\x9F\x92\xA8" // 💨
    }

    gd.set_text(self.glyph, glyph)
}
