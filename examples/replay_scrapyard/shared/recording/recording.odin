package scrap_recording

import diagnostic "godot:replay/diagnostic"
import game "../game"

// Manual replay revision for game rules plus the network batch adapter. Mutable
// catalogs, rules, RNG and authority hit history are already in the full world.
CONTEXT :: diagnostic.Recording_Context {
    content = game.CONTENT,
    build = 1,
    tick_hz = game.HZ,
}

Recording :: diagnostic.Recording(game.World, game.Batch, game.Net_Event)
