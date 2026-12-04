Box3D authoring

The SDK ships this addon beside `addons/odin_godot`. Copy both directories
into the project and enable Box3D Authoring in Project Settings → Plugins.
Use Project → Tools → Box3D: setup and status, then Install tools and build.
The same setup panel appears in the Inspector. It uses the ordinary Odin build
and reports progress, missing compiler, failures and loaded-tool readiness.

Updates replace only unchanged managed tool sources. Local changes are listed
and preserved; merge them with tool_module or build your customized sources.
Commit modules/box3d_authoring_tools/.box3d-tools.json with the module so its
installation record survives clones and cache cleanup.

 Create a Box3DWorld3D, then
Box3DBody3D/Box3DSensor3D children. New editor objects receive saved stable IDs;
runtime construction still supplies explicit stable_key values. Resource classes are
Box3DBoxShape3D, Box3DSphereShape3D, Box3DCapsuleShape3D, Box3DHullShape3D,
Box3DMeshShape3D and Box3DHeightfieldShape3D. Ordinary .tres/.tscn serialization
stores exported values/scripts. Nodes never step physics or become rollback state.

Godot's own **Duplicate** (Ctrl+D, Cmd+D on macOS), copy/paste and repeated
instancing are safe: a node that enters the edited scene with an ID already used
in its World gets a new ID, and the node that was there keeps its ID and its
references. Joints and characters copied together with their bodies follow the
copies; a copied World keeps its contents' IDs in its new namespace. Shared shape
Resources stay shared; Local To Scene shapes become private to the copies. Cut
and paste keeps IDs, and opening or reloading a scene never changes saved IDs.
Copies inside a closed scene instance get new IDs once Editable Children is on.
**Duplicate shape** gives a body-local shape copy its own Resource and ID.
**Stable ID** / **New ID** updates incoming references when rekeying a body. These
controls do not need the compiled Odin tools. Runtime data extraction does not
require the editor plugin.

Select a body to drag its shapes in the viewport: face handles resize a box from
one side (hold Alt to resize both sides), and sphere, capsule radius and capsule
end handles resize those shapes; a shape placed away from the body's origin has a
center handle that moves it within its body.
Handles edit the shape Resource, so a shared Resource changes for every body that
uses it, and every drag is one undoable edit. The body's Inspector compares its
box, sphere and capsule shapes with its BoxMesh, SphereMesh and CapsuleMesh visuals
(paired in order) and offers **Fit shape to visual** and **Fit visual to shape**.
Nothing is kept in step automatically, so a visual may differ on purpose.

Shape `category_bits`/`mask_bits` (and a character configuration's) are Godot's
3D physics layer checkboxes, named in Project Settings → Layer Names → 3D Physics.
Layer 1 is bit 1, layer 2 is bit 2, layer 3 is bit 4, and so on; scenes store and
bake the same integer bit fields.

World `box3d_definition()` returns a detached Dictionary; `box3d_definition_json()`
returns exact Scene_Input JSON using full float precision. Invalid input returns
an empty result; `box3d_diagnostics()`/`box3d_diagnostics_json()` supplies bounded
field/code/message errors. No native handle, instance ID or scene path is an ID.
Diagnostic scene paths are not definition data. Body pose is relative to the
World; its global rigid transform is the presentation coordinate frame. Shape
local_pose and positive scale are passed to the shared baker, never discarded.
Sphere center and both capsule endpoints are explicit. Hull limit is256 points.
Mesh/heightfield require Static, non-sensor and sensor events disabled. Box3D mesh
collision is one-sided and counter-clockwise, the reverse of Godot's front faces;
Box3DEditorMeshBaker converts the winding, and Box3DMeshCleanup welds and repairs
meshes assembled from parts (see mesh_cleanup.gd). Heightfield
triangulation and every stable ID/content hash belong to the shared Odin baker.

Less common Box3D settings sit in Inspector groups and default to Box3D's own
values: World "Solver" (restitution/hit thresholds, contact stiffness, damping and
push-out speed, speed limit, restitution iterations), Body "Motion" (fast rotation
for wheels and balls, axis locks, continuous-collision safety factor, contact
recycling) and shape "Surface"/"Contacts" (rolling resistance, conveyor tangent
velocity, contact creation on add, speculative contacts). See box3d/README.md.

Same resource key on different bodies denotes the same immutable geometry;
per-instance sensor/material/filter definitions stay separate. Duplicate body or
per-body resource keys fail. Layer and mask fields accept the 32 layers Godot
names (0 to 4294967295); other values, including negative mask shortcuts, are
rejected rather than truncated or reinterpreted. The Odin definitions can
express Box3D's full u64 filter domain directly.
