//gd:extends Node2D
//gd:class Ball
package hello_net

import gd "godot:godot"
import knet "godot:kit/net"
import ksess "godot:kit/session"

REACH :: f32(28) // how close a square must be to pick the ball up, in pixels
HOLD_TICKS :: 10 // after the ball changed hands, nobody can take it for half a second

// The ball. Whoever holds it is its owner, and the owner's window writes its
// position every frame; with no owner it lies where it was left.
Ball :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
}

// "Give me the ball." Any player may ask. The host runs this rule for each
// request in the order they arrive, so when two players ask at once the first
// gets the ball and the second is refused by the hold time.
@(gd_command = knet.ACTION_ANY_SEAT)
ball_grab :: proc(self: ^Ball, game: ^HelloNet, by: knet.Player_Id) -> bool {
    player, found := player_owned_by(&game.boot, by)

    if !found || game.hold > 0 {
        return false
    }

    if abs(player.x - self.x) > REACH || abs(player.y - self.y) > REACH {
        return false
    }

    // From now on the asking player's window writes the ball's position.
    ksess.session_set_owner(&game.ses, self.net_id, by)
    game.hold = HOLD_TICKS
    return true
}

// "Put it down." Marked without a policy, so only the ball's owner, the
// player holding it, may send this.
@(gd_command)
ball_drop :: proc(self: ^Ball, game: ^HelloNet, by: knet.Player_Id) -> bool {
    ksess.session_set_owner(&game.ses, self.net_id, knet.PLAYER_ID_INVALID)
    game.hold = HOLD_TICKS
    return true
}
