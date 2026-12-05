package cave

import r "godot:replay"
import view "godot:replay/view"
import play "godot:replay/play"
import lobby "godot:replay/lobby"

Floor_Entry :: enum {
    Descent,
    Initial,
    Restart,
}

enter_floor :: proc(w: ^World, entry: Floor_Entry = .Descent) {
    def := world_floor(w)
    w.chest = {}

    if def.gems > 0 {
        w.chest[0] = play.Stack{GEM, def.gems}
    }

    if def.torches > 0 {
        w.chest[1] = play.Stack{TORCH, def.torches}
    }

    w.door_open = false
    r.pool_clear(&w.dwellers)
    r.pool_clear(&w.rocks)
    r.pool_clear(&w.pickups)
    w.director = {}
    w.dens_used = 0

    switch entry {
    case .Initial:
        w.relic = {
            position = {120, 80},
            carrier  = r.NO_SEAT,
            version  = w.relic.version + 1,
        }
    case .Restart:
        // Restart releases the existing relic at its last simulated position.
        if w.relic.carrier != r.NO_SEAT {
            w.relic.carrier = r.NO_SEAT
            w.relic.version += 1
        }
    case .Descent:
    // The same relic survives floor cleanup, including its carrier/version.
    }

    for &player, i in w.players {
        if !player.initialized {
            continue
        }

        player.position = {80 + f32(i) * 22, 120}

        if entry != .Descent {
            player.hp, player.stamina = MAX_HP, MAX_STAMINA
            player.bag = {}
            player.rock_cd, player.heal_cd, player.respawn_at = 0, 0, 0

            // As in the original Cavecrawl, restart resets abilities but leaves active
            // status effects.
            if entry == .Initial {
                player.chill = 0
            }
        }
        // Descent preserves the complete avatar state after this tick's normal
        // decay. Reserved disconnected players also retain their respawn deadline.
    }

    if entry == .Descent && w.relic.carrier != r.NO_SEAT && w.players[w.relic.carrier].connected {
        w.relic.position = w.players[w.relic.carrier].position + [2]f32{10, -12}
    }
}

step :: proc(w: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    step_motion(w, controls, joins, leaves, ctx, true)
}

// The owner-observation profile supplies accepted avatar/relic positions before
// this reducer. All inventory, combat, roster and progression rules stay shared.
step_motion :: proc(
    w: ^World,
    controls: [SEATS]Control,
    joins, leaves: r.Seats,
    ctx: ^r.Step(Event),
    simulated_motion: bool,
) {
    w.clock = ctx.tick
    lobby.roster(&w.lobby, joins, leaves)

    if lobby.auto_start(&w.lobby) {
        enter_floor(w, .Initial)
    }

    for &player, i in w.players {
        seat := r.Seat(i)

        if seat in leaves {
            player.connected = false
        }

        if seat in joins {
            if !player.initialized {
                reset_player(w, seat, ctx)
            }

            player.connected = true
        }

        if !player.connected || w.lobby.phase == .Waiting {
            continue
        }

        if player.rock_cd > 0 {
            player.rock_cd -= 1
        }

        if player.heal_cd > 0 {
            player.heal_cd -= 1
        }

        if player.chill > 0 {
            player.chill -= 1
        }

        if player.hp == 0 {
            if player.respawn_at != 0 && w.clock >= player.respawn_at {
                player.hp, player.stamina, player.respawn_at = MAX_HP, MAX_STAMINA, 0
                player.position = {80, 120}
                r.emit(
                    ctx,
                    r.seat_source(seat),
                    2,
                    Event{kind = .Respawned, position = player.position, seat = seat, amount = MAX_HP},
                )
            }

            continue
        }

        if w.clock % HZ == 0 {
            player.stamina = min(player.stamina + 1, MAX_STAMINA)
        }

        if w.won || !simulated_motion {
            continue
        }

        movement := [2]f32{f32(controls[i].move[0]), f32(controls[i].move[1])}

        if movement[0] != 0 && movement[1] != 0 {
            movement *= 0.70710678
        }

        player.position += movement * (WALK_SPEED / HZ) * (player.chill > 0 ? f32(0.5) : f32(1))
        player.position[0] = clamp(player.position[0], 20, 620)
        player.position[1] = clamp(player.position[1], 20, 350)
    }

    if w.lobby.phase == .Waiting {
        return
    }

    if simulated_motion && w.relic.carrier != r.NO_SEAT {
        carrier := &w.players[w.relic.carrier]

        // Ownership survives death and a reserved connection loss. An absent
        // carrier leaves the prop parked; its returning identity resumes carrying.
        if carrier.connected {
            w.relic.position = carrier.position + [2]f32{10, -12}
        }
    }

    if w.won {
        return
    }

    step_rocks(w, ctx)
    step_director(w, ctx)
    step_dwellers(w, ctx)

    if w.director.done && w.door_open {
        present, ready := 0, 0
        def := world_floor(w)

        for player in w.players {
            if !player.connected {
                continue
            }

            present += 1

            if player.hp > 0 && play.in_reach(player.position, def.door, REACH) {
                ready += 1
            }
        }

        if present > 0 && ready == present {
            if w.depth == 2 {
                w.won = true
                r.emit(ctx, 1000, 1, Event{kind = .Victory, seat = r.NO_SEAT})
            } else {
                w.depth += 1
                enter_floor(w)
                r.emit(ctx, 1000, 1, Event{kind = .Floor, seat = r.NO_SEAT, amount = i32(w.depth)})
            }
        }
    }
}

