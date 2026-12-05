package kit_combat

import "base:intrinsics"

// pool runs one host tick of a projectile pool, so each game does not write the
// loop again (scrapyard's slugs, lobs and globs, cavecrawl's rocks and homestead's
// rocks all had their own copy). It owns the parts that are easy to get wrong:
//
//   * Sweep before step: the tick's whole segment (current position plus this
//     tick's velocity) is hit-tested before the projectile moves, so a fast
//     projectile cannot tunnel through its target between ticks.
//   * Removal during iteration: the unordered_remove and index handling is done
//     once, correctly.
//   * Expiry: when projectile_step's ttl reaches zero the projectile is removed,
//     after a last callback (a lob's splash happens at its expiry).
//
// The game keeps the following as callbacks (the kit's user-rawptr hook style, so no
// closures are needed):
//
//   * Targets: called for each projectile, not snapshotted once per tick. An on_hit
//     that kills (a slug felling a mob) changes the target set for the very next
//     projectile in the pool, and a stale snapshot would land hits on the corpse.
//     nil means this pool does not hit-test (a lob that flies for its lifetime and
//     splashes at expiry).
//   * on_hit and on_expire: what a hit or a fizzle means (damage, splash, credit). A
//     hit always removes the projectile (none of the pools in the example games
//     pierce; if a game wants piercing, this is the signature to change).
// The pool element is your own wrapper type carrying whatever the callbacks need
// (damage, shooter) with the kit's Projectile embedded as `p`, or a bare Projectile
// when there is nothing to carry:
//
//   Slug :: struct { p: kcombat.Projectile, dmg: u8, shooter: knet.Player_Id }
//   flying: [dynamic]Slug                    // wrapper pool
//   spit:   [dynamic]kcombat.Projectile      // bare pool
//
//   kcombat.pool_tick(&self.flying, self, slug_targets, slug_hit, nil)
//   kcombat.pool_tick(&self.lobs, self, nil, nil, lob_splash)

// The pool's target list, called for each projectile (see above). Return a
// temp-allocated or cached slice; the pool only reads it for that one sweep.
Pool_Targets :: proc(user: rawptr) -> []Target

// One host tick of a whole pool: sweep (if targeted), step and remove expired
// projectiles; the callbacks decide what hits and expiry mean.
// `T` is the element: either a wrapper with a `p: Projectile` field, or Projectile itself.
pool_tick :: proc(
    pool: ^[dynamic]$T,
    user: rawptr,
    targets: Pool_Targets,
    on_hit: proc(user: rawptr, item: ^T, tg: Target),
    on_expire: proc(user: rawptr, item: ^T),
) where T == Projectile ||
    intrinsics.type_has_field(T, "p") {
    i := 0

    for i < len(pool) {
        it := &pool[i]
        pr: ^Projectile

        when T == Projectile {
            pr = it
        } else {
            pr = &it.p
        }

        // Sweep the tick's segment before stepping, so a fast projectile still connects.
        if targets != nil && on_hit != nil {
            if tg, hit := projectile_hit(pr.pos, pr.vel, targets(user)); hit {
                on_hit(user, it, tg)
                unordered_remove(pool, i)
                continue
            }
        }

        if !projectile_step(pr) {
            if on_expire != nil {
                on_expire(user, it)
            }

            unordered_remove(pool, i)
            continue
        }

        i += 1
    }
}
