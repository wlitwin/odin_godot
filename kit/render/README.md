# Retained instance batches

`godot:kit/render` collects ordered 3D rows, partitions them by camera and
packs a live prefix. It has no Godot dependency. The optional
`godot:kit/godot/instances` adapter publishes that prefix to a MultiMesh.

```odin
import render "godot:kit/render"
import instances "godot:kit/godot/instances"
import gd "godot:godot"

Flock :: struct {
    close, distant: instances.Batch,
}

draw :: proc(f: ^Flock, view: ^render.View, birds: []render.Row, high, low: gd.Object) -> bool {
    render.partition(view, birds, 1.5, &f.close.stream, &f.distant.stream)
    return instances.publish(&f.close, high) && instances.publish(&f.distant, low)
}

destroy_flock :: proc(f: ^Flock) {
    instances.destroy(&f.close)
    instances.destroy(&f.distant)
}
```

A row holds three affine rows in world space, with the position at
indices 3, 7 and 11, followed by linear RGBA. Use a common coordinate
system for rows and camera. Set `View.sides` to four outward unit
normals through the eye. Zero normals disable plane rejection.
`reach` limits root distance. Add room for the object radius and any
movement between updates if the entire shape needs to stay visible.
`margin` expands the side planes. Use conservative bounds for wind,
pose changes and camera motion.

For perspective views set a unit `forward`, `focal_pixels` to half
the viewport height times the absolute projection Y scale and
`detail_pixels` to the largest projected radius for reduced detail.
Leave either pixel value zero to keep full detail. Partitioning does
not test depth occlusion. Never use the camera result as a list of
collision objects or offscreen shadow casters.

For arbitrary groups, call `begin` on every stream, including groups
which became empty, and `push` a row for each live instance. Keep the
stream in stable storage between frames. A custom backend can inspect
`needs_upload`, call `pack` into storage with stride 12 or 16 and set
its visible count to `used`. Call `submitted` only after success. A
shrinking count alone needs no upload. The hidden tail is padded with
valid rows to keep automatic bounds local.

Publish from the renderer's owner thread. Each batch requires exclusive
write access to its own 3D MultiMesh, with optional colours and no custom
data. The adapter borrows the object for the call, grows its capacity,
handles replacement targets and returns false for incompatible targets.
Treat live streams as owning their buffers. Do not copy them by value
or modify their backing arrays. Always destroy them at teardown.

Run `odin test tests/render_stream -collection:godot="$PWD"` from the
repository root. The optional native benchmark compares serial partitioning
and one persistent helper on deterministic grids. It validates both prefixes
and counts steady-state CPU allocations, excluding GPU upload.

```sh
odin run tests/render_stream/bench -collection:godot="$PWD" -o:speed
```
