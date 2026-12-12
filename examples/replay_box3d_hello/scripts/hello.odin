//gd:extends Node3D
//gd:class HelloPhysics
package scripts

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import rgd "godot:replay/godot"
import physicsgd "godot:replay/godot/physics"
import net "godot:replay/net"
import physics "godot:replay/physics"
import view "godot:replay/view"
import game "../shared/game"

// A Replay session that owns a physics world read from the scene.
Session :: physicsgd.Authored_Session(game.World, game.Control, game.Action, game.Event, game.SEATS)

HelloPhysics :: struct {
    owner:    gd.Node3d,
    // The Session group (Role, Port, Address), stored as session_role,
    // session_port and session_address: what pressing Play does when the
    // matching launch setting is unset.
    settings: rgd.Settings `gd:"prefix=session"`,
    world:    gd.Node3d `gd:"onready=World"`,
    status:   gd.Label `gd:"onready=Status"`,
    // The node of each body the rules name. The physics world is built from
    // these nodes once; after that the script moves them to show it.
    nodes:    [game.Body]gd.Node3d,
    session:  Session,
    ready:    bool,
    drive:    game.Control,
    manual:   bool,
}

hello_physics_ready :: proc(self: ^HelloPhysics) {
    for name, body in game.BODY_NAMES {
        self.nodes[body] = gd.get_node_as(self.world, name, gd.Node3d)
    }

    // The role, port and address: the HELLO_PHYSICS_ROLE, _PORT and _ADDRESS
    // environment variables, else `-- --role=host` and the like on the command
    // line, else the Session group in the Inspector. A session with a physics
    // world starts from its own network settings.
    options, problem := rgd.settings_options(&self.settings, "HELLO_PHYSICS", physicsgd.authored_options(.Solo))

    if problem != "" {
        fail(self, fmt.tprintf("Cannot start: %s.", problem))
        return
    }

    // HELLO_PHYSICS_LATENCY or `--latency=60`, and jitter, loss and duplicate:
    // a worse connection to try the game on.
    options = rgd.settings_link(options, "HELLO_PHYSICS")

    // Read the bodies and shapes under World, build them in the solver, and
    // open the session around that world.
    report := physicsgd.authored_open(&self.session, self.world, game.model(), game.initial, game.rules(), options)

    if report.error != .None {
        fail(self, fmt.tprintf("Cannot start: %s", net.setup_describe(&report)))
        return
    }

    self.ready = true
}

hello_physics_process :: proc(self: ^HelloPhysics, dt: f64) {
    if !self.ready {
        return
    }

    session := physicsgd.authored_session(&self.session)
    control := self.drive

    if !self.manual {
        control = {rgd.sample_axis("move_left", "move_right"), rgd.sample_axis("move_up", "move_down")}
    }

    if gd.is_action_just_pressed("jump") {
        hello_physics_jump(self)
    }

    if error := rgd.session_frame(session, dt, control); error != .None {
        fail(self, fmt.tprintf("The session reports %v.", error))
        return
    }

    // Take what the session reports for this frame: the answers to this
    // window's requests, and events once the rules emit some. This game shows
    // nothing for them, but a session waits until they are taken.
    changes: [32]view.Change(game.Net_Event)

    for rgd.session_changes(session, changes[:]) > 0 {
    }

    // The newest tick this window has, its own input included.
    frame, available := rgd.session_values(session)

    if !available {
        show(self, rgd.session_wait_message(session))
        return
    }

    // The solver's state at that tick, to read where the bodies are.
    checkpoint, error := physicsgd.authored_checkpoint(&self.session, frame.tick)

    if error != .None {
        return
    }

    defer physicsgd.authored_checkpoint_release(&self.session)

    for key, body in frame.state.bodies {
        state, state_error := physics.body_state(checkpoint, key)

        if state_error != .None {
            continue
        }

        at := state.pose.position
        turn := state.pose.rotation
        gd.node3d_set_position(self.nodes[body], {at.x, at.y, at.z})
        gd.node3d_set_quaternion(self.nodes[body], quaternion(w = turn.w, x = turn.x, y = turn.y, z = turn.z))
    }

    seat := rgd.session_seat(session)
    show(
        self,
        fmt.tprintf(
            "HELLO PHYSICS · %s · jumps %d / %d\nArrows roll your ball · Space jumps",
            seat == r.NO_SEAT ? "watching" : fmt.tprintf("player %d", r.seat_number(seat)),
            frame.state.jumps[0],
            frame.state.jumps[1],
        ),
    )
}

hello_physics_finalize :: proc(self: ^HelloPhysics) {
    self.ready = false

    if physicsgd.authored_close(&self.session) != .None {
        gd.error("HELLO_PHYSICS_ERROR the session could not close")
    }
}

show :: proc(self: ^HelloPhysics, text: string) {
    gd.set_text(self.status, text)
}

// Show a problem and write it to the log, where a test finds it.
fail :: proc(self: ^HelloPhysics, text: string) {
    show(self, text)
    gd.print(fmt.tprintf("HELLO_PHYSICS_ERROR %s", text))
}

// Ask to jump. A key, a button or a test calls this; the rule in shared/game
// decides.
@(gd_method)
hello_physics_jump :: proc(self: ^HelloPhysics) {
    if self.ready {
        rgd.session_issue(physicsgd.authored_session(&self.session), game.Action{jump = true})
    }
}

// Drive the local ball from a test or a touch control in place of the keys.
@(gd_method)
hello_physics_move :: proc(self: ^HelloPhysics, x, z: gd.Int) {
    self.manual = true
    self.drive = {i8(clamp(x, -1, 1)), i8(clamp(z, -1, 1))}
}

// Observations for automated checks: "ready" is 1 once this window has a
// world, "seat" counts players from 1 (0 for none), "tick" is the newest
// tick, "jumps1" and "jumps2" are the players' jump counts.
@(gd_method)
hello_physics_probe :: proc(self: ^HelloPhysics, key: string) -> gd.Int {
    if !self.ready {
        return key == "ready" ? 0 : -1
    }

    session := physicsgd.authored_session(&self.session)
    frame, available := rgd.session_values(session)

    switch key {
    case "ready":
        return gd.Int(available)
    case "seat":
        return gd.Int(r.seat_number(rgd.session_seat(session)))
    }

    if !available {
        return -1
    }

    switch key {
    case "tick":
        return gd.Int(frame.tick)
    case "jumps1":
        return gd.Int(frame.state.jumps[0])
    case "jumps2":
        return gd.Int(frame.state.jumps[1])
    }

    return -1
}
