package kit_godot_instances

import gd "godot:godot"
import ext "godot:gdext"
import r "godot:kit/render"

// Bind a stream to one MultiMesh. The caller owns the resource and must
// keep writes to this batch exclusive. No Godot object pointer is retained.
Batch :: struct {
    stream: r.Stream,
    target: u64,
    capacity: int,
}

destroy :: proc(batch: ^Batch) {
    r.destroy(&batch.stream)
    batch^ = {}
}

publish :: proc(batch: ^Batch, object: gd.Object) -> bool {
    if object == nil {return false}
    id := u64(gd.object_get_instance_id(object))
    mesh := cast(gd.Multi_Mesh)object
    if id != batch.target {
        name := gd.new_string_name_cstring("MultiMesh", false)
        defer gd.free_string_name(name)
        if !gd.object_is_class(object, name) {return false}
    }
    s := &batch.stream
    count := int(gd.multi_mesh_get_instance_count(mesh))
    if id != batch.target || count != batch.capacity {
        if gd.multi_mesh_get_transform_format(mesh) != .Transform_3d ||
           bool(gd.multi_mesh_is_using_custom_data(mesh)) {return false}
        batch.target = id
        s.dirty = true
    }
    if count < s.used {
        count = max(count, 1)
        for count < s.used {count *= 2}
        gd.multi_mesh_set_instance_count(mesh, gd.Int(count))
        s.dirty = true
    }
    if r.needs_upload(s) {
        stride := bool(gd.multi_mesh_is_using_colors(mesh)) ? 16 : 12
        data := gd.new_packed_float32_array()
        defer gd.free_packed_float32_array(data)
        if gd.packed_float32_array_resize(&data, gd.Int(count * stride)) != 0 {return false}
        dst := ([^]f32)(ext.packed_float32_array_operator_index(&data, 0))[:count * stride]
        if !r.pack(s, dst, stride) {return false}
        gd.multi_mesh_set_buffer(mesh, data)
    }
    if int(gd.multi_mesh_get_visible_instance_count(mesh)) != s.used {
        gd.multi_mesh_set_visible_instance_count(mesh, gd.Int(s.used))
    }
    batch.capacity = count
    r.submitted(s)
    return true
}
