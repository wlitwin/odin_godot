package replay_scrapyard


import "core:fmt"
import gd "godot:godot"
import rgd "godot:replay/godot"
import game "../shared/game"
import debuggd "godot:replay/godot/debug"

// The end-of-frame hooks, in a fixed order. The caller defers this call, so it
// also runs when the session is unavailable or the frame failed. Readiness is
// checked again before each hook because an earlier hook can clear it.
finish_frame :: proc(self: ^ReplayScrapyard, dt: f64) {
    if self.ready {
        audio_frame(self, dt)
    }

    if self.ready {
        recording_frame(self)
    }

    self.menu_input_guard = false

    if self.ready {
        debuggd.session_diagnostics_frame(&self.diagnostics, self.session)
    }

    if self.ready {
        social_frame(self)
    }

    if self.ready {
        transitions_recovery(self)
    }

    if self.ready {
        screen_frame(self, dt)
    }

    if self.ready {
        feedback_frame(self)
    }
}

poll_frame_ui :: proc(self: ^ReplayScrapyard) -> bool {
    typing := self.ready ? social_input(self) : false

    if self.ready {
        online_frame(self)
        online_status(self)
    }

    if self.ready {
        flow_input(self, typing)
        settings_poll(self)
    }

    if self.ready && self.pending_open {
        open(self, self.pending_role)
    }

    return typing
}

poll_frame_services :: proc(self: ^ReplayScrapyard, typing: bool) {
    browser_run_poll(self)
    web_spray_store_poll(self)
    web_spray_poll(self)

    if !typing && gd.is_action_just_pressed("rsy_save") {
        replay_scrapyard_save_run(self)
    }

    if !typing && !self.menu_open && gd.is_action_just_pressed("rsy_stamp") {
        replay_scrapyard_stamp(self)
    }
}

advance_gameplay_session :: proc(self: ^ReplayScrapyard, dt: f64, control: game.Control) -> bool {
    dash_submit(self)
    turret_intent_submit(self)

    if err := frame_session(self, dt, control); err != .None {
        if err == .Presentation && !self.session.authority {
            gd.print(
                fmt.tprintf(
                    "RSY_PRESENTATION_FAILURE %v pending_changes=%d",
                    self.session.client.presentation_failure,
                    self.session.change_count,
                ),
            )
        }

        fail(self, fmt.tprintf("frame %v", err))
        return false
    }

    if self.session.control_consumed {
        // Sampling movement/fire does not acknowledge a pending dash intent.
        self.buttons.pressed &= 1
        self.buttons.released = 0
    }

    if !self.declared {
        declare(self)
    }

    return true
}

present_session_frame :: proc(self: ^ReplayScrapyard, dt: f64) {
    frame, ok := rgd.session_state(self.session)
    truth, confirmed := rgd.session_authority_state(self.session)

    if confirmed {
        muster_pending(self, &truth.state)
    }

    if self.ready_retry && confirmed {
        sequence, err := issue_action(self, game.Action{kind = .Ready, ready = self.ready_wanted})

        if err == .None {
            self.ready_sequence, self.ready_retry = sequence, false
        }
    }

    if ok && confirmed {
        self.bench.tick = truth.tick
        profile_sync(self, &truth)
        paint_started := self.bench.active ? gd.time_get_ticks_usec(gd.singleton_time()) : u64(0)
        paint(self, &frame, &truth, dt)

        if paint_started != 0 {
            bench_note(&self.bench, .Paint, gd.time_get_ticks_usec(gd.singleton_time()) - paint_started)
        }
    }

    if self.room.ready {
        observe_recovery(self)
    }

    if confirmed {
        spray_frame(self, truth)
    }
}
