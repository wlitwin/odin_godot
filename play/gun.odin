package play

// play/gun is a reusable gun as an embeddable block: magazine, reload and jam,
// decided by the host and predicted by the client, configured by `Gun_Def` values.
// Embed one field and the entity gets a working trigger: the replicated state and
// the `gun_fire` command come with it, through script generation's command
// composition.
//
//   Runner :: struct {
//       owner:  gd.Node2d,
//       net_id: knet.Net_Id,
//       weapon: play.Gun,   // -> the entity gets `runner_weapon_fire` on its command table
//   }
//
// The block owns the magazine, the reload delay and the jam and clear state machine.
// It is resolved deterministically inside the `gun_fire` command, which runs on the
// host and on the predicting client from identical input. kit/net's prediction
// revert and rejection reconcile therefore keep the gun correct without extra code
// (its replicated fields are in the entity descriptor): no client-side shadow copy
// and no hand-written reconcile. `g.fired` says whether a live round left the barrel
// on this pull (jams, empty clicks and clear taps leave it false).
//
// Two things stay in the game, because they cannot be general:
//   * Cadence, which is when to pull. Responsive fire depends on each local player's
//     wall clock: the wielder paces and predicts on its own clock and never waits for
//     replicated state. The game issues `..._fire_cmd` when its own pace allows (a
//     play.Pace, held for `g.def.reload_ticks` while `g.mode == .Reloading`). The
//     gun tells you its state; you time the trigger.
//   * The effect, which is what a shot does. A projectile, hitscan or damage touches
//     the game's world, which the gun does not know. Read `g.fired` at the call site
//     to draw your muzzle flash, and in the command hook (keyed by this command's
//     index) to spawn the authoritative shot from the pull's aim and origin (the
//     command arguments). Cross-entity effects belong to the game, as with any
//     command.
//
// The pull carries its origin (ox, oy): the wielder's own muzzle, as the shooter's
// screen saw it. When the wielder's x and y are an owner stream (`gd:"owner"`, the
// kit/net avatar default), the host's copy lags one stream update behind, so a shot
// the host launches from its own copy of the wielder leaves from behind a moving
// shooter on every screen, including the shooter's, whose own tracer left the live
// muzzle. That is a gameplay difference (the line that wounds is not the line the
// shooter saw hit), not only a presentation one. The claimed origin is untrusted
// input: in your `_then` hook, leash it against your copy before launching with
// `kcombat.leash({ox, oy, 0}, {self.x, self.y, 0}, LEASH)`. Honest latency offsets
// pass and teleports are pulled back to arm's length (cavecrawl's spelunker_throw
// is the pattern). The gun cannot leash for you because it does not know the
// wielder's position. A wielder whose position the host simulates itself (a kit/sim
// `gd:"predict"` body) passes its own x and y; the host and owner agree on the
// tick's position, so the leash does nothing there.
//
// The wielder is not passed in (unlike a game-specific composed command). The gun is
// self-contained through its `Gun_Def` values, so `gun_fire` touches nothing outside
// the block, which lets the same block work unchanged on a player, an enemy or a
// turret.

Gun_Mode :: enum u8 {
    Ready,
    Reloading,
    Jammed,
}

// The gun's identity as data. The host assigns it at equip and it replicates (it
// rarely changes, so delta compression makes it nearly free on the wire), so both
// peers resolve the deterministic jam identically and every screen's HUD reads the
// same numbers.
Gun_Def :: struct {
    mag:            u16, // rounds per magazine
    reload_ticks:   u16, // reload delay, in network ticks
    jam_per_mille:  u16, // per-shot jam chance in thousandths (0 = never jams)
    jam_taps:       u8, // trigger pulls needed to clear a jam
    _wire_reserved: u8, // explicit protocol byte; prevents target-owned tail padding
}

Gun :: struct {
    def:                Gun_Def `gd:"replicate"`, // the definition values (plain-data blob; assigned by the host at equip)
    ammo:               u16 `gd:"replicate"`, // rounds left in the magazine
    mode:               Gun_Mode `gd:"replicate"`, // Ready / Reloading / Jammed; written by the host, read on every screen
    reload_cd:          u16 `gd:"replicate"`, // host countdown until the reload is done (0 = not reloading)
    taps:               u8 `gd:"replicate"`, // clear taps left on a jam (replicated so every screen sees the mashing)
    salt:               u32 `gd:"replicate"`, // jam-seed context the game sets (floor, run or player); 0 is fine
    spent:              u32 `gd:"replicate"`, // lifetime rounds used since equip; the part of the jam roll that never repeats
    aim_x, aim_y:       f32, // the last pull's aim, for the game's effect hook (host side)
    origin_x, origin_y: f32, // the last pull's claimed origin (the wielder's own muzzle); leash it in the hook
    fired:              bool, // whether the last pull sent a live round; the signal for the game's effect
    pull:               Gun_Pull, // which branch of the state machine the last pull ran; effects and sounds read it
    // instead of inferring the transition from the state afterward
}

