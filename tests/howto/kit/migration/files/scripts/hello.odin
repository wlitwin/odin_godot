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

import "core:fmt"
import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import gui "godot:ui"

SPEED :: f32(160) // pixels per second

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
    // Something only the host keeps: how long the game has run. `backup`
    // puts it in the copy of the game that the host sends to its successor.
    seconds:       i32 `gd:"backup"`,
    ticks:         int,
    // A line of text for this window only.
    hint:          gd.Label `gd:"onready=Hint"`,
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

// The host's fixed step: count the seconds the game has run. This number is
// on no entity, so no other window has it.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing {
        return
    }

    self.ticks += 1

    if self.ticks >= ksess.session_tick_hz(&self.ses) {
        self.ticks = 0
        self.seconds += 1
        gd.set_text(self.hint, fmt.tprintf("Hosting for %d s", self.seconds))
    }
}

// On the host, every few seconds: write what only the host knows into the
// copy that goes to its successor. Entities, the roster and the scores are
// already in that copy. hello_net_backup_write is generated from the fields
// tagged `backup`.
@(gd_hook)
hello_net_backup :: proc(self: ^HelloNet, w: ^knet.Writer) {
    hello_net_backup_write(self, w)
}

// On the successor, once, when it has become the host: read the same values
// back, in a game that now holds every entity as the old host last sent it.
@(gd_hook)
hello_net_took_over :: proc(self: ^HelloNet, r: ^knet.Reader) {
    if hello_net_backup_read(self, r) {
        gd.set_text(self.hint, fmt.tprintf("Hosting for %d s", self.seconds))
    }
}

// On every window, when the old game is taken down before the new host's
// copy arrives: forget anything this script keeps about entities itself.
// The entities are removed and created again for you.
@(gd_hook)
hello_net_wiped :: proc(self: ^HelloNet) {
}

// On every window, at each step of the hand-over: say what is going on.
@(gd_hook)
hello_net_migrating :: proc(self: ^HelloNet, step: kboot.Migrate_Step, target: string, try: int) {
    switch step {
    case .Taking_Over:
        gd.set_text(self.hint, "The host left. You are the host now.")
    case .Reconnecting, .Joining_Room:
        gd.set_text(self.hint, "The host left. Rejoining...")
    case .No_Successor, .No_Backup, .Reconnect_Failed, .Raise_Failed, .Resume_Corrupt, .Gave_Up:
        gui.lobby_set_status(&self.boot.ui, "The host left and the game could not continue")
    }
}
