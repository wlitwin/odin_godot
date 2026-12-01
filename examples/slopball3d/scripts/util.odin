package slopball3d

// ----------------------------------------------------------------------------
// util: shared constants and helpers for slopball3d. The file has no
// //gd:class line, so scriptgen generates nothing for it.
//
// The pitch lies in the XZ plane, Y up, floor at y=0: x runs goal to goal
// [0..PITCH_W], z runs sideline to sideline [0..PITCH_D]. All units are
// meters: the 2D slopball's pixel geometry divided by 40.
// ----------------------------------------------------------------------------

import gd "godot:godot"

PITCH_W :: f32(16) // goal line to goal line (x)
PITCH_D :: f32(9) // sideline to sideline (z)
BALL_REST_Y :: f32(0.2) // the ball's radius: where gravity parks it

// Normalize in the ground plane: steering is 2D even when the ball flies.
// Drops y, then calls gd.normalized3.
normalized_xz :: proc "contextless" (v: [3]f32) -> [3]f32 {
    return gd.normalized3({v.x, 0, v.z})
}
