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

SPEED :: f32(160) // pixels per second

// A nudge from one player to another. A message is a small struct of
// fixed-size fields with no gaps between them.
Nudge :: struct {
    to:   u8, // the player it is for
    from: u8, // filled in by the host, which knows who sent it
}

// The route number of the message. Kit uses 0, 2 and 3 itself.
TAG_NUDGE :: u8(4)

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

    // Nudge the nearest other player. A client's messages go to the host,
    // which passes this one on; the host delivers its own directly.
    if gd.is_action_just_pressed("nudge") {
        if target, found := nearest_other(self, player); found {
            nudge := Nudge {
                to   = target.pid,
                from = player.pid,
            }

            if self.ses.is_host {
                nudge_deliver(self, nudge)
            } else {
                hello_net_nudge_send(&self.ses, nudge, ksess.HOST_PEER)
            }
        }
    }
}

// The square nearest to `me` that is not `me`.
nearest_other :: proc(self: ^HelloNet, me: ^actors.Player) -> (^actors.Player, bool) {
    best: ^actors.Player
    best_distance := max(f32)

    for row in player_all(&self.boot) {
        other := row.entity
        distance := abs(other.x - me.x) + abs(other.y - me.y)

        if other != me && distance < best_distance {
            best, best_distance = other, distance
        }
    }

    return best, best != nil
}

// Runs when a nudge message arrives. On the host, `from` is the player whose
// connection it came on, so the host can trust it and stamps it on the
// message. On a client the message came from the host, and `from` is not set.
@(gd_message = "TAG_NUDGE")
hello_net_nudge :: proc(self: ^HelloNet, from: knet.Player_Id, msg: Nudge) {
    nudge := msg

    if self.ses.is_host {
        nudge.from = u8(from)
    }

    nudge_deliver(self, nudge)
}

// Show a nudge that is for this window's player, or, on the host, pass on
// one that is for somebody else.
nudge_deliver :: proc(self: ^HelloNet, nudge: Nudge) {
    if knet.Player_Id(nudge.to) == self.ses.me {
        name := "someone"

        if sender, known := ksess.session_player(&self.ses, knet.Player_Id(nudge.from)); known {
            name = sender.name
        }

        gd.set_text(self.hint, fmt.tprintf("%s nudged you", name))
    } else if self.ses.is_host {
        hello_net_nudge_send_to(&self.ses, knet.Player_Id(nudge.to), nudge)
    }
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
