package cavecrawl_scripts

// Visual effects through kit/fx. The game keeps only these thin wrappers so
// run.sh still sees its CAVE_FX log lines (the library prints nothing; the
// game does). An entity with its own emitter, like the spelunker's pyre,
// authors it in its scene instead; these are for effects with no authored node.

import gd "godot:godot"
import kfx "godot:kit/fx"

// A one-shot spark burst at a world position, in `color` (parented to the
// world so it outlives despawns; kfx.bursts_frame in process frees the spent
// emitters).
fx_burst_at :: proc(self: ^CaveLobby, x, y: f32, color: gd.Color) {
    kfx.burst_at(&self.fx, self.boot.world, x, y, color)
    gd.print("CAVE_FX burst")
}

// Flash a victim `color` and let the Tween walk it back to white.
fx_flash :: proc(node: gd.Node, color: gd.Color) {
    if cast(rawptr)node == nil {
        return
    }

    kfx.flash(node, color)
    gd.print("CAVE_FX flash")
}
