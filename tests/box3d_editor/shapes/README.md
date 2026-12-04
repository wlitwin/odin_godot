# Shape authoring acceptance

Run `nix develop --command bash tests/box3d_editor/shapes/run.sh` from the
repository root. The runner preserves an isolated project and its logs.

The real editor checks that shape and character `category_bits`/`mask_bits` use
Godot's 3D physics layer editor, that its menu lists the project's layer names,
that a layer click is an undoable edit of the same integer, that text saved with
explicit bits loads unchanged, and that values outside the 32 layers are
reported. It drags box face (one-sided and Alt symmetric), sphere radius,
capsule end and radius, and shape position handles through the registered gizmo
with a real camera, including cancel, undo and redo, and confirms that bodies in
closed scene instances cannot be edited by handles.

It then compares and fits box, sphere and capsule shapes with their primitive
visuals through the real Inspector control and the plugin, including visuals
below a turned group, undo and redo, a deliberate difference that stays,
non-uniform scale refusal, and bodies whose shapes and visuals do not pair.

A fresh process reloads the saved scene and compares its definition and visual
placement, and the shared Odin baker accepts the final definition with the chosen
layer bits. No native solver library or compiled editor tool module is needed.
