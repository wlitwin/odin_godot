//gd:extends Node2D
//gd:class CaveLevel
package cavecrawl_scripts

// The run's own small entity: which depth the party is on and how far the
// wave director has progressed. One per run, host-owned, spawned at Start.
// The host changes these replicated fields, and every peer (including drop-in
// joiners and resumed saves) reads campaign progress from the same
// replication that carries everything else. The body (entities/level.tscn) is
// also the depth readout in the corner; its position is set in the scene.

import gd "godot:godot"
import knet "godot:kit/net"
import "core:fmt"

Level :: struct {
    owner:        gd.Node2d,
    glyph:        gd.Label `gd:"onready=Glyph"`,
    net_id:       knet.Net_Id,
    depth:        u8 `gd:"replicate"`,
    revive_price: u16 `gd:"replicate"`,
    wave:         u8 `gd:"replicate"`, // the director's current wave — every peer reads campaign progress off this byte, ordered with the spawns it paces
    won:          u8 `gd:"replicate"`, // match state: 1 = the last floor fell. Every peer shows its end screen (and clears it on restart) from this one byte, carried by the same deltas that built the world
    seed:         u32 `gd:"replicate"`, // PROCGEN: the run's dice. Replicate the SEED, not the scenery — every peer grows identical decoration locally (see cave_scatter), zero wire bytes for the world it implies
}

level_process :: proc(self: ^Level, delta: f64) {
    gd.set_text(self.glyph, fmt.tprintf("depth %d", self.depth))
}
