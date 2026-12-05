package hello_game

import diagnostic "godot:replay/diagnostic"

// Manual replay contract revision of the step rules. Bump build when they
// change. The arena's walls travel inside every recorded World.
RECORDING_CONTEXT :: diagnostic.Recording_Context {
    content = 0x5245504c41594831,
    build   = 2,
    tick_hz = 60,
}

recording_input_valid :: proc(input: Input) -> bool {
    for control in input.players {
        if !control_valid(control) {
            return false
        }
    }

    return true
}

recording_model :: proc() -> diagnostic.Recording_Model(World, Input, Event) {
    return {step = timeline_step, state_valid = state_valid, input_valid = recording_input_valid}
}