// What one trigger pull did: the outcome that `fired` reduces to a bool. Hosts
// would otherwise have to infer it from the state after the pull (a fresh jam reads
// as taps == def.jam_taps, an unjam as Ready and not fired), which is fragile.
Gun_Pull :: enum u8 {
    Held, // reloading: the pull was absorbed (the pacer usually prevents it)
    Fired, // a live round left the barrel (fired = true)
    Jammed, // the round was a dud: it is ejected and the mashing begins
    Empty, // dry click: the reload begins
    Clear_Tap, // a mashing pull removed one tap (still jammed)
    Cleared, // the last tap: Ready again, no round fired yet
}

// gun_equip runs on the host only, at spawn or on a weapon swap. It sets the
// `Gun_Def` values, fills the magazine and sets the mode to Ready. `salt` mixes in
// any per-context entropy you want the deterministic jam to depend on (the floor
// number, the run seed, the player id), so a dud round cannot be memorised across
// runs; 0 is a fine default.
gun_equip :: proc(g: ^Gun, def: Gun_Def, salt: u32 = 0) {
    g.def = def
    g.ammo = def.mag
    g.salt = salt
    g.spent = 0
    g.reload_cd = 0
    g.taps = 0
    g.mode = .Ready
}

// gun_fire pulls the trigger. It is a predicted command that script generation adds
// to whatever entity embeds the Gun (`weapon: Gun` becomes `<entity>_weapon_fire`),
// and it runs identically on the host and the predicting client. It resolves the
// magazine, reload and jam state machine in place. The bool it returns is kit/net's
// "applied" signal. A gun pull is always a valid transition (fire, jam, reload or
// clear tap), so it is always true; a false would make kit/net revert the transition,
// which a jam or a reload must never do. Whether a live round left the barrel is
// `g.fired`, which the game reads at the call site (to draw the muzzle flash) and in
// its command hook (to spawn the shot). `dx, dy` is the aim and `ox, oy` is the
// wielder's own muzzle position at the pull (see the header: leash it in the hook).
// Both are stored for that hook; the gun itself does not depend on aim or position.
@(gd_command = knet.ACTION_OWNER_PREDICTED)
gun_fire :: proc(g: ^Gun, dx, dy: f32, ox, oy: f32) -> bool {
    g.aim_x, g.aim_y = dx, dy
    g.origin_x, g.origin_y = ox, oy
    g.fired = false

    switch g.mode {
    case .Reloading:
        // The pacer holds through a reload; a stray pull that raced it is a no-op (still applied).
        g.pull = .Held
    case .Jammed:
        // Mash to clear: each pull removes a tap; no round leaves until the gun is Ready again.
        if g.taps > 0 {
            g.taps -= 1
        }

        g.pull = .Clear_Tap

        if g.taps == 0 {
            g.mode = .Ready
            g.pull = .Cleared
        }
    case .Ready:
        if g.ammo == 0 {
            // Empty: begin the reload; the host counts it down in gun_tick and the pacer holds.
            g.mode = .Reloading
            g.reload_cd = g.def.reload_ticks
            g.pull = .Empty
        } else if gun_jams(g) {
            g.ammo -= 1 // the dud is ejected
            g.spent += 1
            g.mode = .Jammed
            g.taps = g.def.jam_taps
            g.pull = .Jammed
        } else {
            g.ammo -= 1
            g.spent += 1
            g.fired = true // a live round flew
            g.pull = .Fired

            if g.ammo == 0 {
                g.mode = .Reloading
                g.reload_cd = g.def.reload_ticks
            }
        }
    }

    return true // the pull applied — jam/reload/clear-tap are valid outcomes, not rejections
}

// gun_tick runs on the host once per network tick per gun and counts down the reload.
// It is the host's authoritative side of the reload the client predicts (the two
// finish within a moment of each other). It does nothing unless the gun is reloading.
gun_tick :: proc(g: ^Gun) {
    if g.mode == .Reloading && g.reload_cd > 0 {
        g.reload_cd -= 1

        if g.reload_cd == 0 {
            g.ammo = g.def.mag
            g.mode = .Ready
        }
    }
}

// Presentation of the mode is the game's edge hook on the embedding entity. Branch
// on (old, new) for enter and exit cues (a jam burst, a reload click, a Ready pop).
// The session's edge pass calls it on every screen, with no per-frame scan and no
// coordination:
//
//   runner_weapon_mode_edge :: proc(g: ^Game, self: ^Runner, old, new: play.Gun_Mode) {
//       #partial switch new { case .Jammed: spark(); case .Ready: click() }
//   }

// gun_jams is the deterministic per-shot jam roll. It is seeded from the shared salt
// and the gun's lifetime round counter, which never repeats. It is unpredictable to
// the player but identical on the host and the client, so the client predicts the
// jam and shows it with no delay while the host stays authoritative.
// `def.jam_per_mille == 0` never jams.
gun_jams :: proc "contextless" (g: ^Gun) -> bool {
    if g.def.jam_per_mille == 0 {
        return false
    }

    h := g.salt * 2654435761 + g.spent * 40503 + 668265263
    h ~= h >> 15
    h *= 2246822519
    h ~= h >> 13
    return u16(h % 1000) < g.def.jam_per_mille
}

// Convenience predicates that the pacer and HUD read. The gun's state is public
// (`g.mode`, `g.ammo`, `g.def`), but these name the intent at the call site.
gun_reloading :: proc "contextless" (g: ^Gun) -> bool {
    return g.mode == .Reloading
}

gun_jammed :: proc "contextless" (g: ^Gun) -> bool {
    return g.mode == .Jammed
}
