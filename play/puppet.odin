package play

// play/puppet replicates engine physics for a RigidBody2D as an embeddable block.
// One peer simulates the body and every other peer follows it. Godot's solver
// cannot be rewound or reconciled, so a shared dynamic body has exactly one
// simulating peer: the entity's owner. The owner's solver is authoritative. After
// each step the block publishes the body's pose and velocity onto the owner
// stream, and every other peer freezes the body (kinematic, so it stays solid to
// the local scene) and moves it along the interpolated stream.
//
//   Ball :: struct {
//       owner:  gd.Rigid_Body2d,
//       net_id: knet.Net_Id,
//       puppet: play.Puppet,   // pose + velocity replicate through the embed
//   }
//
//   ball_ready:    play.puppet_attach(&self.puppet, self.owner, x, y)
//   ball_process:  play.puppet_frame(&self.puppet)          // every peer, every frame
//   Ev_Owner_Changed(id == ball): play.puppet_set_owned(&b.puppet, e.owner == ses.me)
//
// The game decides who owns the body, using ksess.session_set_owner from host code
// or a command hook: the last player to touch it (a ball), the carrier (a crate),
// the driver (a vehicle), or the host always (world debris). The handoff carries
// momentum: the new simulator seeds its body from the streamed pose and velocity,
// so a rolling ball keeps rolling. Remote screens snap across the handoff (the
// contract of the kit's Ev_Owner_Changed).
//
// The solver only balances what it simulates. Two peers' bodies never fight,
// because only one peer's solver ever has the body unfrozen. The cost is the
// usual one in this kit: a remote body is about one interpolation delay behind its
// simulator, and contacts against it resolve on the simulator's screen, not
// yours. CharacterBody2D avatars do not need this block: each peer already calls
// move_and_slide on only its own body and streams x and y like any owner field,
// and frozen kinematic remote bodies stay solid to them.

import gd "godot:godot"
import "core:math"

// The engine behavior this block hides: a RigidBody2D ignores writes to its node
// transform. Writes to a live body are overwritten by the physics server's next
// sync, and writes made while the body is frozen vanish when the freeze lifts (the
// server restores its own state). The symptom was a ball that snapped back to
// wherever this peer last simulated it, one possession stale, every time it became
// the simulator. Every pose the puppet imposes therefore goes through
// PhysicsServer2D.body_set_state; the node is written too, but only because the
// node is what gets drawn.
@(private = "file")
body_impose :: proc(body: gd.Rigid_Body2d, x, y, rot: f32) {
    gd.node2d_set_position(cast(gd.Node2d)body, {x, y})
    gd.node2d_set_rotation(cast(gd.Node2d)body, gd.Float(rot))
    c := math.cos(rot)
    sn := math.sin(rot)
    t := gd.Transform2d {
        x      = {c, sn},
        y      = {-sn, c},
        origin = {x, y},
    }
    v := gd.variant_from_transform2d(&t)
    defer gd.variant_destroy(&v)
    gd.physics_server2d_body_set_state(
        gd.singleton_physics_server2d(),
        gd.collision_object2d_get_rid(cast(gd.Collision_Object2d)body),
        .Body_State_Transform,
        v,
    )
}

// A cut must not smear: with the engine's physics interpolation on, a teleported
// body streaks between its last two physics states for a tick unless the
// interpolation history is reset at the jump.
@(private = "file")
body_cut :: proc(body: gd.Rigid_Body2d, x, y, rot: f32) {
    body_impose(body, x, y, rot)
    gd.node_reset_physics_interpolation(body)
}

@(private = "file")
body_impel :: proc(body: gd.Rigid_Body2d, vx, vy: f32) {
    vel := gd.Vector2{vx, vy}
    v := gd.variant_from_vector2(&vel)
    defer gd.variant_destroy(&v)
    gd.physics_server2d_body_set_state(
        gd.singleton_physics_server2d(),
        gd.collision_object2d_get_rid(cast(gd.Collision_Object2d)body),
        .Body_State_Linear_Velocity,
        v,
    )
}

Puppet :: struct {
    x, y:       f32 `gd:"owner,wire=f16"`, // continuous owner fields interpolate by default
    rot:        f32 `gd:"owner,snap,wire=f16"`, // snapped, never interpolated: an angle
    // interpolated componentwise sweeps the long way around the +-pi wrap,
    // which made a spinning ball's markings whip a full turn in one sample.
    vx, vy:     f32 `gd:"owner,wire=f16"`, // momentum, carried across ownership handoffs
    body:       gd.Rigid_Body2d, // the wrapped node; set at attach time, never on the wire
    skin:       gd.Node2d, // optional visual child; render-error smoothing moves it
    ox, oy:     f32, // the render error: the true position minus what was drawn, decaying to zero
    mine:       bool, // whether this peer is the simulator right now (set by puppet_set_owned)
    claimed:    bool, // predicted possession: simulating before the host has confirmed
    claim_left: f32, // seconds until an unconfirmed claim reverts
}

