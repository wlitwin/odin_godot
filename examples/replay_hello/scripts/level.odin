package replay_hello

// The arena both scenes play in, read from the scene. walls.tscn holds it: a
// StaticBody2D whose CollisionShape2D children are the walls, each a
// RectangleShape2D, in scene-tree order. hello.tscn and network.tscn instance
// it as their Walls node, so moving or resizing a wall in the editor changes
// the simulation with no code edit.

import gd "godot:godot"
import d "godot:replay/definitions"
import scene "godot:replay/godot/scene"
import game "../shared/hello"

hello_level :: proc(walls: gd.Node2d) -> (game.Level, d.Report) {
    ctx: scene.Bake_Context
    rects: [game.MAX_WALLS]scene.Level_Node
    count := scene.bake_rects(&ctx, walls, rects[:], "Walls")
    level := game.Level {
        wall_count = u8(count),
    }

    for rect, i in rects[:count] {
        level.walls[i] = {rect.min, rect.max}
    }

    return level, ctx.report
}
