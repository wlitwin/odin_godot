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
import "core:strings"
import actors "actors"
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import kitems "godot:kit/items"
import knet "godot:kit/net"
import ksess "godot:kit/session"

SPEED :: f32(160) // pixels per second

// The kinds of item. The numbers travel in every slot; the names and stack
// sizes do not, so every window registers the same table in _ready.
GEM :: kitems.Item_Id(1)
KEY :: kitems.Item_Id(2)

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
    // The chest's scene, registered as network entity type 2.
    chest_scene:   gd.Packed_Scene `gd:"entity=Chest:2"`,
    // The item kinds: name and how many fit in one slot.
    items:         kitems.Table,
}

hello_net_ready :: proc(self: ^HelloNet) {
    // Build the lobby, chat and network stack from the Session group's
    // values. `env = "HELLO"` turns on the launch settings, which win over
    // the scene: HELLO_ROLE or --role, HELLO_PORT or --port, and so on.
    if !hello_net_attach(self, kboot.Options{env = "HELLO"}) {
        return
    }

    kitems.items_register(&self.items, GEM, "gem", 99) // up to 99 gems in a slot
    kitems.items_register(&self.items, KEY, "key", 1) // keys do not stack
}

// Runs when the game node is freed, before Kit cleans up: release what this
// script allocated itself.
hello_net_finalize :: proc(self: ^HelloNet) {
    kitems.table_destroy(&self.items)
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

    // Ask for one item from the first slot of the chest that holds something.
    if gd.is_action_just_pressed("use") {
        for chest in chest_all(&self.boot) {
            for slot, index in chest.entity.slots {
                if slot.count > 0 {
                    chest_take_cmd(&self.boot, chest.entity, i32(index))
                    break
                }
            }
        }
    }
}

// The host puts one chest in the middle with three gems and a key.
@(gd_step = "authority")
hello_net_host_step :: proc(self: ^HelloNet) {
    if kboot.boot_phase(&self.boot) != .Playing || len(chest_all(&self.boot)) > 0 {
        return
    }

    chest, id := chest_spawn(&self.boot)
    chest.x, chest.y = 320, 180
    kitems.add(&self.items, chest.slots[:], GEM, 3)
    kitems.add(&self.items, chest.slots[:], KEY, 1)
    kboot.boot_spawn_send(&self.boot, id)
}

// Slots as text for a label: "gem x3, key".
slots_text :: proc(self: ^HelloNet, slots: []kitems.Slot) -> string {
    parts := make([dynamic]string, context.temp_allocator)

    for slot in slots {
        if slot.count == 1 {
            append(&parts, kitems.items_name(&self.items, slot.item))
        } else if slot.count > 1 {
            append(&parts, fmt.tprintf("%s x%d", kitems.items_name(&self.items, slot.item), slot.count))
        }
    }

    return strings.join(parts[:], ", ", context.temp_allocator)
}

// Runs on every window when a player's bag changes.
@(gd_hook)
player_bag_edge :: proc(game: ^HelloNet, self: ^actors.Player, old, new: [4]kitems.Slot) {
    gd.set_text(self.list, slots_text(game, self.bag[:]))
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
    gd.set_text(self.list, slots_text(game, self.bag[:]))
}
