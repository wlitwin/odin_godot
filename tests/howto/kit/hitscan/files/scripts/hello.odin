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
import "core:fmt"
import "core:math/linalg"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // pixels per second
RANGE :: f32(400) // how far a beam reaches, in pixels
HIT_REACH :: f32(12) // a beam hits a square whose centre is this close to its line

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
    // The direction this window's square last moved in: where it fires.
    facing:        [2]f32,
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

    direction := gd.get_vector("move_left", "move_right", "move_up", "move_down")
    move := direction * SPEED * f32(delta)
    player.x = clamp(player.x + move.x, 8, 632)
    player.y = clamp(player.y + move.y, 8, 352)

    if direction != {} {
        self.facing = {direction.x, direction.y}
    }

    // Ask the host to fire, from where this square stands in this window.
    if gd.is_action_just_pressed("fire") {
        actors.player_zap_cmd(&self.boot, player, player.x, player.y, self.facing.x, self.facing.y)
    }
}

// What one beam looks for, and what it found. session_rewound hands its
// query a single pointer, so everything the query needs is in here.
Beam :: struct {
    game:    ^HelloNet,
    shooter: ^actors.Player,
    from:    [2]f32,
    toward:  [2]f32, // unit length
    hit:     ^actors.Player, // the nearest square on the line, or nil
    hit_at:  f32, // how far along the line it is
}

// Runs on the host after it accepted a request to fire. The shooter aimed at
// squares as their window drew them, which is where those squares were a
// moment ago. session_rewound puts every other player's square back there
// for the length of the query, so the beam is tested against what the
// shooter saw.
@(gd_hook)
player_zap_then :: proc(game: ^HelloNet, self: ^actors.Player, by: knet.Player_Id, ox, oy, dx, dy: f32) {
    beam := Beam {
        game    = game,
        shooter = self,
        from    = {ox, oy},
        toward  = linalg.normalize([2]f32{dx, dy}),
        hit_at  = RANGE,
    }

    ksess.session_rewound(&game.ses, by, &beam, proc(user: rawptr) {
        beam := cast(^Beam)user

        for player in player_all(&beam.game.boot) {
            target := player.entity

            if target == beam.shooter {
                continue
            }

            offset := [2]f32{target.x, target.y} - beam.from
            along := linalg.dot(offset, beam.toward)
            beside := abs(offset.x * beam.toward.y - offset.y * beam.toward.x)

            if along < 0 || along > beam.hit_at || beside > HIT_REACH {
                continue
            }

            beam.hit = target
            beam.hit_at = along
        }
    })

    // The squares are back where they are now. Change the game here, not
    // inside the query.
    if beam.hit != nil {
        beam.hit.hits += 1
    }
}

// The host's fixed step: count each square's reload time down.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    for player in player_all(&self.boot) {
        player.entity.reload = max(player.entity.reload - 1, 0)
    }
}

// Runs on every window when a square's hit count changes.
@(gd_hook)
player_hits_edge :: proc(self: ^actors.Player, old, new: u8) {
    gd.set_text(self.count, fmt.tprint(new))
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
    // A square that reaches this window with hits already counted.
    gd.set_text(self.count, fmt.tprint(self.hits))
}
