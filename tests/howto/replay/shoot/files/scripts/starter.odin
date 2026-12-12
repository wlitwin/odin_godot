//gd:extends Node2D
//gd:class ReplayStarter
package scripts

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import game "../shared/game"

Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)

ReplayStarter :: struct {
    owner:            gd.Node2d,
    player_presented: gd.Signal3(int, f32, bool) `gd:"args=index,x,connected"`,
    board_presented:  gd.Signal4(int, u8, u8, bool) `gd:"args=player,first_bag,second_bag,coin_visible"`,
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    // One call per pool slot each frame: where its bullet is, and whether
    // the slot holds a bullet at all.
    bullet_presented: gd.Signal3(int, f32, bool) `gd:"args=slot,x,flying"`,
    hits_presented:   gd.Signal2(u8, u8) `gd:"args=first,second"`,
    pickup_flash:     gd.Packed_Scene `gd:"export"`,
    pickup_sound:     gd.Audio_Stream `gd:"export"`,
    flash_seconds:    f64 `gd:"export,range=0.05:4:0.05,default=0.45"`,
    // The Session group (Role, Port, Address), stored as session_role,
    // session_port and session_address: what pressing Play does when the
    // matching launch setting is unset.
    settings:         rgd.Settings `gd:"prefix=session"`,
    effect_anchor:    gd.Node2d `gd:"onready=Effects"`,
    coin:    ^PickupView `gd:"onready=Coin"`,
    effects: Starter_Effects,
    session: Session,
    ready:   bool,
    drive:   i8,
    manual:  bool,
}

replay_starter_ready :: proc(self: ^ReplayStarter) {
    if self.coin == nil {
        replay_starter_emit_status_reported(self, "Cannot start: Coin needs the PickupView script.")
        gd.print("REPLAY_STARTER_ERROR Coin needs the PickupView script.")
        return
    }

    rules, level, report := starter_content(self.coin)

    if report.error != .None {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", rgd.report_message(&report)))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s: %s", rgd.report_path(&report), rgd.report_message(&report)))
        return
    }

    // The role, port and address: the REPLAY_STARTER_ROLE, _PORT and _ADDRESS
    // environment variables, else `-- --role=host` and the like on the command
    // line, else on web the page URL query (`?role=host`), else the Session
    // group in the Inspector.
    options, problem := rgd.settings_options(&self.settings, "REPLAY_STARTER")

    if problem != "" {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s.", problem))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s", problem))
        return
    }

    // The link settings: REPLAY_STARTER_LATENCY and _JITTER in milliseconds,
    // _LOSS and _DUPLICATE in percent, or `--latency=60` and the like. They
    // make this window's connection worse, to try the game on a bad one.
    options = rgd.settings_link(options, "REPLAY_STARTER")

    options.network.content = game.content(game.initial(level, rules))

    if error := rgd.session_open(
        &self.session,
        r.Frame(game.World){state = game.initial(level, rules)},
        game.model(),
        options,
    ); error != .None {
        detail := rgd.session_setup_message(&self.session)
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v: %s", error, detail))
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", detail))
        return
    }

    if !effects_open(
        &self.effects,
        self.effect_anchor,
        self.pickup_flash,
        self.pickup_sound,
        self.flash_seconds,
        options.network.epoch,
    ) {
        replay_starter_emit_status_reported(
            self,
            "Cannot start pickup effects. Check Pickup Flash and Pickup Sound in the Inspector.",
        )
        gd.error("REPLAY_STARTER_ERROR pickup effects could not initialize")
        rgd.session_close(&self.session)
        return
    }

    self.ready = true
}

replay_starter_process :: proc(self: ^ReplayStarter, dt: f64) {
    if !self.ready {
        return
    }

    control := game.Control {
        move = self.drive,
    }

    if !self.manual {
        control.move = rgd.sample_axis("move_left", "move_right")
    }

    if gd.is_action_just_pressed("take") {
        replay_starter_take(self)
    }

    if gd.is_action_just_pressed("fire") {
        replay_starter_fire(self)
    }

    if error := rgd.session_frame(&self.session, dt, control); error != .None {
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v", error))
        return
    }

    if !rgd.presentation_frame(&self.effects.presentation, &self.session, dt) {
        gd.error("REPLAY_STARTER_ERROR effect presentation failed")
        return
    }

    sample, available := rgd.session_render_sample(&self.session)

    if !available {
        replay_starter_emit_status_reported(self, rgd.session_wait_message(&self.session))
        return
    }

    for seat in r.Seat(0) ..< game.SEATS {
        x, connected := rgd.sample_value(sample, seat, seat_position)
        replay_starter_emit_player_presented(self, int(seat), x, connected)
    }

    for slot in 0 ..< game.BULLETS {
        x, flying := rgd.sample_value(sample, slot, bullet_position)
        replay_starter_emit_bullet_presented(self, slot, x, flying)
    }

    _ = rgd.present_values(&self.session, .Predicted, self, starter_board)
}

// A seat's position, present while that seat is connected.
seat_position :: proc(world: game.World, seat: r.Seat) -> (f32, bool) {
    return f32(world.positions[seat]), seat in world.connected
}

// The status line names the local player as people count, from 1 (0 while
// watching).
starter_board :: proc(self: ^ReplayStarter, seat: r.Seat, world: game.World) {
    replay_starter_emit_board_presented(self, r.seat_number(seat), world.bags[0], world.bags[1], world.coins != 0)
    replay_starter_emit_hits_presented(self, world.hits[0], world.hits[1])
}

replay_starter_finalize :: proc(self: ^ReplayStarter) {
    self.ready = false

    if rgd.session_close(&self.session) != .None {
        gd.error("REPLAY_STARTER_ERROR Session cleanup remains pending")
    }

    effects_close(&self.effects)
}

@(gd_method)
replay_starter_move :: proc(self: ^ReplayStarter, direction: gd.Int) {
    self.manual = true
    self.drive = i8(clamp(direction, -1, 1))
}

@(gd_method)
replay_starter_take :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{take = true})
    }
}

// Observations for automated checks. "seat" counts players from 1, as the
// status label does (0 for none); "x" reads the local player's position.
@(gd_method)
replay_starter_probe :: proc(self: ^ReplayStarter, key: string) -> gd.Int {
    frame, ok := rgd.session_authority_state(&self.session)

    if key == "ready" {
        return gd.Int(ok)
    }

    if !ok {
        return -1
    }

    seat := rgd.session_seat(&self.session)

    switch key {
    case "seat":
        return gd.Int(r.seat_number(seat))
    case "coin":
        return gd.Int(frame.state.coins)
    case "bag1":
        return gd.Int(frame.state.bags[0])
    case "bag2":
        return gd.Int(frame.state.bags[1])
    case "x":
        return seat == r.NO_SEAT ? -1 : gd.Int(frame.state.positions[seat])
    case "tick":
        return gd.Int(frame.tick)
    }

    return -1
}

// The bullet in one slot of the pool, present while the slot is in use.
bullet_position :: proc(world: game.World, slot: int) -> (f32, bool) {
    return f32(world.bullets.values[slot].x), world.bullets.alive[slot]
}

// Ask to fire. A key, a button or a test calls this; the rule in shared/game
// decides.
@(gd_method)
replay_starter_fire :: proc(self: ^ReplayStarter) {
    if self.ready {
        rgd.session_issue(&self.session, game.Action{fire = true})
    }
}
