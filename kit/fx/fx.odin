package kit_fx

// kit/fx provides code-driven visual effects: one-shot particle bursts, hit-flash
// tweens and the projectile tracer pool (tracers.odin). There are no scene assets to
// install, and any script can call these. An entity that keeps its own emitter (a
// carried torch, a pyre) authors it in its scene instead.
//
// The package is 2D only: bursts are Cpu_Particles2d, floating text uses
// Control-positioned Labels, and the shipped appliers move a Node2d, so a 3D game
// supplies its own effects here. The exception is the shake trauma model, whose pure
// core (shake_tick and shake_sample) is independent of dimension: a 3D game ticks it
// once a frame and samples the rotation channels for its own Camera3d (see the shake
// section) instead of having no screen shake at all. The (x, y) arguments of the
// appliers reflect the 2D scope; the toolkit's [3]f32 position convention applies
// where the math is dimension-agnostic (combat, interact, ai), which this package's
// appliers deliberately are not.
//
// Two lifetimes, two shapes:
//   * flash — fire-and-forget: paint the node a color NOW, let a Tween walk
//     it back to white. The tween is owned by the node; if the node dies
//     mid-flash the tween dies with it. No bookkeeping.
//   * burst_at: a one-shot spark burst parented to the world (not the victim), so it
//     outlives despawns: a slain enemy's node is gone on the next frame, its ashes are
//     not. Spent emitters carry a time-to-live in a Bursts pool that the game owns;
//     call frame() once per frame to remove them.

import "core:math"
import "core:math/noise"
import gd "godot:godot"

BURST_TTL :: f32(0.8) // seconds a spent emitter node lingers before reaping

Burst :: struct {
    node: gd.Cpu_Particles2d,
    left: f32,
}

// The game owns one of these (a field on the script struct); destroy() on
// exit frees the tracking list (nodes belong to the scene tree).
Bursts :: struct {
    live: [dynamic]Burst,
}

bursts_destroy :: proc(fx: ^Bursts) {
    delete(fx.live)
    fx^ = {}
}

// The emitter itself: a configured one-shot spark burst under `parent` at a
// parent-relative position, already emitting. World-positioned bursts go
// through burst_at so they get reaped; this is the escape hatch for FX with
// a home of their own.
burst_node :: proc(parent: gd.Node, x, y: f32, color: gd.Color) -> gd.Cpu_Particles2d {
    p := gd.new_cpu_particles2d()
    gd.add_child(parent, p)
    gd.node2d_set_position(cast(gd.Node2d)p, {x, y})
    gd.cpu_particles2d_set_amount(p, 12)
    gd.cpu_particles2d_set_lifetime(p, 0.4)
    gd.cpu_particles2d_set_one_shot(p, true)
    gd.cpu_particles2d_set_explosiveness_ratio(p, 1.0) // all at once: a burst, not a stream
    gd.cpu_particles2d_set_spread(p, 180)
    gd.cpu_particles2d_set_param_min(p, .Param_Initial_Linear_Velocity, 40)
    gd.cpu_particles2d_set_param_max(p, .Param_Initial_Linear_Velocity, 90)
    gd.cpu_particles2d_set_color(p, color)
    gd.cpu_particles2d_set_emitting(p, true)
    return p
}

// A one-shot spark burst at a world position, in `color`, tracked for reaping.
burst_at :: proc(fx: ^Bursts, parent: gd.Node, x, y: f32, color: gd.Color) {
    p := burst_node(parent, x, y, color)
    append(&fx.live, Burst{node = p, left = BURST_TTL})
}

// Remove spent burst emitters (call once per frame from process). It is named like its
// pool siblings floats_frame, shake_frame and tracers_frame.
bursts_frame :: proc(fx: ^Bursts, delta: f64) {
    for i := 0; i < len(fx.live); {
        b := &fx.live[i]
        b.left -= f32(delta)

        if b.left <= 0 {
            gd.node_queue_free(b.node)
            unordered_remove(&fx.live, i)
            continue
        }

        i += 1
    }
}

