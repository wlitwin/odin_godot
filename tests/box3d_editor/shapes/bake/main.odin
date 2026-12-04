package main

import "core:fmt"
import "core:os"
import a "godot:box3d/authoring"

// The shared baker accepts the editor's final definition and keeps the layer
// and mask bits chosen through the Inspector's layer editor.
main :: proc() {
    assert(len(os.args) == 2, "expected the editor definition JSON path")
    bytes, error := os.read_entire_file(os.args[1], context.allocator)
    assert(error == nil)
    defer delete(bytes)
    scene, problem := a.parse_and_bake(bytes)
    assert(problem.error == .None, fmt.tprintf("%v %s", problem.error, problem.field))
    defer a.destroy(&scene)
    assert(len(scene.data.bodies) == 4 && len(scene.data.shapes) == 5)
    found := false

    for shape in scene.data.shapes {
        if shape.stable_key == "crate.shape" {
            assert(shape.definition.category_bits == 6 && shape.definition.mask_bits == 5)
            found = true
        }
    }

    assert(found, "crate shape is baked")
    fmt.println("BOX3D_SHAPES_BAKE_OK bodies=4 shapes=5")
}
