package play

// play/puppet3d is play.Puppet's 3D counterpart, for a RigidBody3D: one owner
// simulates the body and every other screen follows it. The contract is the same
// (simulator seeding, render-error smoothing, cuts, predicted possession); see
// puppet.odin for the full design. This file documents only where the third
// dimension differs.
//
//   Ball :: struct {
//       owner:  gd.Rigid_Body3d,
//       net_id: knet.Net_Id,
//       puppet: play.Puppet3,   // pose + velocities replicate through the embed
//   }
//
//   ball_ready:    play.puppet3_attach(&self.puppet, self.owner, {x, y, z})
//   ball_process:  play.puppet3_frame(&self.puppet)          // every peer, every frame
//   Ev_Owner_Changed(id == ball): play.puppet3_set_owned(&b.puppet, e.owner == ses.me)
//
// What 3D changes:
//   * Rotation is a quaternion, and unlike the 2D block it can be interpolated: the
//     stream layer's .Quat lerp (a hemisphere-safe normalized lerp) is the correct
//     blend, so watchers see a tumbling body turn smoothly instead of stepping.
//   * Angular velocity also crosses the handoff. 2D can leave it out (a scalar spin
//     on a circle is cosmetic), but a 3D ball's tumble is its rolling contact, and a
//     handoff that dropped it would visibly skid.
//   * Distances are in meters: the smoothing thresholds below assume human-scale
//     worlds (a pitch about 16 m long), 1/40th of the 2D pixel constants.

import gd "godot:godot"
import "core:math"

// The engine behavior is the same in 3D: a RigidBody3D ignores writes to its node
// transform (a live body's are overwritten at the physics server's next sync, and a
// frozen body's are erased when the freeze lifts). Every imposed pose goes through
// PhysicsServer3D body_set_state; the node is written too, but only because the node
// is what gets drawn. The node write happens first so that its transform (position
// and quaternion, one source of truth) is what the server receives.
@(private = "file")
body3_impose :: proc(body: gd.Rigid_Body3d, pos: [3]f32, rot: gd.Quaternion) {
    n := cast(gd.Node3d)body
    gd.node3d_set_position(n, pos)
    gd.node3d_set_quaternion(n, rot)
    t := gd.node3d_get_transform(n)
    v := gd.variant_from_transform3d(&t)
    defer gd.variant_destroy(&v)
    gd.physics_server3d_body_set_state(
        gd.singleton_physics_server3d(),
        gd.collision_object3d_get_rid(cast(gd.Collision_Object3d)body),
        .Body_State_Transform,
        v,
    )
}

@(private = "file")
body3_cut :: proc(body: gd.Rigid_Body3d, pos: [3]f32, rot: gd.Quaternion) {
    body3_impose(body, pos, rot)
    gd.node_reset_physics_interpolation(body)
}

@(private = "file")
body3_impel :: proc(body: gd.Rigid_Body3d, vel, avel: [3]f32) {
    rid := gd.collision_object3d_get_rid(cast(gd.Collision_Object3d)body)
    srv := gd.singleton_physics_server3d()
    lv := gd.Vector3(vel)
    linear := gd.variant_from_vector3(&lv)
    defer gd.variant_destroy(&linear)
    gd.physics_server3d_body_set_state(srv, rid, .Body_State_Linear_Velocity, linear)
    av := gd.Vector3(avel)
    angular := gd.variant_from_vector3(&av)
    defer gd.variant_destroy(&angular)
    gd.physics_server3d_body_set_state(srv, rid, .Body_State_Angular_Velocity, angular)
}

@(private = "file")
QUAT3_ID :: quaternion(w = f32(1), x = 0, y = 0, z = 0)

Puppet3 :: struct {
    pos:        [3]f32 `gd:"owner,wire=f16"`, // continuous owner fields interpolate by default
    rot:        gd.Quaternion `gd:"owner"`, // .Quat nlerp: 3D rotation interpolates correctly
    vel:        [3]f32 `gd:"owner,wire=f16"`, // momentum, carried across ownership handoffs
    avel:       [3]f32 `gd:"owner,wire=f16"`, // tumble: the rolling contact must also cross the handoff
    body:       gd.Rigid_Body3d, // the wrapped node; set at attach time, never on the wire
    skin:       gd.Node3d, // optional visual child; render-error smoothing moves it
    off:        [3]f32, // the render error: the true position minus what was drawn, decaying to zero
    mine:       bool, // whether this peer is the simulator right now (set by puppet3_set_owned)
    claimed:    bool, // predicted possession: simulating before the host has confirmed
    claim_left: f32, // seconds until an unconfirmed claim reverts
}