// Flash a canvas item `color` and tween it back to white: the standard hit-feedback
// animation, from code. It sets the property and lets a Tween walk it back. It is
// nil-safe (a victim's node may already be gone).
flash :: proc(node: gd.Node, color: gd.Color) {
    if cast(rawptr)node == nil {
        return
    }

    gd.canvas_item_set_modulate(cast(gd.Canvas_Item)node, color)
    tw := gd.node_create_tween(node)
    defer gd.release_ref(tw)
    white := gd.Color{1, 1, 1, 1}
    v := gd.variant_from_color(&white)
    defer gd.variant_destroy(&v)
    // Caller-owned engine values, released after the call that consumes them (the
    // same rule as tracer_add). Creating them inline in the call chain would leak a
    // String and a NodePath for every flash.
    s := gd.new_string_cstring("modulate")
    defer gd.free_string(s)
    np := gd.new_node_path_string(s)
    defer gd.free_node_path(np)
    tweener := gd.tween_tween_property(tw, node, np, v, 0.3)
    gd.release_ref(tweener)
}

// Floating text.
//
// The "+2 wood" or "-14" number that pops off a spot and drifts up while fading is
// cheap to add and effective. It is pool-driven like Bursts: the game owns a Floats,
// calls floats_frame once per frame, and the labels animate and remove themselves.
// Parent them to the world, because they must outlive whatever they announce.

FLOAT_TTL :: f32(0.9) // seconds aloft
FLOAT_RISE :: f32(46) // px/s upward drift

Float :: struct {
    node: gd.Label,
    left: f32,
}

Floats :: struct {
    live: [dynamic]Float,
}

floats_destroy :: proc(fx: ^Floats) {
    delete(fx.live)
    fx^ = {}
}

// Pop `text` at a parent-relative position in `color`. The text is copied
// by the engine; temp-allocated text is fine.
float_text :: proc(fx: ^Floats, parent: gd.Node, x, y: f32, text: string, color := gd.Color{1, 1, 1, 1}) {
    l := gd.new_label()
    gd.set_text(l, text)
    gd.add_child(parent, l)
    gd.control_set_position(cast(gd.Control)l, {x, y}, false)
    gd.canvas_item_set_modulate(cast(gd.Canvas_Item)l, color)
    append(&fx.live, Float{node = l, left = FLOAT_TTL})
}

floats_frame :: proc(fx: ^Floats, delta: f64) {
    for i := 0; i < len(fx.live); {
        f := &fx.live[i]
        f.left -= f32(delta)

        if f.left <= 0 {
            gd.node_queue_free(f.node)
            unordered_remove(&fx.live, i)
            continue
        }

        pos := gd.control_get_position(cast(gd.Control)f.node)
        gd.control_set_position(cast(gd.Control)f.node, {pos.x, pos.y - FLOAT_RISE * f32(delta)}, false)
        t := f.left / FLOAT_TTL
        gd.canvas_item_set_modulate(cast(gd.Canvas_Item)f.node, {1, 1, 1, t < 0.6 ? t / 0.6 : 1})
        i += 1
    }
}

// Screen shake.
//
// This is the common trauma model of shake: impacts add trauma, trauma decays
// linearly, and the applied amplitude is trauma^exponent times a jitter, so small hits
// are subtle and big ones are strong, with no lingering wobble. The jitter is
// coherent (a continuous function of the model's clock, never per-frame random
// values): adjacent frames land near each other, so the shake pans instead of
// teleporting and slows correctly under Engine.time_scale (slow motion). Apply it to
// the boot stage and world containers (both are Node2D): they move together and every
// child moves with them.
//
//     kfx.shake_add(&self.shake, 0.3)                  // on impact
//     kfx.shake_frame(&self.shake, delta,              // once per frame
//         self.boot.stage, self.boot.world)
//
// The zero value gives the default feel: 7 px, trauma squared, 1.6 trauma per second,
// a pair of sine waves as noise, translation only. Every knob on Shake is optional
// (0 or nil means the default): `max_offset` for bigger hits, `exponent` for the
// response curve (3 stays quiet longer, then hits harder), `decay` for the settle
// time, `noise` to swap the driver (shake_noise_simplex is a band-limited upgrade),
// and `max_roll` for the rotation channel, which adds a lot of feel for little
// effort. A 2D camera reads offset and roll; a 3D camera mostly wants rotation and
// little or no translation:
// a 3D camera mostly wants rotation and little or no translation:
//
//     // 2D: offset + roll on a Camera2d (roll needs ignore_rotation=false)
//     ox, oy := kfx.shake_offset(&self.shake, delta)   // ticks the model
//     gd.camera2d_set_offset(cam, {ox, oy})
//     gd.node2d_set_rotation(cast(gd.Node2d)cam, f64(kfx.shake_roll(&self.shake)))
//
//     // 3D: rotation only, applied to the game's own Camera3d
//     kfx.shake_tick(&self.shake, delta)               // tick once...
//     roll, pitch, yaw := kfx.shake_angles(&self.shake) // ...then sample
//
// Tick exactly once per frame: shake_offset and shake_frame tick internally; the
// sampling procedures (shake_sample, shake_roll and shake_angles) never do. Pick one
// ticker per frame, shake_offset (2D) or shake_tick (3D), and sample the rest from it.