// Render-error smoothing: when authority snaps the body (a new simulator's seed, a
// handoff re-anchor), the body moves instantly because physics must run at the
// true position, but the drawn skin stays where it was and glides in over about
// 100 ms: the error offset decays while the skin is translated by it. Small hops
// disappear; deliberate cuts (kickoff teleports) still snap past PUPPET_CUT.
PUPPET_SMOOTH_MIN :: f32(6) // one-frame jumps under this are ordinary motion
PUPPET_CUT :: f32(90) // past this it is a teleport — smoothing a cut looks worse
PUPPET_DECAY :: f32(11) // error half-life ~63ms

@(private = "file")
puppet_absorb :: proc(p: ^Puppet, from_x, from_y, to_x, to_y: f32) {
    if cast(rawptr)p.skin == nil {
        return
    }

    jx := to_x - from_x
    jy := to_y - from_y
    d := math.abs(jx) + math.abs(jy)

    if d < PUPPET_SMOOTH_MIN || d > PUPPET_CUT {
        p.ox = 0
        p.oy = 0
        return
    }

    p.ox -= jx // the skin stays where the player last saw the ball...
    p.oy -= jy
}

@(private = "file")
puppet_skin_frame :: proc(p: ^Puppet, dt: f32) {
    if cast(rawptr)p.skin == nil {
        return
    }

    decay := math.exp(-dt * PUPPET_DECAY)
    p.ox *= decay
    p.oy *= decay

    if math.abs(p.ox) + math.abs(p.oy) < 0.5 {
        p.ox = 0
        p.oy = 0
    }

    // ...expressed in the body's local space (the body may spin under it).
    c := math.cos(-p.rot)
    sn := math.sin(-p.rot)
    gd.node2d_set_position(p.skin, {c * p.ox - sn * p.oy, sn * p.ox + c * p.oy})
}

// puppet_attach runs on every peer at spawn and wraps the body. Every peer starts as
// a watcher (frozen kinematic: solid to the local scene and moved by the stream);
// the first puppet_set_owned(true) wakes the simulator's solver.
puppet_attach :: proc(p: ^Puppet, body: gd.Rigid_Body2d, x, y: f32, skin: gd.Node2d = nil) {
    p.body = body
    p.skin = skin
    p.mine = false
    p.x = x
    p.y = y
    gd.rigid_body2d_set_freeze_mode(body, .Freeze_Mode_Kinematic)
    gd.rigid_body2d_set_freeze_enabled(body, true)
    body_impose(body, x, y, 0)
}

// puppet_claim is predicted possession: it takes over the simulation before the
// host confirms, on the frame your screen sees the touch. The solver wakes
// immediately (your touch responds with no delay); the entity's registered owner is
// unchanged, so this peer does not stream, and the flight stays private until the
// grant confirms it. There are three outcomes:
//   confirmed: Ev_Owner_Changed names you; the provisional flight becomes the
//              real one without a jump (puppet_set_owned skips the re-seed);
//   denied:    someone else is named; you freeze and snap back to their stream
//              (render-error smoothing glides the correction);
//   timed out: no ruling within `hold`; it reverts quietly in the same way.
puppet_claim :: proc(p: ^Puppet, hold: f32 = 0.6) {
    if p.mine || p.claimed || cast(rawptr)p.body == nil {
        return
    }

    p.claimed = true
    p.claim_left = hold
    gd.rigid_body2d_set_freeze_enabled(p.body, false)
    body_cut(p.body, p.x, p.y, p.rot)
    body_impel(p.body, p.vx, p.vy)
}

@(private = "file")
puppet_claim_revert :: proc(p: ^Puppet) {
    p.claimed = false
    gd.rigid_body2d_set_freeze_enabled(p.body, true)
    // The next glide snaps the body to the real owner's stream; the jump is
    // absorbed by the skin offset, so the wrong guess fades away.
}

