package kit_combat

// kit/combat provides health, abilities, status effects and projectiles. The math
// (targeting, cooldowns, hurt and heal, leash, the projectile pool) is deterministic,
// allocation-free and engine-free, because it runs inside predicted commands and
// host ticks: the casting client and the host run the same checks from the same
// bytes. The Fire wire part (announce and route) and the Predicted_Hp overlay are
// exceptions: they are conveniences coupled to the session and presentation, and
// they live beside the math they serve instead of in the pure core.
//
// They stay in this package. Splitting the session-coupled part into its own
// package (as kit/fx's tracers were) was considered and rejected: the tracers are a
// visual concern, which is genuinely separate, while the Fire part is wire code that
// serves the math it sits beside. Two facts settle it. fire_announce takes a bare
// ^ksess.Session so that the authority can announce without holding a listener
// (cavecrawl calls it that way), and Fire.shooter is a public payload field that
// games read, which is why the fire lane does not use kit/session's host relay (the
// relay's speaker stamp would duplicate a field the game already owns). The surface
// is meant to be used by games, and a package holding one struct and two procedures
// would add little.
//
// Shapes:
//
//   * Combat state is plain replicated fields on your entity (`hp: i32`,
//     `cds: [4]u16`, `fx: [4]Effect`) that travel with the delta lane. kit/combat
//     provides the operations on them.
//   * Cooldowns and effects count network ticks and are decremented by the authority
//     in its game tick (abilities_tick and effects_tick); clients see the countdown
//     through replication. A cast made during the last few ticks of a cooldown may
//     be mispredicted locally: the command still ships, and the host's answer
//     stands.
//   * Projectiles are not entities. The shooter's cast is predicted (cost and
//     cooldown apply at once), everyone draws local visuals from the same simulation
//     math, and only the host's simulation deals damage: the visuals belong to each
//     peer and the hits are validated by the host. projectile_hit sweeps the whole
//     tick's segment, so fast rocks cannot tunnel through a spelunker.
//   * Damage, kill and death tallies are published automatically into the session's
//     stat registry (combat_columns once at host start, credit_* at the point of
//     impact), and the scoreboard widget renders them like any other column.

import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:math"

// ---- health ------------------------------------------------------------------

// The scalar damage core: the single implementation of the clamp that protects a
// corpse, generic over the game's hp integer (play.Health's i32, a raw i32 field,
// or another integer type). `dealt` is what actually landed (0 on a corpse or a
// zero amount; hit credit reads it); `died` reports the killing blow exactly once.
// hit() below and play.health_hurt both call it, so the two layers cannot disagree
// about what a death is (the same single-gate rule as cast_gate).
hurt :: proc "contextless" (hp: ^$T, dmg: T) -> (dealt: T, died: bool) {
    if hp^ <= 0 || dmg <= 0 {
        return 0, false
    }

    dealt = min(dmg, hp^)
    hp^ -= dealt
    return dealt, hp^ == 0
}

// The scalar heal: restore `amount`, clamped to `maximum`. Reviving a corpse is a
// heal from 0; whether that is allowed is policy, decided by the caller.
heal :: proc "contextless" (hp: ^$T, maximum: T, amount: T) {
    hp^ = min(hp^ + amount, maximum)
}

// Apply damage to a raw hp field: clamps at zero and reports the killing blow
// exactly once (hitting a corpse does nothing, so there are no double kills and no
// negative hp). It is the died-only convenience over `hurt` for games that keep a
// bare i32 hp; block games get the same rules through play.Health.
hit :: proc "contextless" (hp: ^i32, amount: i32) -> (died: bool) {
    _, died = hurt(hp, amount)
    return died
}

// ---- abilities: integer costs + tick cooldowns -------------------------------

Ability_Def :: struct {
    name:     string, // for ability bars / logs; kit/combat never allocates it
    cooldown: u16, // ticks of whichever loop calls cd_decay (network ticks in coop, simulation ticks in a lane)
    cost:     i32, // spent from whatever resource the game passes in
}

