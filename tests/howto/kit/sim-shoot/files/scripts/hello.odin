//gd:extends Node2D
//gd:class HelloSim
package hello_sim

// Hello, server authority: examples/hello_net moved to Kit's simulation lane,
// following the promotion checklist in docs/kit/sim.md. The server decides
// where every square is; each client still moves its own square the moment a
// key goes down (prediction), and draws the other squares slightly in the
// past, between server snapshots (interpolation).
//
// Compared with hello_net, the changes are: the `predict` tags and the
// @(gd_tick) in actors/player.odin, the @(gd_sample) below, a `lane` field,
// a choice of network profile, and a second scene for even-numbered players.
// The lobby handlers, the per-player spawn and late joins are the same
// default session flow, and the Session group in the Inspector holds the
// lobby text, the minimum player count and the profile. To run it:
//
//   bash build/build_scripts.sh examples/hello_sim
//   $GODOT --path examples/hello_sim -- --role=host &
//   $GODOT --path examples/hello_sim -- --role=join --latency=120
//
// `--role=serve` runs a dedicated authority with no square of its own:
//
//   $GODOT --headless --path examples/hello_sim -- --role=serve
//
// `--role=watch` joins as a spectator with no square, and `--role=solo` plays
// alone with no network.

import actors "actors"
import "core:fmt"
import "core:math/linalg"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import ksim "godot:kit/sim"

ENV :: "HELLO" // the launch-setting prefix: HELLO_ROLE or --role, and so on
RANGE :: f32(400) // how far a beam reaches, in pixels
HIT_REACH :: f32(12) // a beam hits a square whose centre is this close to its line

HelloSim :: struct {
    owner:         gd.Node2d,
    ses:           ksess.Session,
    comms:         kcomms.Comms,
    boot:          kboot.Boot,
    lane:          ksim.Lane, // fixed ticks, prediction and correction
    // The Session group in the Inspector, saved in hello.tscn: the lobby
    // text, the minimum player count and the Listen-server action profile.
    session:       kboot.Settings,
    // One gameplay type, two scenes: Player is entity type 1 and each
    // player's avatar, and the Diamond variant is a second scene for it.
    player_scene:  gd.Packed_Scene `gd:"entity=actors.Player:1,avatar"`,
    diamond_scene: gd.Packed_Scene `gd:"entity=actors.Player:1,variant=Diamond"`,
    // Where squares appear: the Marker2D children of Spawns in hello.tscn.
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}

hello_sim_ready :: proc(self: ^HelloSim) {
    // A dedicated authority (`--role=serve`, or Serve as the Inspector's
    // role) runs the stricter competitive profile. Every other role runs the
    // scene's profile, the listen-server one. The simulation code is the same
    // for both.
    net_cfg: kboot.Network_Config

    if kboot.settings_role(&self.session, ENV) == .Serve {
        net_cfg = kboot.network_profile(.Dedicated_Competitive)
    }

    if !hello_sim_net_attach(self, kboot.Options{env = ENV}, net_cfg) {
        return
    }
}

hello_sim_process :: proc(self: ^HelloSim, delta: f64) {
    // Network traffic, input sampling, simulation ticks and correction all
    // happen in here; player_tick moves the squares.
    hello_sim_net_frame(self, delta, knet.now_s())
}

// Fill this window's input for one tick from the move_* actions in the
// project's Input Map (the arrow keys). The lane sends it to the server,
// which simulates it, while this window predicts it at once. The field rules
// on Player_Input (`range=-1:1`) are enforced on both sides.
@(gd_sample)
hello_sample :: proc(self: ^HelloSim, tick: u64, input: ^actors.Player_Input) {
    input^ = {}

    if gd.is_action_pressed("move_right") {
        input.move[0] += 1
    }

    if gd.is_action_pressed("move_left") {
        input.move[0] -= 1
    }

    if gd.is_action_pressed("move_down") {
        input.move[1] += 1
    }

    if gd.is_action_pressed("move_up") {
        input.move[1] -= 1
    }

    if gd.is_action_pressed("fire") {
        input.fire = 1
    }
}

// Runs on the server for a tick in which a square fired, once, and never when
// ticks are run again. The shooter aimed at squares as their window drew
// them, a moment in the past: between the two rewind calls every other
// square stands where that window showed it.
@(gd_hook)
player_tick_then :: proc(game: ^HelloSim, self: ^actors.Player, by: knet.Player_Id, fired: bool) {
    if !fired {
        return
    }

    from := [2]f32{self.x, self.y}
    toward := linalg.normalize([2]f32{f32(self.facing[0]), f32(self.facing[1])})
    hit: ^actors.Player
    hit_at := RANGE

    ksim.lane_rewound_begin(&game.lane, by)

    for player in player_all(&game.boot) {
        target := player.entity

        if target == self {
            continue
        }

        offset := [2]f32{target.x, target.y} - from
        along := linalg.dot(offset, toward)
        beside := abs(offset.x * toward.y - offset.y * toward.x)

        if along < 0 || along > hit_at || beside > HIT_REACH {
            continue
        }

        hit = target
        hit_at = along
    }

    ksim.lane_rewound_end(&game.lane)

    // The squares are back in the present. The count is not simulated state,
    // so it changes here, on the server, and is replicated.
    if hit != nil {
        hit.hits += 1
    }
}

// Runs on every window when a square's hit count changes.
@(gd_hook)
player_hits_edge :: proc(self: ^actors.Player, old, new: u8) {
    gd.set_text(self.count, fmt.tprint(new))
}

// Runs on the server before each player's square is created: even-numbered
// players get the diamond scene.
@(gd_hook)
player_variant :: proc(game: ^HelloSim, seat: knet.Player_Id) -> Player_Variant {
    return u64(seat) % 2 == 0 ? .Diamond : .Default
}

// Runs on the server for each new square, after it is placed at its spawn
// point and before its spawn is sent.
@(gd_hook)
player_seated :: proc(game: ^HelloSim, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
}

// Runs on every window when a square arrives with its spawn values set, and
// already standing where they say.
@(gd_hook)
player_born :: proc(game: ^HelloSim, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    hues := [4]gd.Color{{0.9, 0.5, 0.2, 1}, {0.3, 0.7, 0.9, 1}, {0.5, 0.9, 0.4, 1}, {0.9, 0.4, 0.7, 1}}
    gd.polygon2d_set_color(self.skin, hues[int(self.pid) % 4])
    // A square that reaches this window with hits already counted.
    gd.set_text(self.count, fmt.tprint(self.hits))
}
