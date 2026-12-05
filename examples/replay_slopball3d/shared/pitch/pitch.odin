//gd:replay_model
package slop_pitch3

import "core:math"
import r "godot:replay"
import net "godot:replay/net"
import owned "godot:replay/owned"
import play "godot:replay/play"
import view "godot:replay/view"
import lobby "godot:replay/lobby"

SEATS :: 4
CONTENT :: u64(0x52534c4f50334434)
INTENT_STRIDE :: f32(0.015)
KICKER_SPEED :: f32(3.75)
KICK_REACH :: f32(0.65)
KICK_POWER :: f32(6.5)
KICK_LOFT :: f32(2.2)
DRIBBLE_R :: f32(0.55)
DRIBBLE_NUDGE :: f32(0.35)
TOUCH_R :: f32(1.1)
CONTACT_R :: f32(0.55)
GRANT_EDGE :: f32(0.3)
BALL_SLOW :: f32(1.5)
GRANT_TICKS :: u64(27)
CHALLENGE_TICKS :: u64(18)
KICKOFF_TICKS :: u64(72)

Player :: struct {
    initialized, connected, named: bool,
    body:                          owned.State(owned.Pose3),
    stride_scope:                  owned.Scope,
    stride_position:               [2]f32,
}

World :: struct {
    players:                                           [SEATS]Player,
    names:                                             [SEATS]lobby.Name,
    manual_start:                                      bool,
    ball:                                              owned.State(owned.Pose3),
    tick, kickoff_until, grant_after, challenge_since: u64,
    challenger:                                        u16 `replay:"range=0:SEATS"`, // the owner id closing in on the ball; 0 for nobody
    started:                                           bool,
    round:                                             u32,
    minimum:                                           u8 `replay:"range=1:SEATS"`,
    goals_to:                                          u8 `replay:"range=1:255"`,
    left, right:                                       u8,
    won:                                               u8 `replay:"range=0:2"`,
    handoffs, rejected:                                u32,
}

Action :: struct {
    start:         bool,
    name:          lobby.Name,
    restart_round: u32,
}

Control :: struct {
    player, ball: owned.Sample(owned.Pose3),
    intent:       [2]i8 `replay:"range=-1:1"`,
}

Event_Kind :: enum u8 {
    Started,
    Offer,
    Handoff,
    Goal,
    Reset,
}

Event :: struct {
    round:    u32,
    kind:     Event_Kind,
    owner:    u16,
    revision: u64,
    position: [3]f32,
    score:    [2]u8,
}

rules :: proc() -> owned.Rules(owned.Pose3) {
    return {valid = proc(user: rawptr, value: owned.Pose3) -> bool {
            return owned.pose3_valid(value, {{-2, -2, -2}, {18, 10, 11}, 50, 150})
        }, transition = proc(user: rawptr, before, after: owned.Pose3, elapsed: u64) -> bool {
            distance := after.position - before.position
            allowed := f64(min(elapsed, 600) + 12) * 50 / 60
            return(
                f64(distance[0]) * f64(distance[0]) +
                    f64(distance[1]) * f64(distance[1]) +
                    f64(distance[2]) * f64(distance[2]) <=
                allowed * allowed \
            )
        }}
}

// Owned states name their owner by an owner id: a seat's id is its seat number
// (the seat plus one), and 0 is nobody.
owner_id :: proc(seat: r.Seat) -> u16 {
    return u16(r.seat_number(seat))
}

owner_seat :: proc(id: u16) -> r.Seat {
    return id == 0 ? r.NO_SEAT : r.Seat(id - 1)
}

// Seats alternate between the left team (1) and the right team (2).
team :: proc(seat: r.Seat) -> u8 {
    return seat % 2 == 0 ? 1 : 2
}

spawn :: proc(seat: r.Seat) -> owned.Pose3 {
    offsets := [4]f32{-1.75, 1.75, -3, 3}
    return {
        position = {team(seat) == 1 ? f32(5) : 11, 0, 4.5 + offsets[(int(seat) / 2) % len(offsets)]},
        rotation = {0, 0, 0, 1},
    }
}