// A noise driver: a smooth value in [-1, 1] for `channel` at clock `t`.
// Must be coherent (continuous in t) — that is the whole point — and the
// channels must be mutually independent (x, y, and each rotation axis pull
// from different streams, or the shake collapses to a diagonal slide).
Shake_Noise :: #type proc(channel: int, t: f32) -> f32

// Channel indices for shake_sample. What a channel MEANS is the applier's
// choice: shake_offset reads X/Y in px, shake_roll/shake_angles read the
// rotation rows in radians.
SHAKE_X :: 0
SHAKE_Y :: 1
SHAKE_ROLL :: 2
SHAKE_PITCH :: 3
SHAKE_YAW :: 4

Shake :: struct {
    trauma:     f32, // 0..1
    t:          f32, // running clock driving the jitter
    // ---- knobs — the zero value of each keeps the kit default ----
    max_offset: f32, // px at full trauma            (0 → SHAKE_MAX)
    max_roll:   f32, // radians at full trauma       (0 → SHAKE_MAX_ROLL)
    decay:      f32, // trauma lost per second       (0 → SHAKE_DECAY)
    exponent:   f32, // amplitude = trauma^exponent  (0 → 2)
    noise:      Shake_Noise, // channel driver               (nil → shake_noise_sines)
}

// Add trauma, optionally capped per source. The cap prevents rapid fire from ratcheting
// up: a 0.25 kick every 0.15 s adds about 1.67 trauma per second against a decay of
// 1.6 per second, so sustained fire slowly climbs to a full hit. With a cap, each shot
// still adds fresh trauma but the sum can never go past the cap:
//
//     kfx.shake_add(&s.shake, 0.25, 0.35)   // rifle: holds ~0.35 under autofire
//     kfx.shake_add(&s.shake, 0.6)          // explosion: may go toward 1
//
// The outer max keeps a capped add from ever reducing trauma that a bigger event
// already added (a gunshot during an explosion does nothing, rather than damping it).
shake_add :: proc(s: ^Shake, amount: f32, cap: f32 = 1) {
    s.trauma = max(s.trauma, min(s.trauma + amount, cap))
}

SHAKE_DECAY :: f32(1.6) // trauma per second; a full hit settles in about 0.6 s
SHAKE_MAX :: f32(7) // px at trauma 1
SHAKE_MAX_ROLL :: f32(0.05) // radians at trauma 1 (about 2.9 degrees; rotation reads strongly, so start small)

// The default driver: one sine per channel at frequencies that do not divide each other
// (they beat like noise). It is deterministic and allocation-free, and is the same
// pair used on X and Y by default. The feature rate is about 15 Hz.
@(private = "file")
SHAKE_FREQ := [5]f32{91.7, 113.3, 71.9, 127.1, 83.9}
@(private = "file")
SHAKE_PHASE := [5]f32{0, 1.7, 3.1, 0.9, 2.3}

shake_noise_sines :: proc(channel: int, t: f32) -> f32 {
    return math.sin(t * SHAKE_FREQ[channel % 5] + SHAKE_PHASE[channel % 5])
}

// The band-limited upgrade: OpenSimplex2 sampled along t, seeded per channel. It has a
// richer spectrum than the sine pair, with no perceptible ringing on long or
// high-trauma shakes, and is still deterministic and allocation-free. The walk speed
// of 15 matches the sine driver's feature rate of about 15 Hz, so swapping drivers
// keeps the same tempo:
//
//     self.shake.noise = kfx.shake_noise_simplex
shake_noise_simplex :: proc(channel: int, t: f32) -> f32 {
    return noise.noise_2d(i64(channel) + 1, {f64(t) * 15, 0})
}

