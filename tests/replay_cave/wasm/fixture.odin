package replay_cave_wasm

import r "godot:replay"
import game "../../../examples/replay_cavecrawl/shared/cave"
import rgd "godot:replay/godot"

@(require) instantiate :: proc() {
    s: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)
    options := rgd.SESSION_OPTIONS
    options.network.hz = game.HZ
    rgd.session_open(&s, r.Frame(game.World){state = game.initial()}, game.model(), options)
    rgd.session_frame(&s, 0.05, game.Control{})
    rgd.session_issue(&s, game.Action{verb = .Take})
    rgd.session_close(&s)
}
