package fixture
import definitions "godot:replay/definitions"
import gd "godot:godot"
import rgd "godot:replay/godot"

fixture :: proc() {
    store: definitions.Store([2]f32)
    definitions.init(&store, 2)
    ref, report := rgd.bake(
        &store,
        gd.Packed_Scene(nil),
        1,
        proc(scene: gd.Packed_Scene, ctx: ^rgd.Bake_Context) -> [2]f32 {
            root := rgd.bake_scene2(ctx, scene, "$.scene")
            point, _ := rgd.bake_marker2(ctx, root, "Spawn")
            return point
        },
    )
    bytes, result := definitions.artifact_export(&store, ref, 7)
    defer delete(bytes)
    definitions.artifact_import(&store, bytes, 1, 7)
    registry: definitions.Registry([2]f32, u32)
    definitions.registry_init(&registry, 8)
    defer definitions.registry_destroy(&registry)
    values := [1]definitions.Archetype([2]f32, u32){{0, {1, 2}, 3}}
    validator: proc(_: definitions.Archetype([2]f32, u32)) -> definitions.Report
    definitions.registry_publish(&registry, values[:], []u32{0}, validator)
    definitions.pin(&store, ref)
    definitions.unpin(&store, ref)
    definitions.destroy(&store)
}
