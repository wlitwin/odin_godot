//gd:extends RigidBody3D
//gd:class Ball3
package slopball3d

// The ball: a RigidBody3D under gravity, replicated by play.Puppet3. Its owner
// simulates it (bounce, damping, gravity, spin); every other peer freezes its
// copy and moves it along the owner stream, position and rotation, so a
// spinning lofted ball turns smoothly on every screen. The host gives ownership
// to the last player to touch it (host.odin). The score is a host-written
// `gd:"replicate"` field on the same entity whose pose a client may stream.

import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

// The scoreboard is one plain struct: replication compares and sends whole
// fields, so a goal that changes l and won together arrives as one edge, and
// ball3_score_edge (slopball3d.odin) announces it once.
Score :: struct {
    l, r: u8, // goals by each team (LEFT defends left, scores right)
    won:  u8, // 0 = playing, 1/2 = that side took the match
}

Ball3 :: struct {
    owner:  gd.Rigid_Body3d,
    look:   gd.Node3d `gd:"onready=Look"`, // the drawn ball; play.Puppet3 smooths render errors on it
    net_id: knet.Net_Id,
    puppet: play.Puppet3, // pose and both velocities replicate through this embedded block
    score:  Score `gd:"replicate"`, // host-authoritative deltas on the client-streamed entity
}

ball3_ready :: proc(self: ^Ball3) {
    play.puppet3_attach(&self.puppet, self.owner, {PITCH_W / 2, BALL_REST_Y, PITCH_D / 2}, skin = self.look)
}

ball3_process :: proc(self: ^Ball3, delta: f64) {
    play.puppet3_frame(&self.puppet, f32(delta))
}
