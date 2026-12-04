package replay_net_test

import "core:testing"
import r "godot:replay"
import net "godot:replay/net"

// Every seat a callback of the 2-seat test model received, and how many were
// out of range. Server and client timelines share one recorder.
Seat_Recorder :: struct {
    joined, left, fresh, acted, admitted: r.Seats,
    out_of_range:                         int,
}

@(private = "file")
seat_note :: proc(recorder: ^Seat_Recorder, into: ^r.Seats, seats: r.Seats) {
    for seat in seats {
        if seat < 0 || seat >= 2 {
            recorder.out_of_range += 1
        }
    }

    into^ += seats
}

@(private = "file")
seat_model :: proc(recorder: ^Seat_Recorder) -> net.Model(World, Control, Action, Event, 2) {
    m := model()
    m.user = recorder
    m.action_admission_user = recorder
    m.step = proc(w: ^World, controls: [2]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
        recorder := cast(^Seat_Recorder)ctx.user
        seat_note(recorder, &recorder.joined, joins)
        seat_note(recorder, &recorder.left, leaves)
        model_step(w, controls, joins, leaves, ctx)
    }
    m.action = proc(w: ^World, seat: r.Seat, action: Action, ctx: ^r.Step(Event)) -> bool {
        recorder := cast(^Seat_Recorder)ctx.user
        seat_note(recorder, &recorder.acted, {seat})
        return model_action(w, seat, action, ctx)
    }
    m.reset_player = proc(w: ^World, seat: r.Seat, ctx: ^r.Step(Event)) {
        recorder := cast(^Seat_Recorder)ctx.user
        seat_note(recorder, &recorder.fresh, {seat})
        w.players[seat] = {}
    }
    m.action_admit = proc(user: rawptr, seat: r.Seat, _: Action) -> bool {
        recorder := cast(^Seat_Recorder)user
        seat_note(recorder, &recorder.admitted, {seat})
        return true
    }
    return m
}

// The authority admits each player's action under the seat it was given, and
// every callback receives seats below the model's seat count, counted from 0.
@(test)
admitted_actions_reach_callbacks_under_their_zero_based_seat :: proc(t: ^testing.T) {
    f: Fixture
    fixture_init(&f)
    defer fixture_destroy(&f)
    recorder: Seat_Recorder
    f.server.model = seat_model(&recorder)

    for &client in f.clients {
        client.model = seat_model(&recorder)
    }

    for _ in 0 ..< 30 {
        fixture_step(&f)
    }

    testing.expect_value(t, net.client_seat(&f.clients[0]), r.Seat(0))
    testing.expect_value(t, net.client_seat(&f.clients[1]), r.Seat(1))
    testing.expect_value(t, net.client_seat(&f.clients[2]), r.NO_SEAT) // the spectator
    testing.expect_value(t, net.server_seat(&f.server), r.NO_SEAT) // dedicated
    testing.expect_value(t, recorder.joined, r.Seats{0, 1})
    testing.expect_value(t, recorder.fresh, r.Seats{0, 1})

    _, first := net.client_issue(&f.clients[0], Action{take = true})
    _, second := net.client_issue(&f.clients[1], Action{take = true})
    testing.expect_value(t, first, net.Error.None)
    testing.expect_value(t, second, net.Error.None)

    for _ in 0 ..< 40 {
        fixture_step(&f)
    }

    testing.expect_value(t, recorder.admitted, r.Seats{0, 1})
    testing.expect_value(t, recorder.acted, r.Seats{0, 1})
    testing.expect_value(t, recorder.left, r.Seats{})
    testing.expect_value(t, recorder.out_of_range, 0)

    connection, live := net.server_seat_connection(&f.server, 1)
    testing.expect(t, live)
    testing.expect_value(t, connection.seat, r.Seat(1))
    _, missing := net.server_seat_connection(&f.server, 2)
    testing.expect(t, !missing)
    _, none := net.server_seat_connection(&f.server, r.NO_SEAT)
    testing.expect(t, !none)

    // The winner's event and verdict name the acting seat, not a seat number.
    frame, _ := r.current(&f.server.timeline)
    winner := frame.state.players[0].bag == 5 ? r.Seat(0) : r.Seat(1)
    testing.expect_value(t, frame.state.players[winner].bag, u32(5))
}

