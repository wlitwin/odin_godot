package sample

import r "godot:replay"
import net "godot:replay/net"
import own "godot:replay/owned"

CONTENT :: u64(0x4f574e4544503331)

World :: struct {
    body:      own.State(own.Pose3),
    transfers: u32,
}

Control :: own.Sample(own.Pose3)

rules :: proc() -> own.Rules(own.Pose3) {
    return {valid = proc(user: rawptr, pose: own.Pose3) -> bool {
            return own.pose3_valid(pose, {{-10000, -10000, -10000}, {10000, 10000, 10000}, 1000, 100})
        }}
}

initial :: proc() -> World {
    w: World
    assert(
        own.init(
            &w.body,
            {1, 0, 1},
            1,
            0,
            1,
            own.Pose3{position = {2, 10, 2}, rotation = {0, 0, 0, 1}, linear = {2, 3, 1}, angular = {1, 2, 3}},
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
            if own.bind_epoch(&w.body, ctx.epoch, ctx.tick) != .None {
                r.abort(ctx)
                return
            }

            for control, i in controls {
                if control.sequence != 0 {
                    if own.accept(&w.body, u16(r.seat_number(r.Seat(i))), control, ctx.tick, rules()).transferred {
                        w.transfers += 1
                    }
                }
            }

            if ctx.tick == 90 {
                assert(own.offer(&w.body, 2, ctx.tick, 120) == .None)
            }
        },
        control_valid = proc(c: Control) -> bool {
            return own.sample_valid(c, rules())
        },
        state_valid = proc(w: World) -> bool {
            return own.valid(w.body, rules())
        },
        hold = proc(c: Control) -> Control {
            return c
        },
    }
}
