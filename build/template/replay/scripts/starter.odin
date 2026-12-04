//gd:extends Node2D
//gd:class ReplayStarter
package scripts

import "core:fmt"
import "core:strconv"
import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"
import scene "godot:replay/godot/scene"
import rgd "godot:replay/godot"
import d "godot:replay/definitions"
import game "../shared/game"

Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, game.SEATS)

ReplayStarter :: struct {
    owner:            gd.Node2d,
    player_presented: gd.Signal3(int, f32, bool) `gd:"args=index,x,connected"`,
    board_presented:  gd.Signal4(int, u8, u8, bool) `gd:"args=player,first_bag,second_bag,coin_visible"`,
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    pickup_flash:     gd.Packed_Scene `gd:"export"`,
    pickup_sound:     gd.Audio_Stream `gd:"export"`,
    flash_seconds:    f64 `gd:"export,range=0.05:4:0.05,default=0.45"`,
    // The Session group: what pressing Play does when the matching launch
    // setting (`role`, `port`, `address`) is unset.
    role:             i32 `gd:"export,enum=Solo:Host:Join:Watch,group=Session"`,
    port:             i32 `gd:"export,range=1:65535,default=49480"`,
    address:          gd.String `gd:"export,default=127.0.0.1"`,
    effect_anchor:    gd.Node2d `gd:"onready=Effects"`,
    coin:             ^PickupView `gd:"onready=Coin"`,
    effects:          Starter_Effects,
    session:          Session,
    ready:            bool,
    drive:            i8,
    manual:           bool,
}

replay_starter_ready :: proc(self: ^ReplayStarter) {
    if self.coin == nil {
        replay_starter_emit_status_reported(self, "Cannot start: Coin needs the PickupView script.")
        gd.print("REPLAY_STARTER_ERROR Coin needs the PickupView script.")
        return
    }

    rules, report := pickup_rules(cast(gd.Resource)self.coin.definition)

    if report.error != .None {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", d.report_message(&report)))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s: %s", d.report_path(&report), d.report_message(&report)))
        return
    }

    // gd.launch_param reads each setting from its environment variable, else the
    // command-line argument (`-- --role=host`), else on web the page URL query
    // (`?role=host`). An unset setting takes the Session group's value from the
    // Inspector.
    options := rgd.SESSION_OPTIONS
    role := gd.launch_param("REPLAY_STARTER_ROLE", "role")
    role_source := "REPLAY_STARTER_ROLE or --role"

    if role == "" {
        roles := [4]string{"solo", "host", "join", "watch"}
        role_source = "the Inspector's Role"

        if self.role >= 0 && int(self.role) < len(roles) {
            role = roles[self.role]
        } else {
            role = fmt.tprint(self.role)
        }
    }

    switch role {
    case "solo":
        options.role = .Solo
    case "host":
        options.role = .Host
    case "join":
        options.role = .Client
    case "watch":
        options.role = .Observer
    case:
        problem := fmt.tprintf("role %q is not solo, host, join or watch (%s)", role, role_source)
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s.", problem))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s", problem))
        return
    }

    port_text := gd.launch_param("REPLAY_STARTER_PORT", "port")
    port_source := "REPLAY_STARTER_PORT or --port"

    if port_text == "" {
        port_text = fmt.tprint(self.port)
        port_source = "the Inspector's Port"
    }

    port, port_ok := strconv.parse_int(port_text)

    if !port_ok || port < 1 || port > 65535 {
        problem := fmt.tprintf("port %q is not a number from 1 to 65535 (%s)", port_text, port_source)
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s.", problem))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s", problem))
        return
    }

    options.port = u16(port)
    options.network.content = game.content(game.initial(rules))
    options.address = gd.launch_param("REPLAY_STARTER_ADDRESS", "address", gd.gd_string_to_odin(self.address))

    if options.address == "" && (options.role == .Client || options.role == .Observer) {
        problem := "the address to join is empty (REPLAY_STARTER_ADDRESS, --address or the Inspector's Address)"
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s.", problem))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s", problem))
        return
    }

    if error := rgd.session_open(
        &self.session,
        r.Frame(game.World){state = game.initial(rules)},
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
        control.move = (gd.is_action_pressed("ui_right") ? i8(1) : 0) - (gd.is_action_pressed("ui_left") ? i8(1) : 0)
    }

    if gd.is_action_just_pressed("ui_accept") {
        replay_starter_take(self)
    }

    if error := rgd.session_frame(&self.session, dt, control); error != .None {
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v", error))
        return
    }

    if !scene.presentation_frame(&self.effects.presentation, &self.session, dt) {
        gd.error("REPLAY_STARTER_ERROR effect presentation failed")
        return
    }

    sample, available := rgd.session_render_sample(&self.session)

    if !available {
        replay_starter_emit_status_reported(self, "Connecting…")
        return
    }

    frame := sample.alpha >= 1 ? sample.to : sample.from

    for seat in r.Seat(0) ..< game.SEATS {
        x := f32(frame.state.positions[seat])

        if seat in sample.from.state.connected & sample.to.state.connected {
            from, to := f32(sample.from.state.positions[seat]), f32(sample.to.state.positions[seat])
            x = from + (to - from) * sample.alpha
        }

        replay_starter_emit_player_presented(self, int(seat), x, seat in frame.state.connected)
    }

    _ = scene.present_values(&self.session, .Predicted, self, starter_board)
}

// The status line names the local player as people count, from 1 (0 while
// watching).
starter_board :: proc(self: ^ReplayStarter, seat: r.Seat, world: game.World) {
    replay_starter_emit_board_presented(self, r.seat_number(seat), world.bags[0], world.bags[1], world.coins != 0)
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
