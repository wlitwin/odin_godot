package replay_net_test

import "core:testing"
import r "godot:replay"
import rgd "godot:replay/godot"

Sample_World :: struct {
    x:         [2]i32,
    aim:       [2][2]f32,
    heat:      [2]f64,
    connected: r.Seats,
}

@(test)
sample_value_blends_values_present_at_both_ends_and_selects_the_rest :: proc(t: ^testing.T) {
    x :: proc(w: Sample_World, seat: r.Seat) -> (f32, bool) {
        return f32(w.x[seat]), seat in w.connected
    }

    aim :: proc(w: Sample_World, seat: r.Seat) -> ([2]f32, bool) {
        return w.aim[seat], seat in w.connected
    }

    heat :: proc(w: Sample_World, seat: r.Seat) -> (f64, bool) {
        return w.heat[seat], true
    }

    // Seat 0 is connected at both ends; seat 1 leaves before the upper frame.
    sample := rgd.Render_Sample(Sample_World) {
        from = {tick = 10, state = {x = {100, 300}, aim = {{0, 1}, {1, 0}}, heat = {1, 0}, connected = {0, 1}}},
        to = {tick = 12, state = {x = {200, 500}, aim = {{1, 0}, {0, 1}}, heat = {2, 4}, connected = {0}}},
        alpha = 0.25,
    }

    value, present := rgd.sample_value(sample, r.Seat(0), x)
    testing.expect(t, present && value == 125)
    vector, seen := rgd.sample_value(sample, r.Seat(0), aim)
    testing.expect(t, seen && vector == [2]f32{0.25, 0.75})
    wide, known := rgd.sample_value(sample, r.Seat(1), heat)
    testing.expect(t, known && wide == 1)

    // Below the upper end the lower frame is selected: still present, unblended.
    value, present = rgd.sample_value(sample, r.Seat(1), x)
    testing.expect(t, present && value == 300)

    // Once alpha reaches 1 the upper frame is selected, where seat 1 is absent.
    sample.alpha = 1
    value, present = rgd.sample_value(sample, r.Seat(1), x)
    testing.expect(t, !present && value == 500)
    value, present = rgd.sample_value(sample, r.Seat(0), x)
    testing.expect(t, present && value == 200)

    // A host or predicted sample has one frame at both ends.
    sample.to, sample.alpha = sample.from, 0
    value, present = rgd.sample_value(sample, r.Seat(1), x)
    testing.expect(t, present && value == 300)
}
