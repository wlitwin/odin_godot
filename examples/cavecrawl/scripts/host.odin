package cavecrawl_scripts

// The authority runs game ticks and accepted effects. Chest transfers and
// rescues use immediate authority decisions in chest.odin and spelunker.odin;
// this file keeps the host helpers those consequences call, the game tick
// that decays clocks and deals damage, and the dwellers' thinking. Every
// consequence written to a replicated field travels as an ordinary delta.

import gd "godot:godot"
import rt "godot:runtime"
import kai "godot:kit/ai"
import kboot "godot:kit/boot"
import kcombat "godot:kit/combat"
import kcomms "godot:kit/comms"
import kinter "godot:kit/interact"
import kitems "godot:kit/items"
import knav "godot:kit/nav"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import "core:fmt"


// Host: mint a pickup lying on the floor — THROUGH THE FACTORY, the same
// creation path clients run (make, set the per-spawn fields, send).
@(private = "file")
cave_mint_pickup_at :: proc(self: ^CaveLobby, item: kitems.Item_Id, count: u16, x, y: f32) {
    p, id := pickup_spawn(&self.boot) // typed spawn generated from the entity tag
    p.x = x
    p.y = y
    p.item = item
    p.count = count
    kboot.boot_spawn_send(&self.boot, id)
}

// Host: mint the Pickup a drop left behind (the verb's payload says what;
// the host's view of the dropper's avatar says where).
cave_mint_pickup :: proc(self: ^CaveLobby, sp: ^Spelunker, dropped: kitems.Slot) {
    cave_mint_pickup_at(self, dropped.item, dropped.count, sp.x + 24, sp.y)
}

// Host: damage a spelunker from any source — a rock (attacker credited, a
// chill on survivors) or a dweller's bite (the environment; deaths only).
@(private = "file")
cave_hurt_spelunker :: proc(
    self: ^CaveLobby,
    victim_id: knet.Net_Id,
    victim: ^Spelunker,
    dmg: i32,
    attacker: knet.Player_Id,
    chill: bool,
) {
    kcombat.credit_hit(&self.ses, self.cols, attacker, dmg)

    if kcombat.hit(&victim.hp, dmg) {
        victim.rescue_revision += 1 // identify this down across respawns and reconnects
        victim_pid := ksess.session_owner_of(&self.ses, victim_id)
        kcombat.credit_kill(&self.ses, self.cols, attacker, victim_pid)
        cave_spill_bag(self, victim)
        self.respawn_at[victim_id] = self.host_ticks + RESPAWN_TICKS
    } else if chill {
        _ = kcombat.effects_add(victim.fx[:], CHILL, 50, 40) // 2s of cold feet
    }
}

// Host: a dweller dies. Credit the game's own "slain" column, drop a torch
// where it died, and tell the director there is one fewer. The despawn runs
// dweller_freed on every peer (maps, brain, death burst) and the factory frees
// the node, so there is no host-side cleanup to repeat here.
@(private = "file")
cave_slay_dweller :: proc(self: ^CaveLobby, id: knet.Net_Id, slayer: knet.Player_Id) {
    dw := self.dwellers[id]
    cave_mint_pickup_at(self, TORCH, 1, dw.x, dw.y)

    if slayer != knet.PLAYER_ID_INVALID {
        ksess.session_stat_add(&self.ses, slayer, self.slain_col, 1)
    }

    _ = dweller_despawn(&self.boot, id)
    kai.director_note_death(&self.director, u64(self.host_ticks), self.waves[:self.waves_n])
    gd.print(fmt.tprintf("CAVE_SLAIN left=%d", len(self.dwellers)))
}

// Host: a dweller crawls out of a den (the kit/ai director said when).
@(private = "file")
cave_spawn_dweller :: proc(self: ^CaveLobby) {
    den := self.dens[self.dens_used % len(self.dens)]
    self.dens_used += 1
    d, id := dweller_spawn(&self.boot, owner = self.ses.me)
    d.x = den.x
    d.y = den.y
    d.hp = DWELLER_HP
    kboot.boot_spawn_send(&self.boot, id)
    self.brains[id] = Dweller_Brain {
        home = den,
    }
    gd.print(fmt.tprintf("CAVE_DEN id=%d at=%.0f,%.0f", u32(id), den.x, den.y))
}