// A hosting authority plays the seat it names; out-of-range host seats are
// refused before the runner starts.
@(test)
a_host_acts_under_its_own_seat :: proc(t: ^testing.T) {
    recorder: Seat_Recorder
    s: Server
    defer net.server_destroy(&s)
    testing.expect_value(
        t,
        net.server_init(&s, r.Frame(World){state = {chest = 5}}, seat_model(&recorder), {}, host_seat = 1),
        net.Error.None,
    )
    testing.expect_value(t, net.server_seat(&s), r.Seat(1))
    _, issued := net.server_issue(&s, Action{take = true})
    testing.expect_value(t, issued, net.Error.None)
    testing.expect_value(t, net.server_step(&s), net.Error.None)
    testing.expect_value(t, recorder.joined, r.Seats{1})
    testing.expect_value(t, recorder.acted, r.Seats{1})
    testing.expect_value(t, recorder.admitted, r.Seats{1})
    frame, _ := r.current(&s.timeline)
    testing.expect_value(t, frame.state.players[1].bag, u32(5))

    for seat in ([3]r.Seat{2, 64, -2}) {
        refused: Server
        report: net.Setup_Report
        testing.expect_value(
            t,
            net.server_init(
                &refused,
                r.Frame(World){state = {chest = 5}},
                model(),
                {},
                host_seat = seat,
                setup = &report,
            ),
            net.Error.Invalid_Config,
        )
        testing.expect_value(t, net.setup_path(&report), "host_seat")
        net.server_destroy(&refused)
    }
}

// Batches carry seats in the r.Seats bit layout. One naming a seat at or above
// the seat count is refused before any callback runs, so replayed and recorded
// batches keep the same guarantee as live ones.
@(test)
a_batch_naming_a_seat_beyond_the_model_is_refused_before_callbacks :: proc(t: ^testing.T) {
    recorder: Seat_Recorder
    m := seat_model(&recorder)
    runner := net.recording_model(&m)
    events: [net.WIRE_EVENTS]r.Occurrence(net.Net_Event(Event))

    run :: proc(
        runner: ^$R,
        input: net.Batch(Control, Action, 2),
        events: []r.Occurrence(net.Net_Event(Event)),
    ) -> r.Error {
        state := World {
            chest = 5,
        }
        ctx := r.Step(net.Net_Event(Event)) {
            tick   = 1,
            epoch  = 1,
            events = events,
            user   = runner.user,
        }
        runner.step(&state, input, &ctx)
        return ctx.error
    }

    beyond := [?]net.Batch(Control, Action, 2){{joins = 1 << 2}, {leaves = 1 << 63}, {fresh = 1 << 5}}

    for input in beyond {
        testing.expect_value(t, run(&runner, input, events[:]), r.Error.Aborted)
    }

    testing.expect_value(t, recorder, Seat_Recorder{})

    // Index i of a batch is seat i.
    acting: net.Batch(Control, Action, 2)
    acting.joins = 0b11
    acting.has_action[1] = true
    acting.actions[1] = {
        take = true,
    }
    acting.sequences[1] = 1
    testing.expect_value(t, run(&runner, acting, events[:]), r.Error.None)
    testing.expect_value(t, recorder.joined, r.Seats{0, 1})
    testing.expect_value(t, recorder.acted, r.Seats{1})
    testing.expect_value(t, recorder.out_of_range, 0)
}

// An event_owner result must be NO_SEAT or a seat of the model; any other
// owner fails the tick instead of reaching recipients.
@(test)
an_event_owner_beyond_the_model_fails_the_tick :: proc(t: ^testing.T) {
    owners := [?]proc(e: Event) -> r.Seat{proc(e: Event) -> r.Seat {
            return e.seat
        }, proc(_: Event) -> r.Seat {
            return r.NO_SEAT
        }, proc(_: Event) -> r.Seat {
            return 2
        }}
    expected := [?]r.Error{.None, .None, .Invalid_Event}

    for owner, i in owners {
        m := model()
        m.event_owner = owner
        runner := net.recording_model(&m)
        events: [net.WIRE_EVENTS]r.Occurrence(net.Net_Event(Event))
        state := World {
            chest = 5,
        }
        ctx := r.Step(net.Net_Event(Event)) {
            tick   = 1,
            epoch  = 1,
            events = events[:],
            user   = runner.user,
        }
        input: net.Batch(Control, Action, 2)
        input.joins = 0b1
        input.has_action[0] = true
        input.actions[0] = {
            take = true,
        }
        input.sequences[0] = 1
        runner.step(&state, input, &ctx)
        testing.expect_value(t, ctx.error, expected[i])

        if ctx.error == .None {
            gameplay := events[1].value
            testing.expect_value(t, gameplay.kind, net.Event_Kind.Gameplay)
            testing.expect_value(t, gameplay.seat, i == 0 ? r.Seat(0) : r.NO_SEAT)
            verdict := events[0].value
            testing.expect_value(t, verdict.kind, net.Event_Kind.Action_Result)
            testing.expect_value(t, verdict.seat, r.Seat(0))
        }
    }
}
