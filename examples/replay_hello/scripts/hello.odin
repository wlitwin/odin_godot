//gd:extends Node2D
//gd:class ReplayHello
package replay_hello

// Replay Hello: an offline Replay game in Godot. Each render frame samples the
// keyboard, advances the shared simulation in fixed ticks, settles each tick at
// once (there is no network to wait for), and paints copied views of the World.
// The simulation itself is in shared/hello/game.odin.
//
// Two sibling files extend this script, and the game runs without either:
// hello_debug.odin adds optional pause, history inspection, recording and
// playback, and hello_checks.odin holds the methods the automated checks call.

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import d "godot:replay/definitions"
import v "godot:replay/view"
import game "../shared/hello"
import scenegd "godot:replay/godot/scene"
import inputgd "godot:replay/godot/input"
import debuggd "godot:replay/godot/debug"

// The Input Map actions the game reads, as buttons 0 to 4 of `controls`.
CONTROLS :: [5]string{"fire", "move_left", "move_right", "move_up", "move_down"}
FIRE, LEFT, RIGHT, UP, DOWN :: 0, 1, 2, 3, 4

ReplayHello :: struct {
    owner:         gd.Node2d,
    status:        gd.Label `gd:"onready=Status"`,
    effect:        gd.Node2d `gd:"onready=Flash"`,
    walls:         gd.Node2d `gd:"onready=Walls"`, // the arena, instanced from walls.tscn
    level:         game.Level, // the arena as values, read from `walls` (level.odin)
    clock:         r.Clock, // turns render frames into fixed ticks
    controls:      r.Control_Capture, // presses kept until a tick consumes them
    timeline:      game.Timeline, // the World and its retained history
    journal:       v.Journal(game.Event), // turns simulation events into effect changes
    views:         scenegd.View_Pool2(game.Actor, u8, gd.Node2d), // one actor.tscn per actor
    epoch:         u64, // presentation epoch; every reset starts a new one
    flash:         f64, // seconds the muzzle flash stays visible
    begins:        u32, // muzzle flashes started
    ready:         bool,
    debug_enabled: bool `gd:"export"`, // turns on the tools in hello_debug.odin
    debug:         debuggd.Debug_Tools(game.World, game.Input, game.Event),
}

// Read the arena from the scene, load the actor view pool, then open the
// timeline at the game's initial World. The projection sets everything
// actor.tscn shows, so the pool needs no binding.
replay_hello_ready :: proc(self: ^ReplayHello) {
    replay_hello_debug_open(self)
    level, report := hello_level(self.walls)

    if report.error != .None {
        gd.set_text(self.status, fmt.tprintf("Cannot start: %s", d.report_message(&report)))
        gd.error(fmt.tprintf("REPLAY_HELLO_FAIL %s: %s", d.report_path(&report), d.report_message(&report)))
        return
    }

    self.level = level

    if !scenegd.view_pool_load(&self.views, self.owner, "res://actor.tscn", game.CAPACITY) {
        return
    }

    r.clock_init(&self.clock)
    self.ready = true
    replay_hello_reset_to(self, r.Frame(game.World){state = game.initial(self.level)})
}

// Start a fresh timeline and journal from `frame` under a new presentation
// epoch, so effects from the replaced history are not delivered again.
replay_hello_reset_to :: proc(self: ^ReplayHello, frame: r.Frame(game.World)) {
    debuggd.debug_tools_end(&self.debug, &self.clock) // leave history inspection or recording playback first
    r.destroy(&self.timeline)
    v.journal_destroy(&self.journal)
    self.epoch += 1
    err := r.init(&self.timeline, frame, game.timeline_step, epoch = self.epoch)
    assert(err == .None)
    jerr := v.journal_init(&self.journal, epoch = self.epoch, baseline = frame.tick)
    assert(jerr == .None)
    r.controls_consume(&self.controls)
    self.clock.accumulator = 0
    self.flash = 0
    replay_hello_paint(self)
}