// The single-slot cast gate: the one implementation of "ready and affordable, so
// pay and start", shared by prediction and authority. ability_try's slice and slot
// form and play.Ability's block form both call it, so the two layers cannot
// disagree about what "ready" means.
cast_gate :: proc "contextless" (cd: ^u16, cooldown: u16, cost: i32 = 0, resource: ^i32 = nil) -> bool {
    if cd^ != 0 {
        return false
    }

    if cost > 0 {
        if resource == nil || resource^ < cost {
            return false
        }

        resource^ -= cost
    }

    cd^ = cooldown
    return true
}

// One cooldown's per-network-tick decay toward ready: the scalar under
// abilities_tick and play.ability_tick. It does nothing when ready.
cd_decay :: proc "contextless" (cd: ^u16) {
    if cd^ > 0 {
        cd^ -= 1
    }
}

// The whole cast gate over a slot array. Call it from inside the ability's command
// procedure. A cost-free ability may pass no resource at all.
ability_try :: proc "contextless" (cds: []u16, slot: int, def: Ability_Def, resource: ^i32 = nil) -> bool {
    if slot < 0 || slot >= len(cds) {
        return false
    }

    return cast_gate(&cds[slot], def.cooldown, def.cost, resource)
}

ability_ready :: proc "contextless" (cds: []u16, slot: int) -> bool {
    return slot >= 0 && slot < len(cds) && cds[slot] == 0
}

// The authority's per-net-tick decay (clients receive it as deltas).
abilities_tick :: proc "contextless" (cds: []u16) {
    for &c in cds {
        cd_decay(&c)
    }
}

// ---- cooldowns as an embeddable bundle ---------------------------------------
//
// The `cds: [N]u16 gd:"replicate"` field that every combatant declares by hand,
// packaged: embed the bundle and the array replicates like a flat field (script
// generation recurses into the nested struct), while the procedures below forward
// to `cds[:]` so you never write the slice. N is the ability-slot count, chosen per
// entity:
//
//     Runner :: struct { ..., using cd: kcombat.Cooldowns(3) }   // 3 ability slots
//     if kcombat.cd_try(&r.cd, SLOT_GUN, GUN_ABILITY) { ...fire... }  // in the command
//     kcombat.cd_tick(&r.cd)                                          // in the host tick
//
// `using` also promotes the array, so read sites stay `r.cds[SLOT]` (HUD gauges and so on).
Cooldowns :: struct($N: int) {
    cds: [N]u16 `gd:"replicate"`,
}

cd_ready :: proc "contextless" (c: ^Cooldowns($N), slot: int) -> bool {
    return ability_ready(c.cds[:], slot)
}

cd_try :: proc "contextless" (c: ^Cooldowns($N), slot: int, def: Ability_Def, resource: ^i32 = nil) -> bool {
    return ability_try(c.cds[:], slot, def, resource)
}

cd_tick :: proc "contextless" (c: ^Cooldowns($N)) {
    abilities_tick(c.cds[:])
}

// ---- status effects ------------------------------------------------------------

// One buff or debuff: 4 plain-data bytes, embedded as a fixed array (`fx: [4]Effect`).
// Kinds are defined by the game (0 is reserved for "empty"); power is whatever the
// game means by it (a percent, a per-tick amount, a flag).
Effect :: struct {
    kind:  u8,
    power: i8,
    left:  u16, // ticks remaining
}

EFFECT_NONE :: u8(0)

// Apply an effect: an existing one of the same kind is refreshed (the strongest
// power and the longest clock, so re-applying never weakens it); otherwise the first
// empty slot is used. False means all slots are busy (the game decides whether that
// matters).
effects_add :: proc "contextless" (fx: []Effect, kind: u8, power: i8, ticks: u16) -> bool {
    if kind == EFFECT_NONE || ticks == 0 {
        return false
    }

    for &e in fx {
        if e.kind == kind {
            e.power = max(e.power, power)
            e.left = max(e.left, ticks)
            return true
        }
    }

    for &e in fx {
        if e.kind == EFFECT_NONE {
            e = Effect {
                kind  = kind,
                power = power,
                left  = ticks,
            }
            return true
        }
    }

    return false
}

