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
import netgd "godot:kit/netgd"
import ksave "godot:kit/save"
import ksess "godot:kit/session"
import gui "godot:ui"

SPEED :: f32(160) // pixels per second
SAVE_PATH :: "user://hello.save" // the game's own folder, on every platform
SAVE_VERSION :: u16(1) // raise it when this build can no longer load an older build's file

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

    if gd.is_action_just_pressed("save_game") {
        hello_net_save(self)
    }

    if gd.is_action_just_pressed("load_game") {
        hello_net_load(self)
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

// The host writes the whole game to one file: every entity with its fields,
// the roster, the scores. Returns whether a file was written.
@(gd_method)
hello_net_save :: proc(self: ^HelloNet) -> bool {
    if !self.ses.is_host || kboot.boot_phase(&self.boot) != .Playing {
        return false
    }

    file := knet.writer_make()
    defer knet.writer_destroy(&file)
    ksave.save_write(&self.ses, &file, SAVE_VERSION)

    if !ksave.write_file(SAVE_PATH, knet.writer_bytes(&file)) {
        return false
    }

    kcomms.comms_system(&self.comms, "The host saved the game")
    return true
}

// From the lobby: host the saved game instead of a new one. This window
// becomes its host, the squares stand where they stood, and each player who
// joins with the token they had gets their square back.
@(gd_method)
hello_net_load :: proc(self: ^HelloNet) -> bool {
    if kboot.boot_phase(&self.boot) != .Menu {
        return false
    }

    name := kboot.boot_name(&self.boot, kboot.DEFAULT_PLAYER_NAME)
    _, problem := ksave.resume(&self.ses, name, SAVE_PATH, SAVE_VERSION)

    switch problem {
    case .No_File:
        gui.lobby_set_status(&self.boot.ui, "There is no saved game")
        return false
    case .Bad_Envelope, .Wrong_Version:
        gui.lobby_set_status(&self.boot.ui, "The saved game is from another version")
        return false
    case .Corrupt:
        gui.lobby_set_status(&self.boot.ui, "The saved game cannot be read")
        return false
    case .Ok:
    }

    // The session holds the saved game now. Open the socket under it and
    // hand that socket to Kit; the Host button's own path would start a new
    // game and discard what was just loaded.
    if !gd.host(self.owner, kboot.boot_default_port(&self.boot)) ||
       !netgd.transport_adopt_peer(&self.boot.wire, &netgd.ENET) {
        gd.multiplayer_clear_peer(self.owner)
        ksess.session_reset(&self.ses)
        gui.lobby_set_status(&self.boot.ui, "Could not host (port taken?)")
        return false
    }

    gui.lobby_show_menu(&self.boot.ui, false, false)
    gui.chat_show(&self.boot.chat, true)
    return true
}