// One render frame: sample input, run every fixed tick that is due, then paint.
replay_hello_process :: proc(self: ^ReplayHello, dt: f64) {
    if !self.ready {
        return
    }

    // An open debugging tool can own the frame, for example while inspecting
    // history, or hand back a frame to continue the game from.
    frame, branch := debuggd.debug_tools_frame(&self.debug, &self.timeline, &self.clock, dt)

    if branch && self.epoch < max(u64) {
        replay_hello_reset_to(self, frame)
    }

    tool := debuggd.debug_tools_owns_frame(&self.debug)

    if tool {
        self.flash = 0 // the muzzle flash belongs to the live game
    } else if gd.is_action_just_pressed("restart") {
        replay_hello_restart(self)
    }

    // 1. Sample input. Fire presses wait for a tick to consume them. While the
    // game is paused or a tool owns the frame nothing counts, and controls held
    // through either count only after they are released.
    gates: r.Input_Gates

    if self.clock.paused {
        gates += {.Paused}
    }

    if tool {
        gates += {.Inspecting}
    }

    inputgd.sample_controls(&self.controls, CONTROLS, gates)

    // 2. Step once per elapsed fixed tick: none while paused or while a tool
    // owns the frame.
    steps: u32

    if !tool {
        steps, _ = r.clock_add(&self.clock, dt)
    }

    for _ in 0 ..< steps {
        input: game.Input
        input.players[0] = {
            move = r.buttons_axis(self.controls.buttons, LEFT, RIGHT, UP, DOWN),
            fire = r.buttons_down(self.controls.buttons, FIRE),
        }
        result := r.advance(&self.timeline, input)
        assert(result.error == .None)

        if result.error != .None {
            break
        }

        r.clock_consume(&self.clock)
        r.controls_consume(&self.controls)
        // Offline results are final at once; with a network runner, the
        // authority decides how far ticks are confirmed.
        settled := v.settle_tick(&self.journal, &self.timeline, result.tick)
        assert(settled == nil)
        replay_hello_effects(self)
    }

    // 3. Present.
    replay_hello_fade_flash(self, dt)
    replay_hello_paint(self)
}

// Apply the journal's changes to the muzzle flash: a new shot starts it at the
// shot's position, an updated shot moves it, and a canceled shot hides it.
replay_hello_effects :: proc(self: ^ReplayHello) {
    changes: [16]v.Change(game.Event)
    n := v.drain(&self.journal, changes[:])

    for change in changes[:n] {
        switch change.kind {
        case .Begin:
            self.begins += 1
            self.flash = 0.16
            gd.node2d_set_position(self.effect, change.occurrence.value.position)
        case .Confirm:
        case .Update:
            gd.node2d_set_position(self.effect, change.occurrence.value.position)
        case .Cancel:
            self.flash = 0
        }
    }
}

replay_hello_fade_flash :: proc(self: ^ReplayHello, dt: f64) {
    self.flash = max(self.flash - dt, 0)
    gd.canvas_item_set_visible(self.effect, self.flash > 0)
}

// Copy the World into detached actor views, update one scene instance per
// actor, and write the status line.
replay_hello_paint :: proc(self: ^ReplayHello) {
    tick := self.timeline.head
    projected, error := r.project(&self.timeline, tick, game.project_actor_views)

    if error != .None {
        return
    }

    // A debugging tool can show a past or recorded frame instead of the live one.
    shown, showing, ok := debuggd.debug_tools_shown_frame(&self.debug)

    if !ok {
        return
    }

    if showing {
        projected, tick = game.project_actor_views(shown.state), shown.tick
    }

    for &item in projected.items[:projected.count] {
        item.tick = tick
    }

    presented := scenegd.view_pool_present(&self.views, {self.epoch, 0}, projected.items[:projected.count])
    assert(presented == .None)
    gd.set_text(
        self.status,
        fmt.tprintf(
            "REPLAY / HELLO    tick %d    shots %d\nArrows move   Space fires   Esc restarts",
            tick,
            projected.shots,
        ),
    )
}

replay_hello_exit_tree :: proc(self: ^ReplayHello) {
    debuggd.debug_tools_close(&self.debug)

    if !self.ready {
        return
    }

    scenegd.view_pool_destroy(&self.views)
    v.journal_destroy(&self.journal)
    r.destroy(&self.timeline)
    self.ready = false
}

@(gd_method)
replay_hello_restart :: proc(self: ^ReplayHello) {
    replay_hello_reset_to(self, r.Frame(game.World){state = game.initial(self.level)})
}
