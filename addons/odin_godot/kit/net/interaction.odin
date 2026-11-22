package kit_net

import "core:math"

// Owned value for deliberately retrying the same use in the same game world.
// Target, action and seat are local bindings. Only declared context goes on the wire.
Interaction_Sample :: struct {
    target:   Net_Id,
    command:  Cmd_Id,
    by:       Player_Id,
    revision: u32,
    origin:   [3]f32,
}

interaction_origin_valid :: proc "contextless" (p: [3]f32) -> bool {
    for coordinate in p {
        if math.is_nan(coordinate) || math.is_inf(coordinate) {
            return false
        }
    }

    return true
}
