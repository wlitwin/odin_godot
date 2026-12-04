//gd:extends Node2D
//gd:class ReplayHello
package replay_hello

// Replay Hello: an offline Replay game in Godot. Each render frame samples the
// keyboard, advances the shared simulation in fixed ticks, commits each tick at
// once (there is no network to wait for), and paints copied views of the World.
// The simulation itself is in shared/hello/game.odin.
//
// Two sibling files extend this script, and the game runs without either:
// hello_debug.odin adds optional pause, history inspection, recording and
// playback, and hello_checks.odin holds the methods the automated checks call.

import "core:fmt"
import gd "godot:godot"
import r "godot:replay"
import v "godot:replay/view"
import game "../shared/hello"
import scenegd "godot:replay/godot/scene"

ReplayHello :: struct {
    owner:            gd.Node2d,
    status:           gd.Label `gd:"onready=Status"`,
    effect:           gd.Node2d `gd:"onready=Flash"`,
    clock:            r.Clock, // turns render frames into fixed ticks
    buttons:          r.Buttons, // fire presses buffered until a tick consumes them
    timeline:         game.Timeline, // the World and its retained history
    journal:          v.Journal(game.Event), // turns simulation events into effect changes
    views:            scenegd.View_Pool2(game.Actor, u8, gd.Node2d), // one actor.tscn per actor
    epoch:            u64, // presentation epoch; every reset starts a new one
    flash:            f64, // seconds the muzzle flash stays visible
    begins:           u32, // muzzle flashes started
    ready:            bool,
    debug_input_gate: bool, // controls held through a pause count only after release
    debug_enabled:    bool `gd:"export"`, // turns on the tools in hello_debug.odin
    debug:            Hello_Debug,
}

// Load the actor view pool, then open the timeline at the game's initial World.
replay_hello_ready :: proc(self: ^ReplayHello) {
    replay_hello_debug_open(self)

    if !scenegd.view_pool_load(
    &self.views,
    self.owner,
    "res://actor.tscn",
    game.CAPACITY,
    scenegd.View_Binding(u8, gd.Node2d) {
        attach = proc(_: rawptr, node: gd.Node2d) -> (gd.Node2d, bool) {
            return node, true
        },
        paint = proc(_: rawptr, node: ^gd.Node2d, owner: u8) {},     // root properties come from the projection
    },
    ) {
        return
    }

    r.clock_init(&self.clock)
    self.ready = true
    replay_hello_reset_to(self, r.Frame(game.World){state = game.initial()})
}

// Start a fresh timeline and journal from `frame` under a new presentation
// epoch, so effects from the replaced history are not delivered again.
replay_hello_reset_to :: proc(self: ^ReplayHello, frame: r.Frame(game.World)) {
    replay_hello_debug_end(self) // leave history inspection or recording playback first
    r.destroy(&self.timeline)
    v.journal_destroy(&self.journal)
    self.epoch += 1
    err := r.init(&self.timeline, frame, game.timeline_step, epoch = self.epoch)
    assert(err == .None)
    jerr := v.journal_init(&self.journal, epoch = self.epoch, baseline = frame.tick)
    assert(jerr == .None)
    self.buttons = {}
    self.clock.accumulator = 0
    self.flash = 0
    replay_hello_paint(self)
}

// One render frame: sample input, run every fixed tick that is due, then paint.
replay_hello_process :: proc(self: ^ReplayHello, dt: f64) {
    defer replay_hello_debug_overlay_frame(self) // the optional overlay updates last

    if !self.ready {
        return
    }

    // An open debugging tool can own the frame, for example while inspecting history.
    if replay_hello_debug_frame(self, dt) {
        return
    }

    if gd.is_action_just_pressed("ui_cancel") {
        replay_hello_restart(self)
    }

    // While paused nothing advances, and presses made during the pause are dropped.
    if self.clock.paused {
        self.buttons = {}
        self.clock.accumulator = 0
        replay_hello_fade_flash(self, dt)
        replay_hello_paint(self)
        return
    }

    // 1. Sample input.
    live := replay_hello_controls_live(self)
    replay_hello_buffer_fire(self, live)

    // 2. Step once per elapsed fixed tick.
    steps, _ := r.clock_add(&self.clock, dt)

    for _ in 0 ..< steps {
        result := r.advance(&self.timeline, replay_hello_read_input(self, live))
        assert(result.error == .None)

        if result.error != .None {
            break
        }

        r.clock_consume(&self.clock)
        r.buttons_consume(&self.buttons)
        replay_hello_commit(self, result.tick)
        replay_hello_effects(self)
    }

    // 3. Present.
    replay_hello_fade_flash(self, dt)
    replay_hello_paint(self)
}

// Fire is sampled every render frame and buffered until a tick consumes it, so
// a press and release that both land between two ticks still fires once.
replay_hello_buffer_fire :: proc(self: ^ReplayHello, live: bool) {
    held := live && gd.is_action_pressed("ui_accept") ? u64(1) : u64(0)
    r.buttons_set(&self.buttons, held)

    // Device edges can occur together in one render frame.
    if live && gd.is_action_just_pressed("ui_accept") {
        self.buttons.pressed |= 1
    }

    if live && gd.is_action_just_released("ui_accept") {
        self.buttons.released |= 1
    }
}

// One tick's input: the arrow keys as they are now, and fire from the buffer.
replay_hello_read_input :: proc(self: ^ReplayHello, live: bool) -> game.Input {
    input: game.Input
    player := &input.players[0]

    if live && gd.is_action_pressed("ui_left") {
        player.move[0] -= 1
    }

    if live && gd.is_action_pressed("ui_right") {
        player.move[0] += 1
    }

    if live && gd.is_action_pressed("ui_up") {
        player.move[1] -= 1
    }

    if live && gd.is_action_pressed("ui_down") {
        player.move[1] += 1
    }

    player.fire = self.buttons.held & 1 != 0 || self.buttons.pressed & 1 != 0
    return input
}

// Hand a tick's events to the presentation journal, then confirm the tick.
// Offline results commit immediately; with a network runner, the authority
// decides how far ticks are confirmed.
replay_hello_commit :: proc(self: ^ReplayHello, tick: u64) {
    events: [32]r.Occurrence(game.Event)
    n, err := r.copy_events(&self.timeline, tick, events[:])
    assert(err == .None)
    jerr := v.sync_tick(&self.journal, tick, events[:n])
    assert(jerr == .None)
    err = r.confirm_through(&self.timeline, tick)
    assert(err == .None)
    jerr = v.advance_time(&self.journal, tick, tick)
    assert(jerr == .None)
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
    shown, showing, ok := replay_hello_debug_shown_frame(self)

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
    replay_hello_debug_close(self)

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
    replay_hello_reset_to(self, r.Frame(game.World){state = game.initial()})
}