// Host: one dweller's step toward a point, AROUND the rift instead of through
// it. kit/nav asks the engine for the polyline; kit/ai walks one tick of it.
//
// The path is re-queried every think tick and thrown away — fresh polyline,
// fresh cursor at 0. That is one map_get_path per dweller per tick (a wave is
// single digits at 20 Hz, against a map already resolved by the caller), and
// it buys two things the cached alternative cannot:
//
//   * NO path state in Dweller_Brain. The brain map is `gd:"backup"`, so it
//     travels in the takeover backup to whoever becomes host. A cached
//     polyline would have to serialize, and a SUCCESSOR would inherit paths
//     computed against a NavigationServer it never ran. Asking again costs one
//     tick and is always correct.
//   * No invalidation on a descent. cave_descend swaps the whole floor's
//     scenery — and with it the nav region — under any dweller still standing;
//     a cached path would be pointing at the floor above.
@(private = "file")
cave_dweller_walk :: proc(self: ^CaveLobby, nav_map: gd.Rid, from, to: [3]f32) -> [3]f32 {
    path := knav.path_2d_on(nav_map, from, to, context.temp_allocator)

    // A log line, printed once per process. The fallback below is silent by
    // design, so a navmesh that failed to load, or a region that never synced,
    // would leave every dweller walking a straight line while every test still
    // passed. A path with an interior corner can only come from the mesh (a
    // straight path returns just its two endpoints), so this line shows the
    // test that dwellers really walk around the rift and not through it.
    if !self.nav_bent && len(path) > 2 {
        self.nav_bent = true
        gd.print(fmt.tprintf("CAVE_NAV_BENT points=%d", len(path)))
    }

    idx := 0

    // Cursor 0 on a fresh path: next_point consumes the waypoints already
    // within reach — the first is always the dweller's own position, snapped
    // onto the mesh — and hands back the first one it must actually walk to.
    if goal, ok := knav.next_point(path, &idx, from, DWELLER_SPEED); ok {
        p, _ := kai.step_toward(from, goal, DWELLER_SPEED)
        return p
    }

    // Empty or exhausted. Three ways to land here and one right answer:
    // arrived (the step below caps at `to`, so it is a no-op), unreachable, or
    // the region has not synced into the map yet — it enters the tree with the
    // floor's scenery a few frames before the first den opens, and kit/nav's
    // header says a query that early comes back empty. "Stand still and ask
    // again" would freeze a wave mid-cave, so the dweller falls back to
    // walking in a straight line.
    p, _ := kai.step_toward(from, to, DWELLER_SPEED)
    return p
}

