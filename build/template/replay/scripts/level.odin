package scripts

import "core:math"
import gd "godot:godot"
import d "godot:replay/definitions"
import scene "godot:replay/godot/scene"
import game "../shared/game"

// What the scene authors for the game, read once before the Session opens: the
// pickup rules from the coin's PickupDef Resource (pickup_def.odin) and the
// level, here the coin's x from where the Coin node sits in main.tscn. Both are
// checked extractions into values the World keeps as its content identity, so
// moving the coin in the editor changes the game with no code edit. A level with
// more places reads a group node's children the same way: scene.bake_points for
// Marker2D children, scene.bake_rects for CollisionShape2D rectangles.
starter_content :: proc(coin: ^PickupView) -> (rules: game.Pickup_Rules, level: game.Level, report: d.Report) {
    rules, report = pickup_rules(cast(gd.Resource)coin.definition)

    if report.error != .None {
        return
    }

    ctx: scene.Bake_Context
    at := scene.bake_point(&ctx, coin.owner, "Coin")
    level.coin = scene.bake_integer(&ctx, i32, i64(math.round(at.position.x)), 40, 600, "Coin.position.x")
    return rules, level, ctx.report
}
