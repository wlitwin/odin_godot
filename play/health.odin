package play

// play/health holds hit points as an embeddable block: hp and max replicate through
// the embedding struct.
//
//   Runner :: struct { ... health: play.Health, ... }
//   Mob    :: struct { ... health: play.Health, ... }   // same block, any entity type
//
// Unlike play.Gun, play.Ability and play.Channel, Health composes no command. Damage
// is internal to the host (a bite, a slug, a splash: consequences of the simulation,
// never a client request), so there is no client-to-host call to generate. What it
// provides is state: every screen's HUD and checks read the same replicated hp and
// max.
//
// Presentation reacts through a generated hook. Declare the name-paired hook on the
// embedding entity and the session's per-frame pass hands you the network change:
// a hit (new < old, and the difference is the damage number), a death (new == 0) or
// a revive (old == 0). The first value a peer sees and a resynchronization set the
// baseline without calling the hook, so you need no birth guard and no re-baseline
// code:
//
//   mob_health_hp_edge :: proc(g: ^Game, self: ^Mob, old, new: i32) { ... }
//
// What stays in the game is the meaning: who takes damage, what a death pays out
// (credit, loot, removal) and what a heal is allowed to do. That logic wraps
// health_hurt, health_kill and health_heal. The fields are public, and an unusual
// policy (a revive that sets hp to a fixed amount, a heal to base that ignores a
// raised max) is a direct write on the host.
//
// The host writes (plain replicated fields); every peer reads.
//
// hp is an i32 rather than a u16 even though it is never negative, because
// everything that reads hp works in differences, and differences are signed.
// kcombat.Predicted_Hp subtracts (`basis - hp_now`, `hp_now - pending`) and must be
// able to go below zero, because predicted damage can outrun the real hp before the
// result is clamped. The edge hook hands you `old, new` to subtract, and
// khud.hp_refresh takes plain ints. With a u16 here, each of those pairings would
// need a cast, and a u16 difference wraps to a large positive number instead of
// going negative, which reads as valid. One signed type end to end composes without
// casts. Wire size is not a reason to use a narrower type here: a game that cares
// can use a codec (see cavecrawl's spelunker, whose i32 hp crosses as one byte via
// `wire=`).
//
// Layering: play is policy and kit is mechanism. The damage clamp and the heal clamp
// call kcombat.hurt and kcombat.heal, the same scalar core that kcombat.hit wraps
// for games with raw fields, so a block game and a bare-i32 game agree on what a
// death is. The display of a hit before the host confirms it (lower the shown hp at
// visual contact and reconcile when the replicated value agrees) is also kit
// mechanism: kcombat.Predicted_Hp. Pair it with this block in the game's
// presentation hook, never inside the replicated fields. predicted_hp_note_hit and
// predicted_hp_display use i32, as does h.hp.

import kcombat "godot:kit/combat"

Health :: struct {
    hp:  i32 `gd:"replicate"`, // set by the host; 0 = dead or downed (what that means is up to the game)
    max: i32 `gd:"replicate"`, // set by health_arm; replicated so every screen can draw a bar
}

// health_arm runs on the host at spawn or when the maximum changes (a plate part, a
// boss resizing its pool). It sets max and fills hp to it. A max change that should
// not heal fully is a direct `h.max = ...` instead.
health_arm :: proc(h: ^Health, max: i32) {
    h.max = max
    h.hp = max
}

// health_hurt runs on the host: it takes `dmg`, clamped. It returns what actually
// landed (`dealt`, for hit credit; 0 on a corpse) and whether this hit was the
// killing one (false on a corpse, so a death edge fires once).
health_hurt :: proc(h: ^Health, dmg: i32) -> (dealt: i32, died: bool) {
    return kcombat.hurt(&h.hp, dmg)
}

// health_kill runs on the host: it drops hp to 0 at once (a self-destruct, a detonation, a dev cheat).
health_kill :: proc(h: ^Health) {
    h.hp = 0
}

// health_heal runs on the host: it restores `amount`, clamped to max. Reviving a
// corpse is a heal from 0; decide yourself whether a target may be healed (that is
// policy).
health_heal :: proc(h: ^Health, amount: i32) {
    kcombat.heal(&h.hp, h.max, amount)
}

// health_dead and health_frac are the two reads that every check and bar wants.
// `hp` and `max` are public; these state the intent (frac guards an unarmed max).
health_dead :: proc "contextless" (h: ^Health) -> bool {
    return h.hp == 0
}

health_frac :: proc "contextless" (h: ^Health) -> f32 {
    return h.max > 0 ? f32(h.hp) / f32(h.max) : 0
}