hurt_player :: proc(
    w: ^World,
    victim: int,
    damage: i32,
    shooter: r.Seat, // NO_SEAT for a dweller's bite
    chill: bool,
    cause: u64,
    ctx: ^r.Step(Event),
    contact := view.Contact(2){},
) {
    player := &w.players[victim]

    if player.hp <= 0 {
        return
    }

    if shooter != r.NO_SEAT {
        w.players[shooter].damage += u32(damage)
    }

    player.hp = max(player.hp - damage, 0)
    r.emit(
        ctx,
        cause,
        1,
        Event{contact = contact, kind = .Hit, position = player.position, seat = r.Seat(victim), amount = damage},
    )

    if player.hp == 0 {
        player.deaths += 1

        if shooter != r.NO_SEAT {
            w.players[shooter].kills += 1
        }

        spill(w, player)
        player.respawn_at = w.clock + 60
        r.emit(ctx, cause, 2, Event{kind = .Died, position = player.position, seat = r.Seat(victim)})
    } else if chill {
        player.chill = 40
    }
}

step_rocks :: proc(w: ^World, ctx: ^r.Step(Event)) {
    rocks: r.Pool_Cursor

    for rock, id in r.pool_each(&w.rocks, &rocks) {
        from, to := rock.position, rock.position + rock.velocity
        closest := f32(2)
        victim := -1
        struck: r.Handle(Dweller)

        for player, j in w.players {
            if !player.connected || player.hp <= 0 || r.Seat(j) == rock.shooter {
                continue
            }

            if at, hit := play.segment_circle(from, to, player.position, BODY_RADIUS); hit && at < closest {
                closest, victim, struck = at, j, {}
            }
        }

        dwellers: r.Pool_Cursor

        for target, target_id in r.pool_each(w.dwellers, &dwellers) {
            if at, hit := play.segment_circle(from, to, target.position, BODY_RADIUS); hit && at < closest {
                closest, struck, victim = at, target_id, -1
            }
        }

        rock_source := u64(1) << 60 | u64(id.generation) << 16 | u64(id.index)
        contact := view.Contact(2) {
            kind    = .Hit,
            group   = contact_group(w),
            subject = view.contact_point(body(.Rock, int(id.index), u64(id.generation)), from + (to - from) * closest),
            retires = true,
        }

        if victim >= 0 {
            player := w.players[victim]
            contact.other = view.contact_point(body(.Player, victim, player_life(player)), player.position)
            hurt_player(w, victim, ROCK_DAMAGE, rock.shooter, true, rock_source, ctx, contact)
        }

        if target, found := r.pool_get(&w.dwellers, struck); found {
            dweller := int(struck.index)

            // The projectile identifies this occurrence; its key retains the
            // victim's exact generation even if the pool slot is recycled.
            contact.other = view.contact_point(body(.Dweller, dweller, u64(struck.generation)), target.position)
            target_key := u64(struck.generation) << 32 | u64(dweller + 1)
            r.emit(
                ctx,
                rock_source,
                target_key,
                Event {
                    contact = contact,
                    kind = .Hit,
                    position = target.position,
                    seat = r.NO_SEAT,
                    amount = ROCK_DAMAGE,
                },
            )

            target.hp = max(target.hp - ROCK_DAMAGE, 0)
            w.players[rock.shooter].damage += u32(ROCK_DAMAGE)

            if target.hp == 0 {
                position := target.position
                w.players[rock.shooter].slain += 1
                spawn_pickup(w, position, play.Stack{TORCH, 1})
                r.pool_remove(&w.dwellers, struck)
                director_note_death(w, ctx)
                r.emit(
                    ctx,
                    2000 + u64(dweller),
                    u64(struck.generation),
                    Event{kind = .Slain, position = position, seat = rock.shooter, amount = 1},
                )
            }
        }

        rock.position = to
        rock.left -= 1

        if victim >= 0 || struck.generation != 0 || rock.left == 0 {
            r.pool_remove(&w.rocks, id)
        }
    }
}