// Meters (the 2D pixel thresholds divided by 40: a pitch about 16 m long against one 640 px long).
PUPPET3_SMOOTH_MIN :: f32(0.15) // one-frame jumps under this are ordinary motion
PUPPET3_CUT :: f32(2.25) // past this it is a teleport; smoothing a cut looks worse
PUPPET3_DECAY :: f32(11) // error half-life ~63ms

@(private = "file")
puppet3_absorb :: proc(p: ^Puppet3, from, to: [3]f32) {
    if cast(rawptr)p.skin == nil {
        return
    }

    j := to - from
    d := math.abs(j.x) + math.abs(j.y) + math.abs(j.z)

    if d < PUPPET3_SMOOTH_MIN || d > PUPPET3_CUT {
        p.off = {}
        return
    }

    p.off -= j // the skin stays where the player last saw the body...
}

// ...expressed in the body's local space (the body tumbles under it): the
// world-space error is rotated by the inverse rotation before it is added to the
// skin's local position.
@(private = "file")
quat3_unspin :: proc "contextless" (q: gd.Quaternion, v: [3]f32) -> [3]f32 {
    c := transmute([4]f32)q
    x, y, z, w := -c[0], -c[1], -c[2], c[3] // conjugate: rotate by q⁻¹
    tx := 2 * (y * v.z - z * v.y)
    ty := 2 * (z * v.x - x * v.z)
    tz := 2 * (x * v.y - y * v.x)
    return {v.x + w * tx + (y * tz - z * ty), v.y + w * ty + (z * tx - x * tz), v.z + w * tz + (x * ty - y * tx)}
}

@(private = "file")
puppet3_skin_frame :: proc(p: ^Puppet3, dt: f32) {
    if cast(rawptr)p.skin == nil {
        return
    }

    decay := math.exp(-dt * PUPPET3_DECAY)
    p.off *= decay

    if math.abs(p.off.x) + math.abs(p.off.y) + math.abs(p.off.z) < 0.0125 {
        p.off = {}
    }

    gd.node3d_set_position(p.skin, quat3_unspin(p.rot, p.off))
}

// puppet3_attach runs on every peer at spawn and wraps the body. Every peer starts
// as a watcher (frozen kinematic: solid to the local scene and moved by the stream);
// the first puppet3_set_owned(true) wakes the simulator's solver.
puppet3_attach :: proc(p: ^Puppet3, body: gd.Rigid_Body3d, pos: [3]f32, skin: gd.Node3d = nil) {
    p.body = body
    p.skin = skin
    p.mine = false
    p.pos = pos
    p.rot = QUAT3_ID
    gd.rigid_body3d_set_freeze_mode(body, .Freeze_Mode_Kinematic)
    gd.rigid_body3d_set_freeze_enabled(body, true)
    body3_impose(body, pos, QUAT3_ID)
}

// puppet3_claim is predicted possession, with the same three outcomes as the 2D
// block: confirmed (no jump), denied (freeze, then a smoothed snap to the real
// stream) and timed out (it reverts quietly in the same way).
puppet3_claim :: proc(p: ^Puppet3, hold: f32 = 0.6) {
    if p.mine || p.claimed || cast(rawptr)p.body == nil {
        return
    }

    p.claimed = true
    p.claim_left = hold
    gd.rigid_body3d_set_freeze_enabled(p.body, false)
    body3_cut(p.body, p.pos, p.rot)
    body3_impel(p.body, p.vel, p.avel)
}

@(private = "file")
puppet3_claim_revert :: proc(p: ^Puppet3) {
    p.claimed = false
    gd.rigid_body3d_set_freeze_enabled(p.body, true)
    // The next glide snaps the body to the real owner's stream; the jump is
    // absorbed by the skin offset, so the wrong guess fades away.
}

