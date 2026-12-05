//gd:extends RigidBody2D
//gd:class Ball
package slopball

// The ball: a RigidBody2D replicated by play.Puppet. Its owner simulates it
// (bounce material, damping and so on); every other peer freezes its copy and
// moves it along the owner stream. The host gives ownership to the last player
// to touch it (host.odin), so the ball needs no commands. The score is a
// host-written `gd:"replicate"` field on the same entity whose pose a client
// may be streaming: `owner` fields go on the owner stream, the rest come from the host.

import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

// The scoreboard is one plain struct on purpose: replication compares and
// sends whole fields, so a goal that changes l and won together arrives as one
// edge. ball_score_edge (slopball.odin) receives the whole old and new values
// at once and announces the result once.
Score :: struct {
    l, r: u8, // goals by each team (LEFT defends left, scores right)
    won:  u8, // 0 = playing, 1/2 = that side took the match
}

Ball :: struct {
    owner:  gd.Rigid_Body2d,
    look:   gd.Node2d `gd:"onready=Look"`, // the drawn ball; play.Puppet smooths render errors on it
    net_id: knet.Net_Id,
    puppet: play.Puppet, // pose and velocity replicate through this embedded block
    score:  Score `gd:"replicate"`, // host-authoritative deltas on the client-streamed entity
}

// The body starts where the scene instanced it; the host's spawn fields (the
// kickoff spot) place it before any physics step runs.
ball_ready :: proc(self: ^Ball) {
    at := gd.node2d_get_position(self.owner)
    play.puppet_attach(&self.puppet, self.owner, at.x, at.y, skin = self.look)
}

ball_process :: proc(self: ^Ball, delta: f64) {
    play.puppet_frame(&self.puppet, f32(delta))
}