step_director :: proc(w: ^World, ctx: ^r.Step(Event)) {
    if w.director.done {
        return
    }

    // A direct server has no started party before its first join. Once running,
    // the original director continues even if every player temporarily leaves.
    if w.director.wave == 0 {
        present := false

        for player in w.players {
            if player.connected {
                present = true
            }
        }

        if !present {
            return
        }
    }

    def := world_floor(w)

    if w.director.remaining > 0 {
        // Keep an already scheduled spawn deadline: wait until it arrives.
        if w.clock < w.director.next_spawn {
            return
        }

        position := def.dens[w.dens_used % 2]

        if _, ok := r.pool_insert(&w.dwellers, Dweller{position = position, home = position, hp = 70}); ok {
            w.dens_used += 1
            w.director.remaining -= 1
            w.director.next_spawn = w.clock // one spawn per invocation, not a burst
        }

        return
    }

    if w.dwellers.count > 0 || w.clock < w.director.rest_until {
        return
    }

    if w.director.wave == def.wave_count {
        w.director.done = true
        return
    }

    w.director.wave += 1
    w.director.remaining = def.waves[w.director.wave - 1]
    w.director.next_spawn = w.clock
    // Announcement consumes this tick. The first spawn occurs next tick. Empty
    // waves advance on the next call; with no death, they do not start a rest.
}

director_note_death :: proc(w: ^World, ctx: ^r.Step(Event)) {
    if w.dwellers.count != 0 || w.director.remaining != 0 || w.director.wave == 0 {
        return
    }

    rest := u64(world_floor(w).rests[w.director.wave - 1])

    if rest > max(u64) - w.clock {
        r.abort(ctx)
        return
    }

    w.director.rest_until = w.clock + rest
}

step_dwellers :: proc(w: ^World, ctx: ^r.Step(Event)) {
    def := world_floor(w)

    cursor: r.Pool_Cursor

    for dweller, id in r.pool_each(&w.dwellers, &cursor) {
        if dweller.bite_cd > 0 {
            dweller.bite_cd -= 1
        }

        nearest := -1
        best := f32(100 * 100)

        for player, j in w.players {
            if !player.connected || player.hp <= 0 {
                continue
            }

            d := player.position - dweller.position
            distance := d[0] * d[0] + d[1] * d[1]

            if distance <= best {
                nearest, best = j, distance
            }
        }

        dweller.mood = 0

        if nearest >= 0 {
            target := w.players[nearest].position

            if dweller.hp <= 35 {
                dweller.mood = 2
                dweller.position = play.step_toward(dweller.position, dweller.position * 2 - target, 2)
            } else if best <= 24 * 24 {
                dweller.mood = 1

                if dweller.bite_cd == 0 {
                    dweller.bite_cd = 30
                    hurt_player(
                        w,
                        nearest,
                        10,
                        r.NO_SEAT,
                        false,
                        u64(2) << 60 | u64(id.generation) << 16 | u64(id.index),
                        ctx,
                    )
                }
            } else {
                dweller.mood = 1
                dweller.position = play.around_rect(dweller.position, target, def.rift, 4)
            }
        } else {
            dweller.position = play.around_rect(dweller.position, dweller.home, def.rift, 4)
        }
    }
}
