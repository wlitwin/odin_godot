package replay_cave_test

import "core:testing"
import r "godot:replay"
import lobby "godot:replay/lobby"
import cave "../../examples/replay_cavecrawl/shared/cave"

// Cavecrawl's validators are generated from its field tags and invariants
// (replay_model.gen.odin); these are the values its rules accept and refuse.
@(test)
cave_generated_control_and_action_validators :: proc(t: ^testing.T) {
    testing.expect(t, cave.control_valid({move = {-1, 1}}))
    testing.expect(t, !cave.control_valid({move = {-2, 0}}))
    testing.expect(t, !cave.control_valid({move = {0, 2}}))

    testing.expect(t, cave.action_valid({verb = .Take, index = 63}))
    testing.expect(t, !cave.action_valid({verb = .Take, index = 64}))
    testing.expect(t, !cave.action_valid({verb = .None}))
    testing.expect(t, !cave.action_valid({verb = transmute(cave.Verb)u8(200)}))
    testing.expect(t, cave.action_valid({verb = .Throw, aim = {1, -1}}))
    testing.expect(t, !cave.action_valid({verb = .Throw, aim = {1.01, 0}}))
    nan := f32(0)
    nan = nan / nan
    testing.expect(t, !cave.action_valid({verb = .Throw, aim = {nan, 0}}))
    testing.expect(
        t,
        !cave.action_valid({verb = .Take, lobby = {verb = .Start}}),
        "a gameplay verb carries no lobby command",
    )

    name, _ := lobby.name("Ada")
    testing.expect(t, cave.action_valid({verb = .Lobby, lobby = {verb = .Ready, name = name, ready = true}}))
    testing.expect(t, !cave.action_valid({verb = .Lobby, index = 1, lobby = {verb = .Start}}))
    testing.expect(t, !cave.action_valid({verb = .Lobby, aim = {1, 0}, lobby = {verb = .Start}}))
    testing.expect(t, !cave.action_valid({verb = .Lobby, lobby = {verb = .None}}))
    testing.expect(t, !cave.action_valid({verb = .Lobby, lobby = {verb = transmute(lobby.Verb)u8(9)}}))
}

@(test)
cave_generated_state_validator :: proc(t: ^testing.T) {
    w := joined_world()
    testing.expect(t, cave.state_valid(w))

    for depth in ([4]u8{0, 1, 2, 3}) {
        bad := w
        bad.depth = depth
        testing.expect_value(t, cave.state_valid(bad), depth == 1 || depth == 2)
    }

    seat := w
    seat.authority_known = true
    seat.authority_seat = cave.SEATS
    testing.expect(t, !cave.state_valid(seat), "a stored authority seat at SEATS")
    seat.authority_seat = cave.SEATS - 1
    testing.expect(t, cave.state_valid(seat))
    seat.authority_known = false
    testing.expect(t, !cave.state_valid(seat), "an authority seat before any observation")

    relic := w
    relic.relic.carrier = -2
    testing.expect(t, !cave.state_valid(relic))

    for hp in ([4]i32{-1, 0, cave.MAX_HP, cave.MAX_HP + 1}) {
        player := w
        player.players[0].hp = hp
        testing.expect_value(t, cave.state_valid(player), hp >= 0 && hp <= cave.MAX_HP)
    }

    stamina := w
    stamina.players[1].stamina = cave.MAX_STAMINA + 1
    testing.expect(t, !cave.state_valid(stamina))

    for left in ([4]u16{0, 1, cave.ROCK_TTL, cave.ROCK_TTL + 1}) {
        rock := w
        _, ok := r.pool_insert(&rock.rocks, cave.Rock{left = left, shooter = 0})
        testing.expect(t, ok)
        testing.expect_value(t, cave.state_valid(rock), left >= 1 && left <= cave.ROCK_TTL)
    }

    shooter := w
    _, _ = r.pool_insert(&shooter.rocks, cave.Rock{left = 1, shooter = r.NO_SEAT})
    testing.expect(t, !cave.state_valid(shooter), "a thrown rock always has a shooter")

    dweller := w
    dweller.director.wave = 1
    dweller.director.remaining = 0
    _, _ = r.pool_insert(&dweller.dwellers, cave.Dweller{hp = 70})
    testing.expect(t, cave.state_valid(dweller))
    id, _ := r.pool_insert(&dweller.dwellers, cave.Dweller{hp = 71})
    testing.expect(t, !cave.state_valid(dweller))
    r.pool_remove(&dweller.dwellers, id)
    testing.expect(t, cave.state_valid(dweller), "a removed dweller is not checked")
    dweller.dwellers.count += 1
    testing.expect(t, !cave.state_valid(dweller), "a pool count that disagrees with its live slots")

    lobby := w
    lobby.lobby.present = {cave.SEATS}
    testing.expect(t, !cave.state_valid(lobby))

    floor := w
    floor.floors[1].gems = 100
    testing.expect(t, !cave.state_valid(floor), "a floor definition outside its limits")
}