initial :: proc(dedicated: bool = false, minimum: u8 = 1, goals_to: u8 = 3, manual_start: bool = false) -> World {
    w := World {
        round        = 1,
        minimum      = minimum,
        goals_to     = goals_to,
        manual_start = manual_start,
    }

    for &name, i in w.names {
        name = lobby.seat_name(r.Seat(i))
    }

    for &player, i in w.players {
        seat := r.Seat(i)
        assert(owned.init(&player.body, {1, u32(i), 1}, 1, 0, owner_id(seat), spawn(seat), rules()) == .None)
        reset_stride(&player)
    }

    // A player host starts with the ball; a dedicated server leaves it unowned.
    host := dedicated ? r.NO_SEAT : 0
    assert(
        owned.init(
            &w.ball,
            {2, 0, 1},
            1,
            0,
            owner_id(host),
            owned.Pose3{position = {8, 0.2, 4.5}, rotation = {0, 0, 0, 1}},
            rules(),
        ) ==
        .None,
    )
    return w
}

// Owned samples stay within the pose rules.
control_invariant :: proc(c: Control) -> bool {
    return owned.sample_valid(c.player, rules()) && owned.sample_valid(c.ball, rules())
}

// The rules the field tags cannot state: the round, names, the score against
// its target and the owned ball and player streams.
world_invariant :: proc(w: World) -> bool {
    if w.round == 0 {
        return false
    }

    for name in w.names {
        if !lobby.name_valid(name, false) {
            return false
        }
    }

    for player in w.players {
        if player.connected && !player.initialized {
            return false
        }
    }

    if w.left > w.goals_to || w.right > w.goals_to || !owned.valid(w.ball, rules()) {
        return false
    }

    if w.ball.owner > SEATS ||
       w.ball.pending.owner > SEATS ||
       w.ball.key.kind != 2 ||
       w.ball.key.index != 0 ||
       w.ball.changed_at > w.tick {
        return false
    }

    for player, i in w.players {
        if !owned.valid(player.body, rules()) ||
           player.body.owner != owner_id(r.Seat(i)) ||
           player.body.key.kind != 1 ||
           player.body.key.index != u32(i) ||
           player.body.changed_at > w.tick ||
           player.body.epoch != w.ball.epoch {
            return false
        }
    }

    for player in w.players {
        if player.stride_scope != owned.scope(player.body) {
            return false
        }

        pose := player.body.value
        pose.position[0], pose.position[2] = player.stride_position[0], player.stride_position[1]

        if !rules().valid(nil, pose) {
            return false
        }
    }

    return true
}

// This game's other engine-free Replay instantiation. Model and Net_Event are
// generated beside the validators in replay_model.gen.odin; the Godot-facing
// ones are declared beside the main script in scripts/.
Checkpoint :: net.Checkpoint(World, Control, Action, SEATS)

model :: proc() -> Model {
    m := model_callbacks()
    m.control_timing = .Latest_Observation
    return m
}

// Every event waits for confirmation before it is presented.
event_policy :: proc(event: Event) -> view.Policy {
    return .Confirmed
}

reset_player :: proc(w: ^World, seat: r.Seat, ctx: ^r.Step(Event)) {
    player := &w.players[seat]
    player.initialized, player.named = true, false
    w.names[seat] = lobby.seat_name(seat)
    generation := player.body.key.generation

    if generation == max(u32) {
        r.abort(ctx)
        return
    }

    player.body = {}

    if owned.init(
           &player.body,
           {1, u32(seat), generation + 1},
           ctx.epoch,
           ctx.tick,
           owner_id(seat),
           spawn(seat),
           rules(),
       ) !=
       .None {
        r.abort(ctx)
    }

    reset_stride(player)
}

emit :: proc(w: ^World, ctx: ^r.Step(Event), kind: Event_Kind, owner: u16 = 0) {
    r.emit(
        ctx,
        u64(w.round) << 32 | 100,
        u64(kind),
        Event {
            w.round,
            kind,
            owner,
            kind == .Offer ? w.ball.pending.revision : w.ball.revision,
            w.ball.value.position,
            {w.left, w.right},
        },
    )
}

