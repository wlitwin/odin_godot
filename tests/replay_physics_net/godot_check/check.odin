package replay_physics_godot_check

import rgd "godot:replay/godot"
import authority "godot:replay/authority"
import net "godot:replay/net"
import r "godot:replay"
import f "../fixture"

// Compile the concrete Session glue without calling engine singletons. Actual
// solver/transfer/handoff transactions are exercised in ../native.
Session :: rgd.Session(f.Game, f.Control, f.Action, f.Event, 2)

rejoin :: proc(session: ^Session, lease: ^authority.Lease) -> net.Error {
    return rgd.session_rejoin(session, lease)
}

open :: proc(
    session: ^Session,
    checkpoint: ^r.Complete_Checkpoint(f.Game, net.Net_Event(f.Event)),
    model: net.Model(f.Game, f.Control, f.Action, f.Event, 2),
    options: rgd.Session_Options,
) -> net.Error {
    return rgd.session_open_complete(session, checkpoint, model, options)
}
