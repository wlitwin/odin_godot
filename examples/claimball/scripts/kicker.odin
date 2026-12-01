//gd:extends Node2D
//gd:class Kicker
package claimball

// A kicker, one player's avatar. It is a plain @(gd_tick), not `contested`, so
// only its owner predicts it; other peers watch it one interpolation delay
// behind, accurately, with no input echo. (Speedball marks kickers contested
// and echoes inputs instead.) psim.Mover moves it and psim.Cool holds the kick
// cooldown, so the tick only writes the velocity it wants. The kick itself is
// in the world pass in claimball.odin, because it changes another entity.

import gd "godot:godot"
import knet "godot:kit/net"
import psim "godot:play/sim"

Kicker :: struct {
    owner:   gd.Node2d,
    skin:    gd.Polygon2d `gd:"onready=Skin"`,
    net_id:  knet.Net_Id,
    run:     psim.Mover, // x/y/vx/vy become predicted fields through this embedded block
    kick:    psim.Cool, // the kick cooldown, predicted
    pid:     u8 `gd:"replicate"`,
    mine:    bool,
    painted: bool,
}

@(gd_input)

Kicker_Input :: struct {
    move:    [2]i8 `gd:"range=-1:1"`,
    buttons: u8 `gd:"mask=0x01"`,
}

BTN_KICK :: u8(1)

@(gd_tick)
kicker_tick :: proc(self: ^Kicker, input: Kicker_Input) {
    // Momentum, deliberately: velocity approaches the stick direction instead
    // of snapping to it. It gives the kicker a little weight, and it limits
    // how far a prediction made from a held input can go wrong when the input
    // changes, so a stop or turn is corrected smoothly instead of with a
    // pull-back. psim.Mover does the approach (accel = RUN_ACCEL, set at
    // spawn); this tick only writes the target velocity.
    dir := normalized({f32(input.move[0]), f32(input.move[1])})
    self.run.tx = dir.x * RUN_SPEED
    self.run.ty = dir.y * RUN_SPEED
}

kicker_process :: proc(self: ^Kicker, delta: f64) {
    if !self.painted && self.pid != 0 {
        self.painted = true
        gd.polygon2d_set_color(self.skin, peer_color(int(self.pid)))
    }

    gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.run.x, self.run.y})
}
