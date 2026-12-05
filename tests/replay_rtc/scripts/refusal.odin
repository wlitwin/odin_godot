//gd:extends Node
//gd:class ReplayRtcRefusal
package replay_rtc_probe

// The signaling server's refusals, natively: a host opens a room on a
// signaling server whose rooms hold one peer (run.sh starts it), then one
// client asks to join that room and another asks for a code no room has.
// Each client's Session must end with its own Rtc_Error and say why in its
// setup message, the text a lobby shows a player. Only signaling runs, so a
// native build without a WebRTC extension reaches every step. The server's
// URL is the `signaling` launch setting (REPLAY_RTC_SIGNALING).

import "core:fmt"
import gd "godot:godot"
import "godot:launch"
import r "godot:replay"
import net "godot:replay/net"
import view "godot:replay/view"
import rgd "godot:replay/godot"
import storagegd "godot:replay/godot/storage"
import transportgd "godot:replay/godot/transport"
import game "godot:examples/replay_hello/shared/hello"

Refusal_Session :: rgd.Session(game.World, game.Control, game.Action, game.Event, 2)

// A room code the signaling server never assigned.
MISSING_ROOM :: "NO-SUCH-ROOM"

ReplayRtcRefusal :: struct {
    owner:                                gd.Node,
    host, full, missing:                  Refusal_Session,
    url:                                  string,
    started:                              u64,
    joined, full_seen, missing_seen, end: bool,
}

replay_rtc_refusal_ready :: proc(self: ^ReplayRtcRefusal) {
    self.url = launch.setting("REPLAY_RTC", "signaling")
    self.started = refusal_now()

    if self.url == "" {
        refusal_end(self, "REPLAY_RTC_REFUSAL_FAIL no signaling server (REPLAY_RTC_SIGNALING)")
        return
    }

    self.url = fmt.aprint(self.url)

    if !refusal_open(&self.host, .Host, self.url, "") {
        refusal_end(self, "REPLAY_RTC_REFUSAL_FAIL host open")
    }
}

replay_rtc_refusal_process :: proc(self: ^ReplayRtcRefusal, dt: f64) {
    if self.end {
        return
    }

    if refusal_now() - self.started > 20000 {
        refusal_end(self, "REPLAY_RTC_REFUSAL_FAIL timeout")
        return
    }

    if !refusal_frame(&self.host, dt) || self.host.rtc.error != .None {
        refusal_end(self, fmt.tprintf("REPLAY_RTC_REFUSAL_FAIL host %v", self.host.rtc.error))
        return
    }

    if !self.host.rtc.registered {
        return
    }

    if !self.joined {
        self.joined = true

        if !refusal_open(&self.full, .Client, self.url, self.host.rtc.room) ||
           !refusal_open(&self.missing, .Client, self.url, MISSING_ROOM) {
            refusal_end(self, "REPLAY_RTC_REFUSAL_FAIL client open")
            return
        }
    }

    checks := [2]struct {
        session:     ^Refusal_Session,
        seen:        ^bool,
        error:       transportgd.Rtc_Error,
        words, room: string,
    } {
        {&self.full, &self.full_seen, .Full, "the room is full", self.host.rtc.room},
        {&self.missing, &self.missing_seen, .No_Room, "no room has that code", MISSING_ROOM},
    }

    for check in checks {
        if check.seen^ {
            continue
        }

        if !refusal_frame(check.session, dt) {
            refusal_end(self, fmt.tprintf("REPLAY_RTC_REFUSAL_FAIL frame room=%s", check.room))
            return
        }

        error := check.session.rtc.error

        if error == .None {
            continue
        }

        report := rgd.session_setup_report(check.session)
        message := rgd.session_setup_message(check.session)

        if error != check.error ||
           net.setup_message(&report) != check.words ||
           net.setup_path(&report) != "options.rtc.room" ||
           check.session.client.phase != .Disconnected {
            refusal_end(
                self,
                fmt.tprintf(
                    "REPLAY_RTC_REFUSAL_FAIL room=%s error=%v phase=%v message=%q",
                    check.room,
                    error,
                    check.session.client.phase,
                    message,
                ),
            )
            return
        }

        check.seen^ = true
        gd.print(fmt.tprintf("REPLAY_RTC_REFUSED room=%s error=%v message=%q", check.room, error, message))
    }

    if self.full_seen && self.missing_seen {
        refusal_end(self, "REPLAY_RTC_REFUSALS_OK")
    }
}

replay_rtc_refusal_exit_tree :: proc(self: ^ReplayRtcRefusal) {
    rgd.session_close(&self.missing)
    rgd.session_close(&self.full)
    rgd.session_close(&self.host)
    delete(self.url)
}

// Open a WebRTC Session on the signaling server at `url`. A client asks for
// `room`; the host asks for a new one.
refusal_open :: proc(s: ^Refusal_Session, role: rgd.Session_Role, url, room: string) -> bool {
    options := rgd.SESSION_OPTIONS
    options.role = role
    options.backend = .Rtc
    options.rtc = {
        url              = url,
        room             = room,
        native_extension = true, // signaling alone needs no WebRTC extension
    }
    options.token = storagegd.session_token(room == "" ? "refusal-host" : room)
    options.network.content = 0x5245504c41594831
    return rgd.session_open(s, r.Frame(game.World){}, game.model(), options) == .None
}

// One frame of `s`, its presentation changes drained.
refusal_frame :: proc(s: ^Refusal_Session, dt: f64) -> bool {
    control: game.Control

    if rgd.session_frame(s, dt, control) != .None {
        return false
    }

    changes: [net.WIRE_EVENTS * 8]view.Change(net.Net_Event(game.Event))
    rgd.session_changes(s, changes[:])
    return true
}

refusal_end :: proc(self: ^ReplayRtcRefusal, line: string) {
    self.end = true
    gd.print(line)
    gd.scene_tree_quit(gd.get_tree(self.owner), line == "REPLAY_RTC_REFUSALS_OK" ? 0 : 1)
}

refusal_now :: proc() -> u64 {
    return u64(gd.time_get_ticks_msec(gd.singleton_time()))
}