step :: proc(w: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
    w.tick = ctx.tick

    for &player, i in w.players {
        seat := r.Seat(i)

        if seat in joins {
            if !player.initialized {
                reset_player(w, seat, ctx)
            }

            player.connected = true
            reset_stride(&player)
        }

        if seat in leaves {
            player.connected = false
        }

        if owned.bind_epoch(&player.body, ctx.epoch, ctx.tick) != .None {
            r.abort(ctx)
            return
        }

        if player.stride_scope != owned.scope(player.body) {
            reset_stride(&player)
        }

        if w.started && player.connected && controls[i].player.sequence != 0 {
            result := owned.accept(&player.body, owner_id(seat), controls[i].player, ctx.tick, rules())

            if result.error != .None {
                w.rejected += 1
            }
        }
    }

    if owned.bind_epoch(&w.ball, ctx.epoch, ctx.tick) != .None {
        r.abort(ctx)
        return
    }

    // first: the owner id of the lowest connected seat, 0 when nobody is.
    count, first := 0, u16(0)

    for player, i in w.players {
        if player.connected {
            count += 1

            if first == 0 {
                first = owner_id(r.Seat(i))
            }
        }
    }

    if !w.started && !w.manual_start && count >= int(w.minimum) {
        w.started, w.kickoff_until = true, ctx.tick + KICKOFF_TICKS
        emit(w, ctx, .Started)
    }

    if holder := owner_seat(w.ball.owner); holder == r.NO_SEAT || !w.players[holder].connected {
        if first != w.ball.owner {
            owned.cut(&w.ball, first, w.ball.value, ctx.tick, rules())
        }
    }

    if w.ball.pending.revision != 0 && !w.players[owner_seat(w.ball.pending.owner)].connected {
        owned.cancel(&w.ball, ctx.tick)
    }

    owned.expire(&w.ball, ctx.tick)

    if !w.started {
        return
    }

    // Current-owner samples precede candidates, so commit always wins the tick.
    previous_owner := w.ball.owner

    for pass in 0 ..< 2 {
        for control, i in controls {
            owner := owner_id(r.Seat(i))

            if !w.players[i].connected || control.ball.sequence == 0 || (owner == previous_owner) != (pass == 0) {
                continue
            }

            result := owned.accept(&w.ball, owner, control.ball, ctx.tick, rules())

            if result.error != .None {
                w.rejected += 1
            }

            if result.transferred {
                w.handoffs += 1
                w.grant_after = ctx.tick + GRANT_TICKS
                w.challenger = 0
                emit(w, ctx, .Handoff, owner)
            }
        }
    }

    if !w.started || w.won != 0 || ctx.tick < w.kickoff_until {
        return
    }

    ball := w.ball.value

    if ball.position[2] >= 3.25 && ball.position[2] <= 5.75 {
        scored := ball.position[0] < 0.15 ? u8(2) : ball.position[0] > 15.85 ? u8(1) : 0

        if scored != 0 {
            if scored == 1 {
                w.left += 1
            } else {
                w.right += 1
            }

            emit(w, ctx, .Goal, u16(scored))

            if w.left >= w.goals_to || w.right >= w.goals_to {
                w.won = scored
                return
            }

            owned.cut(
                &w.ball,
                first,
                owned.Pose3{position = {8, 0.2, 4.5}, rotation = {0, 0, 0, 1}},
                ctx.tick,
                rules(),
            )
            w.kickoff_until, w.challenger = ctx.tick + KICKOFF_TICKS, 0
            emit(w, ctx, .Reset)
            return
        }
    }

    if ctx.tick < w.grant_after || w.ball.pending.revision != 0 {
        return
    }

    best, best_distance, current_distance := u16(0), TOUCH_R * TOUCH_R, f32(1e9)

    for &player, i in w.players {
        if !player.connected {
            continue
        }

        position := stride_position(player.body.value)
        moved := abs(position[0] - player.stride_position[0]) + abs(position[1] - player.stride_position[1])
        player.stride_position = position
        owner := owner_id(r.Seat(i))
        distance := length_sq_xz(player.body.value.position - ball.position)

        if owner == w.ball.owner {
            current_distance = distance
        }

        moving := moved >= INTENT_STRIDE

        if !moving && owner != w.ball.owner {
            continue
        }

        if distance < best_distance {
            best, best_distance = owner, distance
        }
    }

    challenging :=
        best != 0 &&
        best != w.ball.owner &&
        (current_distance > TOUCH_R * TOUCH_R || math.sqrt(best_distance) < math.sqrt(current_distance) - GRANT_EDGE)

    if !challenging {
        w.challenger = 0
        return
    }

    if best != w.challenger {
        w.challenger, w.challenge_since = best, ctx.tick
    }

    hold := best_distance <= CONTACT_R * CONTACT_R ? CHALLENGE_TICKS / 3 : CHALLENGE_TICKS

    if length_sq_xz(ball.linear) <= BALL_SLOW * BALL_SLOW || ctx.tick - w.challenge_since >= hold {
        if owned.offer(&w.ball, best, ctx.tick, 60) == .None {
            emit(w, ctx, .Offer, best)
        }
    }
}