// The authority's per-network-tick decay. Expired slots are zeroed back to empty
// (the exact empty value, because replication compares bytes).
effects_tick :: proc "contextless" (fx: []Effect) {
    for &e in fx {
        if e.kind == EFFECT_NONE {
            continue
        }

        // <= also catches a hand-written {kind != 0, left = 0} row: effects_add
        // cannot produce one, but a game assigning rows directly can, and a bare
        // decrement would underflow it to a 65535-tick effect that never expires.
        if e.left <= 1 {
            e = {}
            continue
        }

        e.left -= 1
    }
}

// The status edge helpers, for the `<entity>_fx_edge(old, new: [N]Effect)` hook. A
// tagged fixed array is one diff unit (kit/net/edge.odin), so the generated hook
// hands you the whole old and new array once per network change, and "the slime
// just landed" is a question about the pair (present in `new`, absent in `old`),
// not a shadow bool kept beside the entity with its own first-value and
// resynchronization rules. landed means the kind appeared; faded means it left.
// (A refresh of the same kind, with power or clock raised while already present,
// is neither: the hook still fires and both read false; compare the rows yourself
// for a re-apply cue.)
effects_landed :: proc "contextless" (old, new: []Effect, kind: u8) -> bool {
    _, was := effect_of(old, kind)
    _, is := effect_of(new, kind)
    return is && !was
}

effects_faded :: proc "contextless" (old, new: []Effect, kind: u8) -> bool {
    _, was := effect_of(old, kind)
    _, is := effect_of(new, kind)
    return was && !is
}

effect_of :: proc "contextless" (fx: []Effect, kind: u8) -> (Effect, bool) {
    for e in fx {
        if e.kind == kind && e.kind != EFFECT_NONE {
            return e, true
        }
    }

    return {}, false
}

// Projectiles: one simulation, two jobs.
//
// The same math runs as the host's authoritative simulation (damage) and as every
// peer's local visual (tracers), so what you see is what the host computes, offset
// only by latency.

Projectile :: struct {
    pos:  [3]f32,
    vel:  [3]f32, // per TICK, not per second
    left: u16, // ticks to live
}

// leash clamps a claimed point into a disc of radius r around an anchor. It checks
// owner-reported cast origins. A moving caster's own screen is correct about where
// its cast left from (its position is owner-authoritative anyway), while the
// authority's copy lags one stream update behind. Honest latency offsets pass
// through untouched, and teleport cheats are pulled back to arm's length. Run it in
// the command procedure itself: on the caster's own prediction the claimed point
// equals the anchor and the leash does nothing, so there is no role branch.
leash :: proc "contextless" (claimed, anchor: [3]f32, r: f32) -> [3]f32 {
    d := claimed - anchor
    n := math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)

    if n <= r {
        return claimed
    }

    return anchor + d * (r / n)
}

// Deliberately kcombat's own vocabulary: kinteract.Candidate and kai.Target carry
// the same (id, pos) shape under their own names, and each package keeps a private
// dist_sq, so that the three math packages do not import each other and a game can
// use any subset. The cost is a field copy in a game that uses all three. The rule
// is independence over sharing for the math packages (kit/fx depends on kcombat on
// purpose: tracers are the visual part of the Fire pattern, not a math package).
Target :: struct {
    id:     u32,
    pos:    [3]f32,
    radius: f32,
}

// Advance one tick. False means the projectile should be removed (this tick still
// happened, so hit-test the swept segment before discarding it).
projectile_step :: proc "contextless" (p: ^Projectile) -> (alive: bool) {
    p.pos += p.vel

    if p.left == 0 {
        return false
    }

    p.left -= 1
    return p.left > 0
}

@(private = "file")
dist_sq :: proc "contextless" (a, b: [3]f32) -> f32 {
    d := b - a
    return d.x * d.x + d.y * d.y + d.z * d.z
}

// Reports whether the segment [from, from+vel] passes within `radius` of `center`.
// It uses the closest point on the segment, so a whole tick of travel is tested at
// once and projectiles faster than a body per tick still connect.
@(private = "file")
segment_hits :: proc "contextless" (from, vel, center: [3]f32, radius: f32) -> (t: f32, ok: bool) {
    len_sq := vel.x * vel.x + vel.y * vel.y + vel.z * vel.z
    t = 0

    if len_sq > 0 {
        to := center - from
        t = clamp((to.x * vel.x + to.y * vel.y + to.z * vel.z) / len_sq, 0, 1)
    }

    closest := from + vel * t
    return t, dist_sq(closest, center) <= radius * radius
}