// Host: one think step for every dweller. The whole AI is written with kit/ai
// procedures: perceive, then a plain switch. State and position are
// replicated fields; writing them is the AI's entire network presence.
//
// This is the only pass allowed to query the navigation server, and the
// knav.pass_never_resims call below enforces that. The server is live engine
// state that does not rewind, so a pass that replays history would compute
// paths for old ticks on the current mesh, and because a wrong path steers,
// the error would compound instead of being corrected.
//
// Cavecrawl cannot break that rule today: it uses only the delta lane and
// owner streams, with no simulation lane, so there is no `@(gd_tick)` and no
// bare `@(gd_step)`, only the `@(gd_step = "authority")` this runs under,
// and nothing is ever replayed. The check in code keeps it that way: if the
// AI ever moves into a resimulating pass, the first path query asserts
// instead of quietly steering dwellers with stale paths.
@(private = "file")
cave_dwellers_think :: proc(self: ^CaveLobby) {
    knav.pass_never_resims() // scoped: closes itself when this proc returns

    // Resolved ONCE for the whole wave — the node-form path_2d would re-walk
    // node -> viewport -> world -> map for every dweller, every tick.
    nav_map := knav.map_2d(self.owner)

    targets := make([dynamic]kai.Target, context.temp_allocator)

    for id, sp in self.spelunkers {
        if sp.hp > 0 {
            append(&targets, kai.Target{id = u32(id), pos = {sp.x, sp.y, 0}})
        }
    }

    for id, dw in self.dwellers {
        brain := self.brains[id]

        if brain.bite_cd > 0 {
            brain.bite_cd -= 1
        }

        pos := [3]f32{dw.x, dw.y, 0}
        seen, spotted := kai.nearest(pos, targets[:], DWELLER_AGGRO)

        state := DWELLER_IDLE

        switch {
        case spotted && dw.hp <= FLEE_BELOW:
            state = DWELLER_FLEE
            // NOT pathed, deliberately: fleeing has a direction, not a
            // destination, and there is nothing to ask the mesh for. A panicked
            // dweller can back itself into the rift — pathing home from in
            // there still works, because map_get_path snaps an off-mesh `from`
            // to the nearest walkable point.
            pos = kai.step_away(pos, seen.pos, DWELLER_SPEED / 2)
        case spotted:
            state = DWELLER_CHASE

            if kai.in_reach(pos, seen.pos, BITE_RANGE) {
                if brain.bite_cd == 0 {
                    brain.bite_cd = BITE_CD
                    victim_id := knet.Net_Id(seen.id)
                    cave_hurt_spelunker(
                        self,
                        victim_id,
                        self.spelunkers[victim_id],
                        BITE_DMG,
                        knet.PLAYER_ID_INVALID,
                        false,
                    )
                }
            } else {
                pos = cave_dweller_walk(self, nav_map, pos, seen.pos)
            }
        case:
            pos = cave_dweller_walk(self, nav_map, pos, brain.home)
        }

        dw.x = pos.x
        dw.y = pos.y
        dw.state = state
        self.brains[id] = brain
    }
}

// Host: a grab succeeded (fired by pickup_grab_then) — credit the grabber
// and remove the pickup for everyone (clients free through the factory; the
// host frees its own node).
cave_settle_grab :: proc(self: ^CaveLobby, player: knet.Player_Id, id: knet.Net_Id, grabbed: kitems.Slot) {
    if av, has := self.avatar_of[player]; has {
        sp := self.spelunkers[av]
        _ = kitems.add(&self.table, sp.bag[:], grabbed.item, grabbed.count)
    }

    _ = pickup_despawn(&self.boot, id) // the factory and pickup_freed clean up on every peer
}

// Each command's consequence lives next to the command as its `<verb>_then`
// proc, typed, with the wire arguments and the command's payload passed in:
// see relic.odin, spelunker.odin and pickup.odin.

// Host: death spills the whole bag onto the floor, so pickups become part of
// combat (loot the fallen, or guard them).
@(private = "file")
cave_spill_bag :: proc(self: ^CaveLobby, sp: ^Spelunker) {
    for slot in sp.bag {
        if slot.item == kitems.ITEM_NONE {
            continue
        }

        cave_mint_pickup(self, sp, slot)
    }

    sp.bag = {}
}