// Advance the trauma model by one frame without sampling: decay trauma and advance the
// clock. When idle (no trauma) the clock does not advance, so a settled shake stays
// settled. This is the entry point for 3D and multi-channel use: tick once, then call
// shake_sample or shake_angles for any channels. (shake_offset ticks internally, so
// never call both in the same frame or the model advances twice.)
shake_tick :: proc(s: ^Shake, delta: f64) {
    if s.trauma <= 0 {
        return
    }

    d := s.decay == 0 ? SHAKE_DECAY : s.decay
    s.trauma = max(s.trauma - d * f32(delta), 0)
    s.t += f32(delta)
}

// The shaped 0..1 envelope for this frame: trauma^exponent. The exponent is the
// tuning knob for the feel: 2 (the default) is the classic response; 3 makes small
// hits quieter while full-strength hits stay full.
shake_amp :: proc(s: ^Shake) -> f32 {
    e := s.exponent == 0 ? 2 : s.exponent

    if e == 2 {
        return s.trauma * s.trauma
    }

    return math.pow(s.trauma, e)
}

// This frame's shaped, unit-scale sample for `channel`: envelope times noise, in
// [-amp, amp]. Multiply by your own maximum (pixels, radians, FOV degrees). The shipped
// appliers below do exactly that with the struct's knobs. Sampling never advances the
// model, so tick first. Idle returns 0.
shake_sample :: proc(s: ^Shake, channel: int) -> f32 {
    if s.trauma <= 0 {
        return 0
    }

    n := s.noise == nil ? Shake_Noise(shake_noise_sines) : s.noise
    return shake_amp(s) * n(channel, s.t)
}

// The 2D translation applier core: advance the model and return this frame's (ox, oy)
// pixel offset, scaled by max_offset. It is deterministic and allocation-free. When idle
// (no trauma) it returns (0, 0) without advancing, so a settled shake stays at rest;
// the frame where trauma reaches 0 lands exactly at rest.
shake_offset :: proc(s: ^Shake, delta: f64) -> (ox, oy: f32) {
    if s.trauma <= 0 {
        return 0, 0
    }

    shake_tick(s, delta)
    n := s.noise == nil ? Shake_Noise(shake_noise_sines) : s.noise
    m := s.max_offset == 0 ? SHAKE_MAX : s.max_offset
    amp := shake_amp(s) * m
    ox = amp * n(SHAKE_X, s.t)
    oy = amp * n(SHAKE_Y, s.t)

    if s.trauma == 0 {
        ox, oy = 0, 0
    } // settle EXACTLY home on the last frame

    return
}

// This frame's roll in radians (SHAKE_ROLL times max_roll): the 2D knob to add on top
// of shake_offset (which already ticked). Camera2d note: rotation only shows with
// ignore_rotation=false.
shake_roll :: proc(s: ^Shake) -> f32 {
    m := s.max_roll == 0 ? SHAKE_MAX_ROLL : s.max_roll
    return m * shake_sample(s, SHAKE_ROLL)
}

// The 3D rotation triple (roll, pitch, yaw), each in radians scaled by max_roll.
// Sampling only, so call shake_tick first. Rotation is most of what a 3D camera needs;
// games that want a separate maximum per axis sample the channels directly instead.
shake_angles :: proc(s: ^Shake) -> (roll, pitch, yaw: f32) {
    m := s.max_roll == 0 ? SHAKE_MAX_ROLL : s.max_roll
    return m * shake_sample(s, SHAKE_ROLL), m * shake_sample(s, SHAKE_PITCH), m * shake_sample(s, SHAKE_YAW)
}

// The 2D applier: advance the model via shake_offset and move every node to this
// frame's offset (the boot stage and world Node2Ds: both move together and every child
// moves with them). A thin convenience over the pure core; when idle it does nothing
// (the last settle frame already put them at rest).
shake_frame :: proc(s: ^Shake, delta: f64, nodes: ..gd.Node) {
    if s.trauma <= 0 {
        return
    }

    ox, oy := shake_offset(s, delta)

    for n in nodes {
        gd.node2d_set_position(cast(gd.Node2d)n, {ox, oy})
    }
}