// First target the tick's travel touches (the earliest along the path wins, not the
// nearest to the muzzle). `from` is the position before projectile_step.
projectile_hit :: proc "contextless" (from: [3]f32, vel: [3]f32, targets: []Target) -> (best: Target, ok: bool) {
    best_t := math.INF_F32

    for tg in targets {
        if t, h := segment_hits(from, vel, tg.pos, tg.radius); h && t < best_t {
            best_t = t
            best = tg
            ok = true
        }
    }

    return
}

// Fire announcements: everyone draws their own rocks.
//
// This is the wire part of peer-owned visuals. When the host confirms a cast it
// broadcasts a Fire (over the session's SES_APP), and every peer runs the same
// projectile simulation locally for the visual: the shooter starts theirs at cast
// time (no round-trip delay), everyone else on the announcement. Because the
// announcement and the eventual hp change travel the same one-way path, remote
// visual impacts and health drops naturally coincide.

Fire :: struct {
    shooter:   knet.Player_Id, // who caused it; always the real causer: the echo skip
    // reads `predicted`, so a host-authored instant
    // (a nova, a reaction) keeps its real causer
    origin:    [3]f32,
    vel:       [3]f32, // per tick. A kind with no flight (a ring, a zone flash) may
    // reuse these spatial slots for a spatial payload (a radius,
    // an offset), since vel is unused there. Ids do not
    // go here: an ability or status id packed into vel.z works
    // only in 2D, which is what `arg` is for.
    ttl:       u16,
    kind:      u8, // defined by the game (which ability or visual)
    arg:       u16, // the game's payload word beside `kind` (an ability id, a
    // status id, a variant), instead of an id packed into a float of vel
    // True if the shooter's own screen already drew this at cast time (a predicted
    // cast, a client-side tracer): that echo is skipped and everyone else draws.
    // False means nobody has drawn it yet: every screen draws from the lane,
    // including the causer's, so a host-authored instant can name its real
    // causer without sending a false `shooter` to reach the caster's screen.
    predicted: bool,
}

fire_write :: proc(w: ^knet.Writer, f: Fire) {
    knet.write_player_id(w, f.shooter)

    for i in 0 ..< 3 {
        knet.write_f32(w, f.origin[i])
    }

    for i in 0 ..< 3 {
        knet.write_f32(w, f.vel[i])
    }

    knet.write_u16(w, f.ttl)
    knet.write_u8(w, f.kind)
    knet.write_u16(w, f.arg)
    knet.write_bool(w, f.predicted)
}

fire_read :: proc(r: ^knet.Reader) -> (f: Fire, ok: bool) {
    f.shooter = knet.read_player_id(r)

    for i in 0 ..< 3 {
        f.origin[i] = knet.read_f32(r)
    }

    for i in 0 ..< 3 {
        f.vel[i] = knet.read_f32(r)
    }

    f.ttl = knet.read_u16(r)
    f.kind = knet.read_u8(r)
    f.arg = knet.read_u16(r)
    f.predicted = knet.read_bool(r)
    return f, !r.err
}

// The fire lane's own wire revision, folded into the session fingerprint at load
// (the shift is this package's lane; sim uses 16 and netgd 24). A change to the Fire
// wire format bumps this constant in the same commit.
WIRE_REV :: u64(2) // 1: the first Fire wire format; 2: Fire carries arg (u16) and predicted (bool)

@(init, private = "file")
register_wire_rev :: proc "contextless" () {
    ksess.session_register_wire_rev(WIRE_REV, 32)
}

// The fire lane's default SES_APP tag, beside its siblings (comms 0, xfer 2, sim 3).
// Cavecrawl chose 1 by convention and the other games copied it.
FIRE_TAG :: u8(1)

