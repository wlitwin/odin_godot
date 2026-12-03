//gd:extends Node2D
//gd:class Bullet
package quickdraw

// A bullet: the lob's slow projectile and a predicted spawn. It leaves your
// muzzle at once as a client-predicted entity created from gunner_tick_fx, and
// is reconciled like your avatar; a round trip later the authority's spawn
// (from gunner_tick_then) arrives and takes over that same entity. It has no
// input and moves itself, so every peer predicts it exactly between batches.
// Splash is judged on the server where the bullet is, without rewind.

import "core:fmt"
import gd "godot:godot"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import ksim "godot:kit/sim"

Bullet :: struct {
    owner:   gd.Node2d,
    skin:    gd.Polygon2d `gd:"onready=Skin"`,
    net_id:  knet.Net_Id,

    // The predicted flight — server-simulated, client-predicted, reconciled.
    x, y:    f32 `gd:"predict,interp"`,
    vx, vy:  f32 `gd:"predict"`,
    life:    u16 `gd:"predict"`, // ticks of flight left; 0 = spent

    // Delta lane: who fired it (splash credit; never splashes its own shooter).
    pid:     u8 `gd:"replicate"`,
    painted: bool,
}

// The flight: pure predicted state, no input. A straight slow shot that ends
// when its life runs out or it leaves the arena. `landed` is a tick payload;
// it routes to the authority's splash below.
@(gd_tick)
bullet_tick :: proc(self: ^Bullet) -> (landed: bool) {
    if self.life == 0 {
        return
    }

    self.x += self.vx
    self.y += self.vy
    self.life -= 1

    if self.life == 0 ||
       self.x < ARENA_WALL ||
       self.x > ARENA_W - ARENA_WALL ||
       self.y < ARENA_WALL ||
       self.y > ARENA_H - ARENA_WALL {
        self.life = 0
        landed = true
    }

    return
}

// Authority only: the bullet has landed. Splash any gunner in reach (current
// server state, no rewind: a slow lob is meant to be dodgeable) and despawn it.
// The client's predicted copy stays at the landing point until the despawn
// reaches it.
@(gd_hook)
bullet_tick_then :: proc(g: ^Quickdraw, self: ^Bullet, by: knet.Player_Id, landed: bool) {
    if !landed {
        return
    }

    gd.print(fmt.tprintf("QD_LOB_LAND by=%d tick=%d x=%.1f y=%.1f", u64(by), ksim.lane_now(&g.lane), self.x, self.y))

    for tracked in gunner_all(&g.boot) {
        gun := tracked.entity
        vpid := tracked.owner

        if gun.hp <= 0 || u8(vpid) == self.pid {
            continue
        }

        dx := gun.x - self.x
        dy := gun.y - self.y

        if dx * dx + dy * dy > LOB_RADIUS * LOB_RADIUS {
            continue
        }

        gun.hp -= 1
        gd.print(fmt.tprintf("QD_LOB_HIT by=%d on=%d hp=%d", u64(by), u64(vpid), gun.hp))

        if gun.hp <= 0 {
            ksess.session_stat_add(&g.ses, by, g.kills_col, 1)
            ksess.session_stat_add(&g.ses, vpid, g.deaths_col, 1)
            append(&g.respawns, Respawn{id = tracked.id, at = ksim.lane_now(&g.lane) + RESPAWN_TICKS})
            gd.print(fmt.tprintf("QD_LOB_KILL by=%d on=%d", u64(by), u64(vpid)))
        }
    }

    _ = bullet_despawn(&g.boot, self)
}

bullet_process :: proc(self: ^Bullet, delta: f64) {
    if !self.painted && self.pid != 0 {
        self.painted = true
        gd.polygon2d_set_color(self.skin, peer_color(int(self.pid)))
    }

    gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.x, self.y})
}
