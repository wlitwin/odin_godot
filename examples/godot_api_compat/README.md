# Odin-Godot API Compatibility Test

A small Godot 4.7 project that probes the Godot API surface needed by the OpenCity port. It is deliberately separate from OpenCity: it helps distinguish missing SDK bindings/runtime support from porting mistakes.

## What it checks

### Compile-time binding coverage

The Odin script calls generated bindings for:

- `Node3D` transforms
- `CharacterBody3D`: `set_velocity`, `move_and_slide`, `is_on_floor`
- `RigidBody3D`: `apply_central_impulse`, `get_linear_velocity`
- `VehicleBody3D`: steering, engine force, brake
- `VehicleWheel3D`: wheel radius and contact query
- `BoxMesh` / `BoxShape3D`: runtime construction, property configuration and assignment
- `Camera3D`: `make_current`, `is_current`
- `GeometryInstance3D`: material override
- `StandardMaterial3D` constructor and RefCounted helpers

If a named generated binding is missing or its signature differs, the Odin build should fail and identify the source line.

### Runtime coverage

- `@onready` child references
- Odin-declared signal, generated typed emitter, and callback
- `Area3D.body_entered` connected to an Odin method using `gd_connect`
- CharacterBody3D motion and floor collision
- RayCast3D force update and collision query
- RigidBody3D impulse and velocity response
- VehicleWheel3D property round-trip and contact method
- Camera3D current-camera behavior
- AnimationPlayer play-state helper
- Label `set_text` / `get_text`
- StandardMaterial3D creation, property read/write, assignment and reference ownership
- ShaderMaterial parameter update through the Variant-call bridge
- `gd.spawn` PackedScene helper
- Node3D position get/set
- Node groups and Input axis helper

## Build on Windows

Use the same environment as the SDK's normal Windows build:

1. Open an **x64 Native Tools Command Prompt for Visual Studio**.
2. Confirm `odin.exe` and `pwsh.exe` are in `PATH`.
3. Confirm `ODIN_GODOT_ROOT` points to your SDK checkout.
4. From this directory run:

```bat
build.bat
```

This uses the SDK's existing `build/build_scripts.ps1`, then copies the SDK core DLL into this test project. It intentionally uses the same build path as the normal project template.

## Run

Open this directory as a project in Godot 4.7 and run the project (F6/F5). Check the Output panel.

The script prints individual `PASS` / `FAIL` lines and a final summary. The `VehicleWheel3D` contact state is diagnostic rather than a hard assertion because vehicle-wheel settling can vary with physics settings and engine builds.

## Interpreting failures

- **Odin compile error:** the binding name/signature is unavailable or differs in this SDK revision. This is compile-time API coverage.
- **Runtime `FAIL`:** the binding compiled, but the Godot call, resource conversion, signal, or test-scene physics behavior did not work as expected.
- **RayCast / floor / Area signal failure:** inspect the test scene's collision masks, shapes, and node paths before concluding that the binding is broken.
- **Vehicle contact diagnostic only:** property access and contact-query API are tested independently of whether the wheel settles on the ground.

The project tests the SDK on your installed Windows/Godot toolchain; it is not pre-verified here because the Odin compiler, MSVC toolchain and Godot executable are not available in this environment.