// The two halves of the announcement, packaged. The host announces a confirmed
// cast. The assert is the sender's side of the trust check (the receiver's drop
// below is the security boundary; the assert tells you early when a client calls
// this and every receiver would silently discard the frames).
fire_announce :: proc(s: ^ksess.Session, f: Fire, tag: u8 = FIRE_TAG) {
    assert(
        s.is_host,
        "fire_announce is the AUTHORITY's half — clients see fires through fire_poll, they never author them",
    )
    w := ksess.session_app_begin(s, tag)
    fire_write(w, f)
    ksess.session_app_flush(s, ksess.BROADCAST_PEER)

    // Loopback: the broadcast is wire-only, so the host's own screen would not
    // receive it, and every game would have to draw other players' fires at the
    // announce site (`if shooter != me { draw }`) and its own at cast time. The
    // announcer's copy lands in its own route's queue instead (the relay's echo
    // pattern), under the same skip rule every receiver applies, so one drain
    // draws on every screen.
    if user, handler := ksess.session_app_route_of(s, tag); handler == fire_handle && user != nil {
        fr := cast(^Fire_Route)user

        if !(f.predicted && f.shooter == s.me) {
            ksess.appq_push(&fr.fires, f)
        }
    }
}

// Announce a Fire to one peer instead of the room (the addressed form). A game
// catching a just-joined player up on a recent event sends only to them, instead of
// re-broadcasting to everyone and making every other screen drop the duplicate (the
// shape a game reaches for otherwise: a broadcast replay carries a game-level
// sequence number so existing screens can drop the double). `peer` is a joiner's
// ksess.Peer_Id, from the roster on Ev_Player_Joined.
//
// Check first whether you want this at all: `fire_poll` drops a predicted fire
// whose shooter is the receiver (they drew it live at cast time), so an addressed
// replay of one to the original caster (for example a reconnecting player reclaiming
// their id) is dropped too. That is correct for a transient one-shot (they already
// saw it), but it means this form cannot carry anything that must persist. A standing
// zone, a lingering glow, or anything with a ttl that outlives its frame should be an
// entity. Entities replicate to a joiner through the world snapshot by construction,
// with no replay, no duplicate handling, no shooter spoof and no reclaim problem.
// Use fire_announce_to for the tail of a transient event that a specific peer should
// still catch; use an entity for anything that stands.
fire_announce_to :: proc(s: ^ksess.Session, peer: ksess.Peer_Id, f: Fire, tag: u8 = FIRE_TAG) {
    assert(
        s.is_host,
        "fire_announce_to is the AUTHORITY's half — clients see fires through fire_poll, they never author them",
    )
    w := ksess.session_app_begin(s, tag)
    fire_write(w, f)
    ksess.session_app_flush(s, peer)
}

// The listener's registration record and queue. It is owned by the game (a struct
// field, one per session). kit/combat keeps no globals, so parallel sessions in one
// process (the test rig, dedicated hosts) never collide.
Fire_Route :: struct {
    ses:   ^ksess.Session,
    // The shared SES_APP queue (ksess.appq): the handler pushes and the game polls.
    fires: ksess.App_Queue(Fire),
}

// Every peer listens, the host included, through the loopback in fire_announce. The
// guards that each game would otherwise write by hand live here: only the host
// authors fires (a spoofed peer announcement is dropped), and a predicted fire skips
// its own shooter's echo (that screen drew it at cast time). Everything else in the
// queue is a fire this screen has not drawn yet, so draw it: another player's rock
// on any screen, and a host-authored instant (a nova, a reaction, predicted=false)
// on every screen, including its causer's, under the causer's real name.
//
// The handler only files fires into `ksess.App_Queue`; the game drains it with
// fire_poll each frame, on its own stack, so no game code runs inside the session
// pump. comms, xfer, the album and this lane all use the same queue type.
fire_listen :: proc(fr: ^Fire_Route, s: ^ksess.Session, tag: u8 = FIRE_TAG) {
    fr^ = Fire_Route {
        ses = s,
    }
    ksess.session_app_route(s, tag, fr, fire_handle)
}

// Drain one announced fire (call until ok=false each frame, then draw).
fire_poll :: proc(fr: ^Fire_Route) -> (f: Fire, ok: bool) {
    return ksess.appq_poll(&fr.fires)
}

fire_route_destroy :: proc(fr: ^Fire_Route) {
    ksess.appq_destroy(&fr.fires)
    fr^ = {}
}

