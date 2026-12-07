//gd:extends Node2D
//gd:class HelloNet
package hello_net

// Hello, multiplayer: the smallest complete Kit game. Every player moves one
// square with the arrow keys, and every window shows every square.
//
// This file and actors/player.odin are the whole game; docs/kit/quickstart.md
// walks through both. To run two windows on one machine:
//
//   bash build/build_scripts.sh examples/hello_net
//   $GODOT --path examples/hello_net -- --role=host &
//   $GODOT --path examples/hello_net -- --role=join
//
// Without --role, press Host in one window and Join in the other.
//
// Kit's default session flow supplies the rest: the lobby's Host, Join, Start
// and chat handlers, one square for each player when the game starts and for
// each player who joins later, placed at the spawn points in hello.tscn, and
// hiding the lobby once play begins. Any of those handlers can be replaced by
// writing a procedure of the same name.

import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // pixels per second
BREAK_SECONDS :: 3 // the pause between rounds

HelloNet :: struct {
    owner:         gd.Node2d,
    // The network stack. With exactly one of each, scriptgen generates
    // hello_net_attach, hello_net_frame and the default session flow.
    ses:           ksess.Session, // players, entities and replication
    comms:         kcomms.Comms, // chat
    boot:          kboot.Boot, // lobby, transport and entity creation
    // The Session group in the Inspector: the lobby's title and text, the
    // minimum player count, the port and the other settings a designer
    // tunes. hello.tscn stores their values; hello_net_attach reads them.
    session:       kboot.Settings,
    // The session's lifecycle as Godot signals on this node (seated,
    // player_joined, player_left, started, phase_changed), for a scene or a
    // GDScript to connect to; hello_net_frame emits them.
    using signals: kboot.Session_Signals,
    // The scene a player's square is made from. `entity=actors.Player:1`
    // registers Player as network entity type 1; `avatar` makes it the body
    // the default flow spawns for each player.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    // Where squares appear: the Marker2D children of the Spawns node in
    // hello.tscn, one per player in seat order.
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // The match's scene, registered as network entity type 2.
    match_scene:   gd.Packed_Scene `gd:"entity=Match:2"`,
    // How long a round lasts, in seconds; set in the Inspector.
    round_seconds: i32 `gd:"export,range=1:600,default=60"`,
    // Network ticks the host has counted in the current second.
    ticks:         int,
}

hello_net_ready :: proc(self: ^HelloNet) {
    // Build the lobby, chat and network stack from the Session group's
    // values. `env = "HELLO"` turns on the launch settings, which win over
    // the scene: HELLO_ROLE or --role, HELLO_PORT or --port, and so on.
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }
}

hello_net_process :: proc(self: ^HelloNet, delta: f64) {
    // Send and receive this frame's network traffic.
    hello_net_frame(self, delta, knet.now_s())

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
        return
    }

    // Squares stand still between rounds. Every window reads the same phase.
    if match, found := match_now(self); !found || match.clock.phase != .Playing {
        return
    }

    move := gd.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)
}

// Runs on the host for each new square, after it is placed at its spawn point
// and before its spawn is sent, so every window receives these values with
// the square. `seat` is the player it belongs to.
@(gd_hook)
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Runs on every window when a square arrives with its spawn values set, and
// already standing where they say. Color it here so its first frame already
// looks right.
@(gd_hook)
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
}

// The host's fixed step: start the match, then count it down.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    match, found := match_now(self)

    if !found {
        fresh, id := match_spawn(&self.boot)
        fresh.clock = {
            round   = 1,
            seconds = u16(self.round_seconds),
            phase   = .Playing,
        }
        kboot.boot_spawn_send(&self.boot, id)
        return
    }

    // The step runs once per network tick; one second is session_tick_hz of them.
    self.ticks += 1

    if self.ticks < ksess.session_tick_hz(&self.ses) {
        return
    }

    self.ticks = 0

    if match.clock.seconds > 1 {
        match.clock.seconds -= 1
        return
    }

    // The phase ran out: the round ends, or the next one begins.
    if match.clock.phase == .Playing {
        match.clock.phase = .Over
        match.clock.seconds = BREAK_SECONDS
    } else {
        match.clock = {
            round   = match.clock.round + 1,
            seconds = u16(self.round_seconds),
            phase   = .Playing,
        }
    }
}
