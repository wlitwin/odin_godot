package play

// play/ability is a cooldown-gated cast as an embeddable block: the classic slow
// ability (a lob, a cone, a buff) whose only state is how long until it can be
// used again. Embed one per slot. Script generation adds its `ability_cast` command
// to the entity, and the cooldown replicates through the embedding struct.
//
//   Runner :: struct {
//       owner:  gd.Node2d,
//       net_id: knet.Net_Id,
//       lob:    play.Ability,   // -> the entity gets `runner_lob_cast`
//       cone:   play.Ability,   // -> `runner_cone_cast` (distinct, path-prefixed)
//   }
//
// Prediction: play.Gun fires every tick, so its wielder paces shots on its own
// clock. An ability's cooldown (3 to 5 seconds) is far longer than a round trip,
// so the ordinary predicted gate is enough: the client casts optimistically, the
// host decides, and the round-trip delay before the replicated cooldown reads
// ready is not noticeable. The block therefore owns its cadence (the cooldown).
//
// The command's return value is kit/net's "applied" signal. For an ability it
// is also the outcome: a cast either goes off (it applies and starts the
// cooldown) or the ability is on cooldown (a rejection, and kit/net reverts the
// optimistic cooldown start). Unlike play.Gun there is no case of "applied but
// nothing happened", so there is no separate `fired` flag: the return value of
// `ability_cast`, and the `ok` argument of the command hook, mean "the cast went
// off".
//
// The effect stays in the game. A lob's splash, a cone's burns and a buff's stat
// change touch the game's world, so they belong in your command hook (keyed by this
// command's index and gated on `ok`), which reads the aim and origin the cast
// carried. The block handles the cooldown; the hook handles the effect.
//
// The cast carries its origin (ox, oy): the caster's own position at the cast, as
// its own screen saw it. This is the same rule as play.Gun. When the caster's x
// and y are an owner stream (`gd:"owner"`), the host's copy lags one stream
// update behind, so an effect the host launched from its own copy would leave
// from behind a moving caster, along a different line than the one the caster's
// predicted cast drew. The claimed origin is untrusted input: leash it against the
// host's copy in the `_then` hook
// (`kcombat.leash({ox, oy, 0}, {self.x, self.y, 0}, LEASH)`) and cast from the
// result. Honest latency offsets pass and teleports are pulled back. The block
// cannot leash for you because it does not know the caster's position. A caster
// simulated by the host (kit/sim `gd:"predict"`) can pass its own x and y, which
// makes the leash a no-op.
//
// Layering: play is game policy and kit is mechanism. The definition type is
// kcombat.Ability_Def. The name and cost live in the game's table, because a
// string cannot be part of a replicated plain-data blob and because a wire
// command cannot carry your resource pointer. Gate cost where you issue the
// command and again in the authority's hook, against the same definition row (or
// write the composed command yourself when payment must happen inside the
// predicted gate). The block replicates only what both peers must agree on: the
// cooldown setting and the countdown. The gate and the countdown decay call
// kcombat (cast_gate and cd_decay), so there is one implementation. The stock
// ability bar reads the same rows; pass it the blocks' countdowns:
// `khud.abilities_refresh(&bar, defs, []u16{r.slime.cd, r.ignite.cd}, gold, hz)`.

import kcombat "godot:kit/combat"

Ability :: struct {
    cooldown:           u16 `gd:"replicate"`, // cooldown length in ticks (set by the host at arm, from the kcombat definition row)
    cd:                 u16 `gd:"replicate"`, // ticks until ready (0 = ready); decayed by the host, predicted by the client
    aim_x, aim_y:       f32, // the last cast's aim or target, for the game's effect hook
    origin_x, origin_y: f32, // the last cast's claimed origin (the caster's own position); leash it in the hook
}

// ability_arm runs on the host only, at spawn or when the loadout changes. It
// copies the cooldown from the game's definition row and starts the ability ready.
// The row's name feeds ability bars and its cost feeds the game's own gate;
// neither is stored in the block.
ability_arm :: proc(a: ^Ability, def: kcombat.Ability_Def) {
    a.cooldown = def.cooldown
    a.cd = 0
}

// ability_cast is a predicted command that script generation adds to the embedding
// entity (`lob: Ability` becomes `runner_lob_cast`). It checks the cooldown and
// starts it. It returns whether the cast went off: true means applied (the
// client's optimistic cast stands and the cooldown is running); false means the
// ability is on cooldown (kit/net reverts the optimistic start, so a client that
// raced its own cooldown snaps back). The game reads the result at the call site
// (for a local cast animation) and in its command hook (`ok`) to run the effect
// from the aim and origin. `dx, dy` is the aim or target and `ox, oy` is the
// caster's own position at the cast (see the header: leash it in the hook). Both
// are stored for the hook.
@(gd_command = knet.ACTION_OWNER_PREDICTED)
ability_cast :: proc(a: ^Ability, dx, dy: f32, ox, oy: f32) -> bool {
    if !kcombat.cast_gate(&a.cd, a.cooldown) {
        return false // on cooldown: a rejection, so the optimistic state is reverted
    }

    a.aim_x, a.aim_y = dx, dy
    a.origin_x, a.origin_y = ox, oy
    return true
}

// ability_tick decays the cooldown toward ready. Call it on the host once per
// network tick per ability. The client watches the replicated countdown; the
// ability is slow enough that the client does not need to predict the decay. It
// does nothing when the ability is ready.
ability_tick :: proc(a: ^Ability) {
    kcombat.cd_decay(&a.cd)
}

// ability_ready reports whether the ability can cast right now, for the HUD and
// any local pre-check. `cd` is public (`a.cd`); this only names the intent.
ability_ready :: proc "contextless" (a: ^Ability) -> bool {
    return a.cd == 0
}
