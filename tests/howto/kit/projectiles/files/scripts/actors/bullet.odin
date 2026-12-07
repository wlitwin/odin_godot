//gd:extends Node2D
//gd:class Bullet
package hello_net_entities

import gd "godot:godot"
import knet "godot:kit/net"

// A bullet in flight. Its fields say where and when it was fired and how fast
// it travels. They never change, so nothing is sent after the spawn: every
// window works out where the bullet is from these values and the shared clock.
Bullet :: struct {
    owner:    gd.Node2d,
    net_id:   knet.Net_Id,
    from:     [2]f32 `gd:"replicate"`, // where it left the shooter
    velocity: [2]f32 `gd:"replicate"`, // pixels per second
    fired_at: f64 `gd:"replicate"`, // on the session's shared clock, in seconds
    shooter:  u8 `gd:"replicate"`, // the seat that fired it; a bullet does not hit its shooter
}

// Where the bullet is at `time` on the shared clock.
bullet_at :: proc(self: ^Bullet, time: f64) -> [2]f32 {
    return self.from + self.velocity * f32(time - self.fired_at)
}