// The host's game tick (once per 20 Hz net tick): decay ability clocks and
// effects, regen stamina, fly the rocks, deal the damage, credit the
// ledger, run the respawn clocks. Deltas carry every consequence. The
// attribute is all the wiring this needs: the generated
// `cave_lobby_step(self, ticks)` runs it on the authority only, once per
// network tick, then runs the host's new edges in the same frame, so the
// game code needs no is_host check.
@(gd_step = "authority")
cave_host_tick :: proc(self: ^CaveLobby) {
    self.host_ticks += 1

    for _, sp in self.spelunkers {
        kcombat.abilities_tick(sp.cds[:])
        kcombat.effects_tick(sp.fx[:])

        if self.host_ticks % 20 == 0 && sp.hp > 0 {
            sp.stamina = min(sp.stamina + 1, MAX_STAMINA)
        }
    }

    for i := 0; i < len(self.flying); {
        fl := &self.flying[i]
        from := fl.p.pos
        alive := kcombat.projectile_step(&fl.p)

        targets := make([dynamic]kcombat.Target, context.temp_allocator)

        for id, sp in self.spelunkers {
            if id == self.avatar_of[fl.shooter] || sp.hp <= 0 {
                continue
            }

            append(&targets, kcombat.Target{id = u32(id), pos = {sp.x, sp.y, 0}, radius = BODY_RADIUS})
        }

        for id, dw in self.dwellers {
            if dw.hp > 0 {
                append(&targets, kcombat.Target{id = u32(id), pos = {dw.x, dw.y, 0}, radius = BODY_RADIUS})
            }
        }

        if hit, hit_ok := kcombat.projectile_hit(from, fl.p.vel, targets[:]); hit_ok {
            victim_id := knet.Net_Id(hit.id)

            if victim, is_sp := self.spelunkers[victim_id]; is_sp {
                cave_hurt_spelunker(self, victim_id, victim, ROCK_DMG, fl.shooter, true)
            } else if dw, is_dw := self.dwellers[victim_id]; is_dw {
                kcombat.credit_hit(&self.ses, self.cols, fl.shooter, ROCK_DMG)

                if kcombat.hit(&dw.hp, ROCK_DMG) {
                    cave_slay_dweller(self, victim_id, fl.shooter)
                }
            }

            unordered_remove(&self.flying, i)
            continue
        }

        if !alive {
            unordered_remove(&self.flying, i)
            continue
        }

        i += 1
    }

    // The dwellers stir: the director paces the waves, the brains think.
    // (The call is HOISTED: an Odin range bound is re-evaluated per
    // iteration, and director_tick has side effects — inlining it in the
    // range silently drains the wave.)
    to_spawn, _ := kai.director_tick(&self.director, u64(self.host_ticks), self.waves[:self.waves_n])

    for _ in 0 ..< to_spawn {
        cave_spawn_dweller(self)
    }

    if w := kai.director_wave(&self.director); w > self.last_wave {
        self.last_wave = w
        kcomms.comms_system(&self.comms, "the dwellers stir")
        gd.print(fmt.tprintf("CAVE_WAVE n=%d", w))
    }

    if self.level != nil {
        self.level.wave = u8(kai.director_wave(&self.director))
    }

    cave_dwellers_think(self)

    // Respawn restores state; position is owner-streamed, so each owner moves
    // its own avatar out of the grave (see spelunker_hp_edge in spelunker.odin).
    for id, at in self.respawn_at {
        sp := self.spelunkers[id]

        if sp.hp > 0 {     // a friend revived them — the bleed-out clock stops
            delete_key(&self.respawn_at, id)
            continue
        }

        if self.host_ticks >= at {     // bled out: a fresh body at the spawn
            sp.hp = MAX_HP
            sp.stamina = MAX_STAMINA
            delete_key(&self.respawn_at, id)
        }
    }

    // Descending to the next floor: the floor is cleared (the director is
    // done) and the whole party is alive at the open door, using the same
    // reach check as the interact prompt. Without the cleared check, opening
    // the door (which you do standing at it) would descend the party on the
    // spot. One check, host only; everything after it is ordinary despawns,
    // spawns and deltas.
    if self.level != nil && self.director.done && len(self.spelunkers) > 0 {
        for _, door in self.doors {
            if !door.open {
                continue
            }

            all_at_door := true

            for _, sp in self.spelunkers {
                if sp.hp <= 0 || !kinter.in_range({sp.x, sp.y, 0}, {door.x, door.y, 0}, REACH) {
                    all_at_door = false
                    break
                }
            }

            if all_at_door {
                // The LAST floor's door doesn't go down — it goes OUT.
                if int(self.level.depth) >= self.floors_n {
                    cave_win(self)
                } else {
                    cave_descend(self)
                }

                break
            }
        }
    }
}
