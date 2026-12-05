package replay_lobby_test
import "core:testing"
import r "godot:replay"
import lobby "godot:replay/lobby"
import schema "godot:replay/schema"

@(test)
ready_start_rename_and_replayable_leader_succession :: proc(t: ^testing.T) {
    l := lobby.initial(4)
    testing.expect_value(t, l.leader, r.Seat(0))
    testing.expect_value(t, lobby.text(&l.names[0]), "Seat 1")
    lobby.roster(&l, {0, 1}, {})
    guest, _ := lobby.name("Mushroom Scout 🍄")
    testing.expect_value(t, lobby.apply(&l, 1, {verb = .Profile, name = guest}), lobby.Result.Changed)
    testing.expect_value(t, lobby.apply(&l, 1, {verb = .Start}), lobby.Result.Rejected)
    testing.expect_value(t, lobby.apply(&l, 3, {verb = .Ready, ready = true}), lobby.Result.Rejected) // not present
    testing.expect_value(t, lobby.apply(&l, r.NO_SEAT, {verb = .Ready, ready = true}), lobby.Result.Rejected)
    lobby.apply(&l, 0, {verb = .Ready, ready = true})
    lobby.apply(&l, 1, {verb = .Ready, ready = true})
    testing.expect(t, lobby.all_ready(&l))
    renamed, _ := lobby.name("Renamed Scout")
    lobby.apply(&l, 1, {verb = .Profile, name = renamed})
    testing.expect(t, !lobby.all_ready(&l))
    lobby.apply(&l, 1, {verb = .Ready, ready = true})
    lobby.roster(&l, {}, {0})
    testing.expect_value(t, l.leader, r.Seat(1))
    testing.expect(t, lobby.all_ready(&l))
    testing.expect_value(t, lobby.apply(&l, 0, {verb = .Start}), lobby.Result.Rejected)
    testing.expect_value(t, lobby.apply(&l, 1, {verb = .Start}), lobby.Result.Started)
    testing.expect_value(t, lobby.apply(&l, 1, {verb = .Restart}), lobby.Result.Rejected)
    testing.expect_value(t, lobby.apply(&l, 1, {verb = .Restart}, can_restart = true), lobby.Result.Restarted)
    testing.expect_value(t, l.run, u32(2))
    testing.expect(t, lobby.valid(l))
    codec: schema.Schema
    testing.expect_value(t, schema.init(&codec, lobby.Lobby(4)).error, schema.Error.None)
    defer schema.destroy(&codec)
    bytes := make([]u8, codec.wire_size)
    defer delete(bytes)
    schema.encode(&codec, l, bytes)
    copy: lobby.Lobby(4)
    testing.expect_value(t, schema.decode(&codec, &copy, bytes).error, schema.Error.None)
    testing.expect_value(t, copy, l)
}

@(test)
automatic_start_and_connection_reset_have_explicit_rules :: proc(t: ^testing.T) {
    l := lobby.initial(2, automatic = true)
    testing.expect_value(t, l.leader, r.NO_SEAT)
    testing.expect(t, !lobby.auto_start(&l))
    lobby.roster(&l, {0, 1}, {})
    lobby.apply(&l, 0, {verb = .Ready, ready = true})
    lobby.apply(&l, 1, {verb = .Ready, ready = true})
    lobby.roster(&l, {}, {1})
    lobby.roster(&l, {1}, {})
    testing.expect(t, !lobby.all_ready(&l))
    lobby.apply(&l, 1, {verb = .Ready, ready = true})
    testing.expect(t, lobby.auto_start(&l))
    testing.expect(t, !lobby.auto_start(&l))
    testing.expect(t, lobby.valid(l))
    l.ready = {3}
    testing.expect(t, !lobby.valid(l))
    l.ready = {}
    l.present += {2} // beyond the lobby's two seats
    testing.expect(t, !lobby.valid(l))
}

@(test)
names_are_bounded_utf8_values :: proc(t: ^testing.T) {
    for value in ([]string{"", "   ", "x\nname", "x\u2028name", "bad\xff"}) {
        _, ok := lobby.name(value)
        testing.expect(t, !ok)
    }

    name, ok := lobby.name("spelunker")
    testing.expect(t, ok && lobby.name_valid(name, false))
    name.bytes[47] = 1
    testing.expect(t, !lobby.name_valid(name))
    long: [50]u8

    for &b in long {
        b = 'a'
    }

    long[46], long[47], long[48], long[49] = 0xf0, 0x9f, 0xaa, 0xa8
    clipped, valid := lobby.name(string(long[:]))
    testing.expect(t, valid && clipped.length == 46)
}

@(test)
profile_encoding_is_versioned_and_ready_can_assign_a_name_atomically :: proc(t: ^testing.T) {
    chosen, _ := lobby.name("Torch keeper")
    bytes, ok := lobby.profile_encode(chosen)
    testing.expect(t, ok)
    loaded, valid := lobby.profile_decode(bytes[:])
    testing.expect(t, valid && loaded == chosen)
    bytes[2] = 99
    _, accepted := lobby.profile_decode(bytes[:])
    testing.expect(t, !accepted)
    l := lobby.initial(2)
    lobby.roster(&l, {0, 1}, {})
    testing.expect_value(t, lobby.apply(&l, 1, {verb = .Ready, name = chosen, ready = true}), lobby.Result.Changed)
    testing.expect(t, l.names[1] == chosen && l.ready == {1})
    lobby.apply(&l, 1, {verb = .Profile, name = chosen})
    testing.expect_value(t, l.ready, r.Seats{1})
}
