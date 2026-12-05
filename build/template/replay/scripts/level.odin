package scripts

import "core:math"
import rgd "godot:replay/godot"
import game "../shared/game"

// What the scene authors for the game, read once before the Session opens: the
// pickup rules from the coin's PickupDef Resource (pickup_def.odin) and the
// level, here the coin's x from where the Coin node sits in main.tscn. Both are
// checked extractions into values the World keeps as its content identity, so
// moving the coin in the editor changes the game with no code edit. A level with
// more places reads a group node's children the same way: rgd.bake_points for
// Marker2D children, rgd.bake_rects for CollisionShape2D rectangles.
starter_content :: proc(coin: ^PickupView) -> (rules: game.Pickup_Rules, level: game.Level, report: rgd.Report) {
    rules, report = pickup_rules(coin.definition)

    if report.error != .None {
        return
    }

    ctx: rgd.Bake_Context
    at := rgd.bake_point(&ctx, coin.owner, "Coin")
    level.coin = rgd.bake_integer(&ctx, i32, i64(math.round(at.position.x)), 40, 600, "Coin.position.x")
    return rules, level, ctx.report
}
