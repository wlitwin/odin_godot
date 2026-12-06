package cavecrawl_scripts

// Rock visuals drawn by each peer, so a throw feels instant: your screen's
// rock flies this frame, and the host's authoritative rock (the only kind that
// deals damage, see host.odin) is announced so every other screen draws it.
// kit/fx's tracer pool moves rocks and detects contact; this file supplies the
// game's part: where a rock starts (rock_fire), what it may hit (rock_targets)
// and what an impact shows (rock_impact: a predicted hp dip, sparks, a flash).

import gd "godot:godot"
import kboot "godot:kit/boot"
import kcombat "godot:kit/combat"
import kfx "godot:kit/fx"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:fmt"
import "core:math"

rock_fire :: proc(shooter: knet.Player_Id, origin: [2]f32, aim: [2]f32) -> (f: kcombat.Fire, ok: bool) {
    dx, dy := aim.x, aim.y
    n := math.sqrt(dx * dx + dy * dy)

    if n == 0 {
        return
    }

    return kcombat.Fire {
            shooter   = shooter,
            // The throw's own origin (the owner's position, leashed in
            // spelunker_throw and returned as the command's payload), not the
            // host's delayed copy of the shooter: the authoritative rock must
            // fly the same line the shooter's screen saw hit.
            origin    = {origin.x, origin.y, 0},
            vel       = {dx / n * ROCK_SPEED, dy / n * ROCK_SPEED, 0},
            ttl       = ROCK_TTL,
            kind      = FIRE_ROCK,
            predicted = true, // the shooter's screen drew its own at throw time, so the announcement skips it
        }, true
}

// A rock on THIS screen: a ● tracer in the kit/fx pool (no entity, no wire).
add_visual_rock :: proc(self: ^CaveLobby, f: kcombat.Fire) {
    kfx.tracer_add(&self.tracers, self.boot.world, f, "\xE2\x97\x8F", ksess.session_tick_hz(&self.ses))
}

// Host: a confirmed throw (spelunker_throw_then) launches the authoritative
// rock (the only kind that deals damage) and announces it. The announcement
// reaches every screen, the host's own included, except the shooter's, whose
// predicted visual already flew at throw time.
cave_launch_rock :: proc(self: ^CaveLobby, shooter: knet.Player_Id, origin: [2]f32, aim: [2]f32) {
    f, ok := rock_fire(shooter, origin, aim)

    if !ok {
        return
    }

    append(
        &self.flying,
        Cave_Rock{p = kcombat.Projectile{pos = f.origin, vel = f.vel, left = f.ttl}, shooter = shooter},
    )
    kcombat.fire_announce(&self.ses, f, TAG_FIRE)
}

// Every screen, the host's included (announcements are delivered locally
// too): a rock this screen has not drawn yet.
cave_on_fire :: proc(self: ^CaveLobby, f: kcombat.Fire) {
    add_visual_rock(self, f)
}

// Every peer, once per FRAME: kit/fx flies my screen's rocks and sweeps the
// same segments the host's tick sim does, just finer — contact lands on the
// frame the crossing happens, never after the authority's tick.
cave_visual_frame :: proc(self: ^CaveLobby, delta: f64) {
    kfx.tracers_frame(&self.tracers, delta, self, rock_targets, rock_impact)
}

// Who a shooter's rock may hit right now: everybody alive except the
// shooter's own avatar.
rock_targets :: proc(user: rawptr, shooter: knet.Player_Id) -> []kcombat.Target {
    self := cast(^CaveLobby)user
    targets := make([dynamic]kcombat.Target, context.temp_allocator)

    for id, sp in self.spelunkers {
        if id == self.avatar_of[shooter] || sp.hp <= 0 {
            continue
        }

        append(&targets, kcombat.Target{id = u32(id), pos = {sp.x, sp.y, 0}, radius = BODY_RADIUS})
    }

    for id, dw in self.dwellers {
        if dw.hp > 0 {
            append(&targets, kcombat.Target{id = u32(id), pos = {dw.x, dw.y, 0}, radius = BODY_RADIUS})
        }
    }

    return targets[:]
}

// An impact you see takes effect at once: a predicted hp dip (shown on top of
// the replicated field, never written to it), sparks at the victim, and a red
// flash fading back, all on the frame of visual contact with no round trip.
// If the host saw a miss, the dip disappears when the real hp arrives.
rock_impact :: proc(user: rawptr, hit: kfx.Tracer_Hit) {
    self := cast(^CaveLobby)user
    now := now_s()
    truth, view: i32

    if victim, is_sp := self.spelunkers[knet.Net_Id(hit.target)]; is_sp {
        truth = victim.hp
        kcombat.predicted_hp_note_hit(&victim.predicted_hp, victim.hp, ROCK_DMG, now)
        view = kcombat.predicted_hp_display(&victim.predicted_hp, victim.hp, now)
    } else if dw, is_dw := self.dwellers[knet.Net_Id(hit.target)]; is_dw {
        truth = dw.hp
        kcombat.predicted_hp_note_hit(&dw.predicted_hp, dw.hp, ROCK_DMG, now)
        view = kcombat.predicted_hp_display(&dw.predicted_hp, dw.hp, now)
    }

    fx_burst_at(self, hit.pos.x, hit.pos.y, {1, 0.9, 0.4, 1})
    victim_node, _ := kboot.boot_node(&self.boot, knet.Net_Id(hit.target))
    fx_flash(victim_node, {1, 0.35, 0.35, 1})
    refresh_hud(self)
    gd.print(fmt.tprintf("CAVE_IMPACT mine=%v view=%d truth=%d", hit.shooter == self.ses.me, view, truth))
}