length_sq_xz :: proc(value: [3]f32) -> f32 {
    return value[0] * value[0] + value[2] * value[2]
}

leader :: proc(w: ^World) -> r.Seat {
    for player, i in w.players {
        if player.connected {
            return r.Seat(i)
        }
    }

    return r.NO_SEAT
}

// An action does one thing: starts, names the player or restarts a round.
action_invariant :: proc(a: Action) -> bool {
    return int(a.start) + int(a.name.length > 0) + int(a.restart_round > 0) == 1 && lobby.name_valid(a.name)
}

action :: proc(w: ^World, seat: r.Seat, a: Action, ctx: ^r.Step(Event)) -> bool {
    if !w.players[seat].connected || !action_valid(a) {
        return false
    }

    if a.restart_round > 0 {
        return restart(w, seat, a.restart_round, ctx)
    }

    if a.name.length > 0 {
        w.names[seat] = a.name
        w.players[seat].named = true
        return true
    }

    if !w.manual_start || w.started || seat != leader(w) {
        return false
    }

    count := 0

    for player in w.players {
        if player.connected {
            count += 1
        }
    }

    if count < int(w.minimum) {
        return false
    }

    w.started, w.kickoff_until = true, ctx.tick + KICKOFF_TICKS
    emit(w, ctx, .Started)
    return true
}

// Baseline is sampled only when ownership arbitration runs. Accepted pose values
// determine stride; requested controls and reported velocity are not substitutes.
stride_position :: proc(pose: owned.Pose3) -> [2]f32 {
    return {pose.position[0], pose.position[2]}
}

reset_stride :: proc(player: ^Player) {
    player.stride_scope = owned.scope(player.body)
    player.stride_position = stride_position(player.body.value)
}

// Keep the session/roster, but revoke all old body publication scopes. Build a
// candidate first so an exhausted revision cannot partially reset the match.
restart :: proc(w: ^World, seat: r.Seat, round: u32, ctx: ^r.Step(Event)) -> bool {
    if w.won == 0 ||
       round != w.round ||
       round == max(u32) ||
       seat != leader(w) ||
       ctx.tick > max(u64) - KICKOFF_TICKS {
        return false
    }

    count := 0

    for player in w.players {
        if player.connected {
            count += 1
        }
    }

    if count < int(w.minimum) {
        return false
    }

    next := w^

    for &player, i in next.players {
        if owned.cut(&player.body, owner_id(r.Seat(i)), spawn(r.Seat(i)), ctx.tick, rules()) != .None {
            return false
        }

        reset_stride(&player)
    }

    if owned.cut(
           &next.ball,
           owner_id(seat),
           owned.Pose3{position = {8, 0.2, 4.5}, rotation = {0, 0, 0, 1}},
           ctx.tick,
           rules(),
       ) !=
       .None {
        return false
    }

    next.tick, next.round, next.started = ctx.tick, w.round + 1, true
    next.left, next.right, next.won = 0, 0, 0
    next.handoffs, next.rejected = 0, 0
    next.challenger, next.challenge_since, next.grant_after = 0, 0, 0
    next.kickoff_until = ctx.tick + KICKOFF_TICKS
    w^ = next
    emit(w, ctx, .Started)
    return true
}