// puppet3_set_owned is the handoff: call it with `owner == ses.me` on
// Ev_Owner_Changed (and once after spawn or resynchronization). The new simulator
// unfreezes and seeds the solver from the streamed pose and both velocities, so
// momentum and tumble carry over; a demoted simulator freezes and goes back to
// following the stream.
puppet3_set_owned :: proc(p: ^Puppet3, mine: bool) {
    if p.mine == mine {
        if !mine && p.claimed {
            puppet3_claim_revert(p)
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
        was := gd.node3d_get_position(cast(gd.Node3d)p.body)
        gd.rigid_body3d_set_freeze_enabled(p.body, false)
        body3_cut(p.body, p.pos, p.rot)
        body3_impel(p.body, p.vel, p.avel)
        puppet3_absorb(p, was, p.pos) // the seed hop glides in
    } else {
        p.claimed = false
        gd.rigid_body3d_set_freeze_enabled(p.body, true)
    }
}

// puppet3_born is called when the body has just been instanced (with the scene's
// default pose) and the fields have just arrived (Ev_Spawned). It puts the body on
// the fields with no glide (see puppet_born). Call it from `<game>_entity_spawned`,
// before puppet3_set_owned.
puppet3_born :: proc(p: ^Puppet3) {
    if cast(rawptr)p.body == nil {
        return
    }

    body3_cut(p.body, p.pos, p.rot)
    p.off = {} // born is a cut: there is nothing to glide from
}

// puppet3_frame runs on every peer, every frame, after the solver has run. The
// simulator publishes the body onto the stream; watchers move the frozen body along
// the interpolated fields.
puppet3_frame :: proc(p: ^Puppet3, dt: f32 = 1.0 / 60) {
    if cast(rawptr)p.body == nil {
        return
    }

    if p.claimed {
        // Simulating before confirmation: the body is ours, but the fields are not.
        // They keep tracking the registered owner's stream, held ready for the snap
        // back if the claim is denied. Publish nothing, impose nothing, watch the clock.
        p.claim_left -= dt

        if p.claim_left <= 0 {
            puppet3_claim_revert(p)
        }

        puppet3_skin_frame(p, dt)
        return
    }

    if p.mine {
        n := cast(gd.Node3d)p.body
        p.pos = gd.node3d_get_position(n)
        p.rot = gd.node3d_get_quaternion(n)
        p.vel = gd.rigid_body3d_get_linear_velocity(p.body)
        p.avel = gd.rigid_body3d_get_angular_velocity(p.body)
    } else {
        // The physics server write matters here too: a node-only move leaves the
        // physics body at its old position, so your avatar would collide with an
        // invisible body while the drawn one slides elsewhere.
        was := gd.node3d_get_position(cast(gd.Node3d)p.body)
        body3_impose(p.body, p.pos, p.rot)
        puppet3_absorb(p, was, p.pos) // handoff re-anchors glide in
    }

    puppet3_skin_frame(p, dt)
}

// puppet3_place is called by the simulator to teleport the body (kickoff, round
// reset). Pair it with ksess.session_teleport(id) on the same frame so remote
// interpolation snaps to the new spot instead of sliding across the pitch.
puppet3_place :: proc(p: ^Puppet3, pos: [3]f32, vel: [3]f32 = {}) {
    p.pos = pos
    p.rot = QUAT3_ID
    p.vel = vel
    p.avel = {}

    if cast(rawptr)p.body == nil {
        return
    }

    body3_cut(p.body, pos, QUAT3_ID)

    if p.mine {
        body3_impel(p.body, vel, {})
    }

    p.off = {} // a placement is a cut: never glide across a kickoff
}

// puppet3_shove is the simulator's impulse call (a kick, a blast). A claimed body
// counts: a predicted possession must kick like a real one, or the touch that the
// prediction gave you would still wait for the host. It does nothing on watchers.
puppet3_shove :: proc(p: ^Puppet3, imp: [3]f32) {
    if (!p.mine && !p.claimed) || cast(rawptr)p.body == nil {
        return
    }

    gd.rigid_body3d_apply_central_impulse(p.body, gd.Vector3(imp))
}