// puppet_set_owned is the handoff: call it with `owner == ses.me` on
// Ev_Owner_Changed (and once after spawn or resynchronization). The new simulator
// unfreezes and seeds the solver from the streamed pose and velocity, so momentum
// carries over; a demoted simulator freezes and goes back to following the stream.
puppet_set_owned :: proc(p: ^Puppet, mine: bool) {
    if p.mine == mine {
        if !mine && p.claimed {
            puppet_claim_revert(p)
        } // the claim was denied before it was confirmed

        return
    }

    p.mine = mine

    if cast(rawptr)p.body == nil {
        return
    }

    if mine {
        if p.claimed {
            // The prediction was confirmed: the provisional flight is already the
            // freshest state there is, and re-seeding from the older streamed fields
            // would pull it backward. Just become the simulator.
            p.claimed = false
            return
        }

        // Unfreeze first: lifting the freeze restores the physics server's stored
        // state, so the seed must land on the live body or it is erased.
        was := gd.node2d_get_position(cast(gd.Node2d)p.body)
        gd.rigid_body2d_set_freeze_enabled(p.body, false)
        body_cut(p.body, p.x, p.y, p.rot)
        body_impel(p.body, p.vx, p.vy)
        puppet_absorb(p, was.x, was.y, p.x, p.y) // the seed hop glides in
    } else {
        p.claimed = false
        gd.rigid_body2d_set_freeze_enabled(p.body, true)
    }
}

// puppet_frame runs on every peer, every frame, after the solver has run. The
// simulator publishes the body onto the stream; watchers move the frozen body along
// the interpolated fields.
puppet_frame :: proc(p: ^Puppet, dt: f32 = 1.0 / 60) {
    if cast(rawptr)p.body == nil {
        return
    }

    if p.claimed {
        // Simulating before confirmation: the body is ours, but the fields are not.
        // They keep tracking the registered owner's stream, held ready for the snap
        // back if the claim is denied. Publish nothing, impose nothing, watch the clock.
        p.claim_left -= dt

        if p.claim_left <= 0 {
            puppet_claim_revert(p)
        }

        puppet_skin_frame(p, dt)
        return
    }

    if p.mine {
        pos := gd.node2d_get_position(cast(gd.Node2d)p.body)
        vel := gd.rigid_body2d_get_linear_velocity(p.body)
        p.x = pos.x
        p.y = pos.y
        p.rot = f32(gd.node2d_get_rotation(cast(gd.Node2d)p.body))
        p.vx = vel.x
        p.vy = vel.y
    } else {
        // The physics server write matters here too: a node-only move leaves the
        // physics body at its old position, so your avatar would collide with an
        // invisible ball while the drawn one slides elsewhere.
        was := gd.node2d_get_position(cast(gd.Node2d)p.body)
        body_impose(p.body, p.x, p.y, p.rot)
        puppet_absorb(p, was.x, was.y, p.x, p.y) // handoff re-anchors glide in
    }

    puppet_skin_frame(p, dt)
}

// puppet_born is called when the body has just been instanced (with the scene's
// default pose) and the fields have just arrived (Ev_Spawned). It puts the body on
// the fields with no glide. Call it from `<game>_entity_spawned`, before
// puppet_set_owned. Without it, a watcher's body sits at the origin until its first
// puppet_frame, which for a body born mid-frame (a host-step spawn, or an arrival
// under an injected delay; Godot runs no _process on a node added during the
// _process pass) is the next frame: one rendered frame in the corner, then a cut.
puppet_born :: proc(p: ^Puppet) {
    if cast(rawptr)p.body == nil {
        return
    }

    body_cut(p.body, p.x, p.y, p.rot)
    p.ox = 0 // born is a cut: there is nothing to glide from
    p.oy = 0
}

// puppet_place is called by the simulator to teleport the body (kickoff, round
// reset). Pair it with ksess.session_teleport(id) on the same frame so remote
// interpolation snaps to the new spot instead of sliding across the pitch.
puppet_place :: proc(p: ^Puppet, x, y: f32, vx: f32 = 0, vy: f32 = 0) {
    p.x = x
    p.y = y
    p.rot = 0
    p.vx = vx
    p.vy = vy

    if cast(rawptr)p.body == nil {
        return
    }

    body_cut(p.body, x, y, 0)

    if p.mine {
        body_impel(p.body, vx, vy)
    }

    p.ox = 0 // a placement is a cut: never glide across a kickoff
    p.oy = 0
}

// puppet_shove is the simulator's impulse call (a kick, a blast). A claimed body
// counts: a predicted possession must kick like a real one, or the touch that the
// prediction gave you would still wait for the host. It does nothing on watchers.
puppet_shove :: proc(p: ^Puppet, ix, iy: f32) {
    if (!p.mine && !p.claimed) || cast(rawptr)p.body == nil {
        return
    }

    gd.rigid_body2d_apply_central_impulse(p.body, {ix, iy})
}
