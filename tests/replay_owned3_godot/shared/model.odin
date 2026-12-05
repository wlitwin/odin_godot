package sample

import r "godot:replay"
import net "godot:replay/net"
import owned "godot:replay/owned"

CONTENT :: u64(0x4f574e4544503331)

World :: struct {
    body:      owned.State(owned.Pose3),
    transfers: u32,
}

Control :: owned.Sample(owned.Pose3)

rules :: proc() -> owned.Rules(owned.Pose3) {
    return {valid = proc(user: rawptr, pose: owned.Pose3) -> bool {
            return owned.pose3_valid(pose, {{-10000, -10000, -10000}, {10000, 10000, 10000}, 1000, 100})
        }}
}

initial :: proc() -> World {
    w: World
    assert(
        owned.init(
            &w.body,
            {1, 0, 1},
            1,
            0,
            1,
            owned.Pose3{position = {2, 10, 2}, rotation = {0, 0, 0, 1}, linear = {2, 3, 1}, angular = {1, 2, 3}},
            rules(),
        ) ==
        .None,
    )
    return w
}

model :: proc() -> net.Model(World, Control, u8, u8, 2) {
    return {
        control_timing = .Latest_Observation,
        step = proc(w: ^World, controls: [2]Control, joins, leaves: r.Seats, ctx: ^r.Step(u8)) {
            if owned.bind_epoch(&w.body, ctx.epoch, ctx.tick) != .None {
                r.abort(ctx)
                return
            }

            for control, i in controls {
                if control.sequence != 0 {
                    if owned.accept(&w.body, u16(r.seat_number(r.Seat(i))), control, ctx.tick, rules()).transferred {
                        w.transfers += 1
                    }
                }
            }

            if ctx.tick == 90 {
                assert(owned.offer(&w.body, 2, ctx.tick, 120) == .None)
            }
        },
        control_valid = proc(c: Control) -> bool {
            return owned.sample_valid(c, rules())
        },
        state_valid = proc(w: World) -> bool {
            return owned.valid(w.body, rules())
        },
        hold = proc(c: Control) -> Control {
            return c
        },
    }
}
