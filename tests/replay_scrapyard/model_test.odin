package replay_scrapyard_test

import "core:testing"
import r "godot:replay"
import net "godot:replay/net"
import play "godot:replay/play"
import arena "../../examples/replay_scrapyard/shared/arena"
import game "../../examples/replay_scrapyard/shared/game"

// Scrapyard's validators are generated from its field tags and its
// world_invariant and action_invariant (replay_model.gen.odin); these are the
// boundary values its rules accept and refuse.
@(test)
scrapyard_generated_control_and_action_validators :: proc(t: ^testing.T) {
    nan, inf := f32(0), f32(1)
    nan = nan / nan
    inf = inf / 0
    testing.expect(t, game.control_valid({move = {1, -1}, aim = {-1, 1}, fire = true}))
    testing.expect(t, !game.control_valid({move = {1.0001, 0}}))
    testing.expect(t, !game.control_valid({aim = {0, -1.5}}))
    testing.expect(t, !game.control_valid({move = {nan, 0}}), "NaN is outside every float range")
    testing.expect(t, !game.control_valid({aim = {inf, 0}}))
    c := game.Control {
        move   = {0.5, 0},
        revive = true,
    }
    testing.expect(t, game.hold(c) == c, "a missing control repeats the last one")

    testing.expect(t, game.action_valid({kind = .Ready, ready = true}))
    testing.expect(t, !game.action_valid({kind = transmute(game.Action_Kind)u8(13)}), "an undeclared kind")
    testing.expect(t, !game.action_valid({kind = .Ready, profile = {meta = {parts = 16}}}))
    testing.expect(t, !game.action_valid({kind = .Ready, profile = {look = game.LOOKS}}))

    for item in u8(0) ..= 6 {
        testing.expect_value(t, game.action_valid({kind = .Buy, item = item}), item >= 1 && item <= 5)
        testing.expect_value(t, game.action_valid({kind = .Workshop, item = item}), item <= 3)
    }

    testing.expect(t, game.action_valid({kind = .Dash, aim = {1, 0}}))
    testing.expect(t, !game.action_valid({kind = .Dash, aim = {1.5, 0}}))
    testing.expect(t, !game.action_valid({kind = .Dash, aim = {1, 0}, aim_is_point = true}))
    testing.expect(t, game.action_valid({kind = .Cast, slot = 1, aim = {0, -1}}))
    testing.expect(t, !game.action_valid({kind = .Cast, slot = 2, aim = {0, -1}}))
    testing.expect(
        t,
        game.action_valid({kind = .Cast, aim = {game.POINT_LIMIT, -game.POINT_LIMIT}, aim_is_point = true}),
    )
    testing.expect(t, !game.action_valid({kind = .Cast, aim = {65537, 0}, aim_is_point = true}))
    testing.expect(t, !game.action_valid({kind = .Cast, aim = {nan, 0}, aim_is_point = true}))

    edit := game.Action {
        kind = .Dev_Edit,
        development = {kind = .Hurt, seat = game.SEATS - 1, amount = 255},
    }
    testing.expect(t, game.action_valid(edit))
    edit.development.seat = game.SEATS
    testing.expect(t, !game.action_valid(edit), "a development seat at SEATS")
    edit.development.seat = r.NO_SEAT
    testing.expect(t, !game.action_valid(edit), "a development command names a seat")
    edit.development = {
        kind = transmute(game.Development_Kind)u8(6),
        seat = 0,
    }
    testing.expect(t, !game.action_valid(edit), "an undeclared development kind")
    testing.expect(
        t,
        !game.action_valid({kind = .Ready, development = {kind = .Smite}, ready = true}),
        "only Dev_Edit carries a development command",
    )

    handle := r.Handle(game.Turret) {
        index      = game.MAX_TURRETS - 1,
        generation = 1,
    }
    testing.expect(t, game.action_valid({kind = .Turret_Mount, turret = handle}))
    handle.index = game.MAX_TURRETS
    testing.expect(t, !game.action_valid({kind = .Turret_Mount, turret = handle}))
    testing.expect(t, !game.action_valid({kind = .Ready, turret = {index = 0, generation = 1}}))
}

@(test)
scrapyard_generated_state_validator_fields :: proc(t: ^testing.T) {
    w := yard()
    testing.expect(t, game.state_valid(w))

    floor := w
    floor.floor = 0
    floor.layout = arena.generate(floor.seed, 0)
    testing.expect(t, !game.state_valid(floor), "floor 0, even with its own layout")

    for hp in u8(0) ..= 11 {
        x := w
        x.starting_hp = hp
        testing.expect_value(t, game.state_valid(x), hp >= 1 && hp <= 10)
    }

    for count in ([3]u8{game.MAX_MOBS, game.MAX_MOBS + 1, 255}) {
        x := w
        x.encounter_count = count
        testing.expect_value(t, game.state_valid(x), count <= game.MAX_MOBS)
    }

    for host in ([5]r.Seat{r.NO_SEAT, 0, game.SEATS - 1, game.SEATS, -2}) {
        x := w
        x.host = host
        testing.expect_value(t, game.state_valid(x), host == r.NO_SEAT || (host >= 0 && int(host) < game.SEATS))
    }

    stage := w
    stage.stage = transmute(game.Stage)u8(4)
    testing.expect(t, !game.state_valid(stage))

    for aim in ([4]f32{-1, 1, 1.0001, -1.5}) {
        x := w
        x.players[0].aim = {0, aim}
        testing.expect_value(t, game.state_valid(x), aim >= -1 && aim <= 1)
    }

    for speed in ([4]f32{game.DASH_SPEED, -game.DASH_SPEED, game.DASH_SPEED + 1, -game.DASH_SPEED - 1}) {
        x := w
        x.players[2].dash_velocity = {speed, 0}
        testing.expect_value(t, game.state_valid(x), abs(speed) <= game.DASH_SPEED)
    }

    for parts in ([3]u8{0, 15, 16}) {
        x := w
        x.players[1].parts = parts
        testing.expect_value(t, game.state_valid(x), parts <= 15)
    }

    query := w
    query.players[0].last_query = transmute(net.View_Status)u8(5)
    testing.expect(t, !game.state_valid(query))
    mode := w
    mode.players[3].gun.mode = transmute(play.Gun_Mode)u8(3)
    testing.expect(t, !game.state_valid(mode), "a gun mode is a declared member for every player")
    margin := w
    margin.players[0].position = {arena.MARGIN - 1, 1040}
    testing.expect(t, !game.state_valid(margin), "world_invariant keeps players inside the arena margin")
    health := w
    health.players[0].hp = game.max_health(health.players[0].parts) + 1
    testing.expect(t, !game.state_valid(health), "world_invariant bounds health by the player's parts")
}