@(private = "file")
fire_handle :: proc(user: rawptr, from: knet.Player_Id, from_peer: ksess.Peer_Id, r: ^knet.Reader) {
    fr := cast(^Fire_Route)user

    if fr.ses.is_host || from_peer != ksess.HOST_PEER {
        return
    } // wire copies are for clients; the host's rides the loopback

    f, ok := fire_read(r)

    if !ok || (f.predicted && f.shooter == fr.ses.me) {
        return
    }

    ksess.appq_push(&fr.fires, f)
}

// Predicted hp: the impact you saw, before the wire confirms it.
//
// When your local rock visually contacts a body, the health you display may dip
// immediately, but the replicated hp field is never touched (so phantom damage is
// impossible). The dip lives in this overlay:
//
//     kcombat.predicted_hp_note_hit(&sp.predicted_hp, sp.hp, ROCK_DMG, now)   // at visual contact
//     shown := kcombat.predicted_hp_display(&sp.predicted_hp, sp.hp, now)     // wherever hp renders
//
// When the authoritative drop arrives (a delta moves the real field), the overlay
// is consumed, so the displayed number does not move twice. If the host never
// confirms it (the host saw a miss), the overlay expires and the bar heals back:
// briefly wrong, then correct. Overlay dips never kill: the shown value is clamped to
// 1 while the real hp is positive, so corpses appear only on the real state.

Predicted_Hp :: struct {
    pending: i32, // damage shown locally but not yet confirmed by a delta
    basis:   i32, // the authoritative hp when the overlay was last reconciled
    expires: f64, // heal-back deadline (seconds, caller's clock)
}

PREDICTED_HP_TTL :: 0.6 // seconds a dip may outrun the real value (a generous round trip)

predicted_hp_note_hit :: proc "contextless" (ph: ^Predicted_Hp, hp_now: i32, amount: i32, now: f64) {
    if ph.pending == 0 {
        ph.basis = hp_now
    }

    ph.pending += amount
    ph.expires = now + PREDICTED_HP_TTL
}

// The number to draw. It consumes the overlay as authoritative drops arrive and
// expires it when the confirmation never came.
predicted_hp_display :: proc "contextless" (ph: ^Predicted_Hp, hp_now: i32, now: f64) -> i32 {
    if ph.pending > 0 {
        if now >= ph.expires {
            ph.pending = 0 // the host never agreed: heal back
        } else if consumed := ph.basis - hp_now; consumed > 0 {
            ph.pending = max(0, ph.pending - consumed) // the real drop arrived: do not dip twice
            ph.basis = hp_now
        }
    }

    shown := max(0, hp_now - ph.pending)

    if hp_now > 0 {
        shown = max(shown, 1) // predictions wound; only the real state kills
    }

    return shown
}

// Auto-published combat stats.

Combat_Cols :: struct {
    damage: ksess.Stat_Col,
    kills:  ksess.Stat_Col,
    deaths: ksess.Stat_Col,
}

// Host, once at start: declare the standard combat columns (idempotent).
// The session's scoreboard machinery replicates and renders them from there.
combat_columns :: proc(s: ^ksess.Session) -> Combat_Cols {
    return Combat_Cols {
        damage = ksess.session_stat_column(s, "damage"),
        kills = ksess.session_stat_column(s, "kills"),
        deaths = ksess.session_stat_column(s, "deaths"),
    }
}

// Host, at the point of impact. Self-damage tallies nothing but the pain.
credit_hit :: proc(s: ^ksess.Session, cols: Combat_Cols, attacker: knet.Player_Id, amount: i32) {
    if attacker == knet.PLAYER_ID_INVALID {
        return
    }

    ksess.session_stat_add(s, attacker, cols.damage, i64(amount))
}

// Host, on a killing blow.
credit_kill :: proc(s: ^ksess.Session, cols: Combat_Cols, attacker, victim: knet.Player_Id) {
    if attacker != knet.PLAYER_ID_INVALID && attacker != victim {
        ksess.session_stat_add(s, attacker, cols.kills, 1)
    }

    if victim != knet.PLAYER_ID_INVALID {
        ksess.session_stat_add(s, victim, cols.deaths, 1)
    }
}
