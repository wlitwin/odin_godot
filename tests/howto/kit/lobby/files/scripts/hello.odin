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
import gui "godot:ui"

SPEED :: f32(160) // pixels per second

// What each player sets for themselves before the game starts. Every window
// receives every player's choice.
Lobby_Choice :: struct {
    ready: bool,
}

HelloNet :: struct {
    owner:         gd.Node2d,
    // The network stack. With exactly one of each, scriptgen generates
    // hello_net_attach, hello_net_frame and the default session flow.
    ses:           ksess.Session `gd:"profile=Lobby_Choice"`, // players, entities and replication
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

    // In the lobby, the `ready` key says "I am ready" or takes it back. The
    // player list shows everyone's choice, and the host's Start button
    // appears only when enough players are there and all of them are ready.
    if kboot.boot_phase(&self.boot) == .Lobby {
        if gd.is_action_just_pressed("ready") {
            choice := ksess.session_profile_mine(&self.ses, Lobby_Choice)
            choice.ready = !choice.ready
        }

        kboot.boot_lobby_refresh(&self.boot, player_is_ready)
        gui.lobby_show_menu(&self.boot.ui, false, everyone_is_ready(self))
    }

    // Move this window's own square. x and y are owner-streamed fields that
    // the square's node shows, so writing them is all it takes for this
    // window and every other window to see the move.
    player, mine := player_mine(&self.boot)

    if !mine {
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

// Whether a player has said they are ready.
player_is_ready :: proc(s: ^ksess.Session, id: knet.Player_Id) -> bool {
    choice, known := ksess.session_profile_of(s, id, Lobby_Choice)
    return known && choice.ready
}

// True on the host when enough players are present and every one is ready.
everyone_is_ready :: proc(self: ^HelloNet) -> bool {
    return ksess.ready_can_start(&self.ses, self.boot.min_players, player_is_ready)
}

// The Start button. This replaces the default, which starts as soon as
// enough players are present.
@(gd_method)
hello_net_on_start :: proc(self: ^HelloNet) {
    if !kboot.boot_can_start(&self.boot) || !everyone_is_ready(self) {
        return
    }

    for seat in kboot.boot_player_seats(&self.boot) {
        hello_net_spawn_avatar(self, seat)
    }

    ksess.session_start_replicating(&self.ses)
}

// With a Start of your own, the build asks what happens to a player who
// joins after the start. This keeps the default: they get a square.
@(gd_hook)
hello_net_player_joined_then :: proc(self: ^HelloNet, id: knet.Player_Id, rejoin: bool) {
    if kboot.boot_late_joiner(&self.boot, id, rejoin) {
        hello_net_spawn_avatar(self, id)
    }
}