@(test)
scrapyard_generated_state_validator_pools :: proc(t: ^testing.T) {
    w := yard()
    generation := w.players[0].generation

    for ttl in ([4]u16{0, 1, 600, 601}) {
        x := w
        shot := game.Shot {
            seat       = 0,
            generation = generation,
            serial     = 1,
            position   = {500, 1040},
            velocity   = {100, -100},
            ttl        = ttl,
        }
        _, ok := r.pool_insert(&x.shots, shot)
        testing.expect(t, ok)
        testing.expect_value(t, game.state_valid(x), ttl >= 1 && ttl <= 600)
    }

    shots := w
    id, _ := r.pool_insert(
        &shots.shots,
        game.Shot{seat = 0, generation = generation, serial = 1, position = {500, 1040}, ttl = 9},
    )
    testing.expect(t, game.state_valid(shots))
    shot, _ := r.pool_get(&shots.shots, id)
    shot.velocity = {100.5, 0}
    testing.expect(t, !game.state_valid(shots))
    shot.velocity = {}
    shot.kind = transmute(game.Shot_Kind)u8(3)
    testing.expect(t, !game.state_valid(shots), "a live shot's kind is a declared member")
    shot.kind = .Ballistic
    shot.seat = game.SEATS
    testing.expect(t, !game.state_valid(shots))
    shot.seat = 0
    shots.shots.count += 1
    testing.expect(t, !game.state_valid(shots), "a pool count that disagrees with its live slots")
    shots.shots.count -= 1
    r.pool_remove(&shots.shots, id)
    testing.expect(t, game.state_valid(shots), "a removed shot is not checked")
    shots.shots.values[id.index].ttl = 9
    testing.expect(t, !game.state_valid(shots), "world_invariant keeps free pool slots zero")

    flashes := w
    flash_id, _ := r.pool_insert(
        &flashes.flashes,
        game.Flash {
            kind = .Lance,
            seat = 0,
            generation = generation,
            serial = 1,
            origin = {-game.POINT_LIMIT, 1040},
            end = {game.POINT_LIMIT, 1040},
            radius = 1000,
            until = 10,
        },
    )
    testing.expect(t, game.state_valid(flashes))
    flash, _ := r.pool_get(&flashes.flashes, flash_id)
    flash.radius = 1000.5
    testing.expect(t, !game.state_valid(flashes))
    flash.radius = -0.5
    testing.expect(t, !game.state_valid(flashes))
    flash.radius = 0
    flash.origin[0] = -65537
    testing.expect(t, !game.state_valid(flashes), "a bound may name a negated constant")
    flash.origin[0] = 0
    nan := f32(0)
    nan = nan / nan
    flash.end[1] = nan
    testing.expect(t, !game.state_valid(flashes))

    lobs := w
    lob_id, _ := r.pool_insert(
        &lobs.lobs,
        game.Lob {
            position = {600, 1040},
            velocity = {-100, 100},
            left = 10,
            ability = 1,
            credit = {0, generation},
            serial = 1,
        },
    )
    testing.expect(t, game.state_valid(lobs))
    lob, _ := r.pool_get(&lobs.lobs, lob_id)
    lob.position = {game.POINT_LIMIT + 1, 0}
    testing.expect(t, !game.state_valid(lobs))
    lob.position = {600, 1040}
    lob.credit.seat = -3
    testing.expect(t, !game.state_valid(lobs))

    turrets := w
    turret_id, _ := r.pool_insert(
        &turrets.turrets,
        game.Turret {
            position = {600, 1040},
            aim = {1, 0},
            ability = 7,
            ammo = 1,
            deployed_by = {0, generation},
            operator = game.NO_CREDIT,
        },
    )
    testing.expect(t, game.state_valid(turrets))
    turret, _ := r.pool_get(&turrets.turrets, turret_id)
    turret.aim = {1.5, 0}
    testing.expect(t, !game.state_valid(turrets))

    m := game.model()
    testing.expect(t, m.step_view != nil && m.action != nil && m.reset_player != nil && m.hold != nil)
    testing.expect(t, m.control_valid != nil && m.action_valid != nil && m.state_valid != nil)
    testing.expect(t, m.action_admit != nil && m.event_owner != nil && m.event_policy != nil)
    testing.expect_value(t, m.replication.id, game.PUBLIC_WORLD_POLICY)
    testing.expect_value(t, m.group.id, game.PUBLIC_PREDICTION)
    testing.expect_value(t, m.authority.id, game.SUCCESSION_POLICY)
    testing.expect(t, m.action_schedule.timing != nil)
    testing.expect(t, !m.action_admit(nil, 0, {kind = .Dev_Spawn}), "the model refuses development commands")
}
