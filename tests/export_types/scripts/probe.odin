//gd:extends Node
//gd:class Probe
package export_types_scripts

// ----------------------------------------------------------------------------
// Probe — a breadth test for @export across the Variant-type spectrum + export hints.
//
// Every field below is surfaced to GDScript/Inspector through the generic core
// marshalling (per-type Variant<->type constructors). The struct-tag hint specs drive the
// Inspector editor widgets:
//   - range=MIN:MAX[:STEP]  -> a numeric slider
//   - enum=A:B:C            -> a dropdown of named int values
//   - multiline             -> a multi-line text box
//   - resource=Texture2D    -> a typed resource picker
// An enum-typed field needs no hint: it exports as an Int whose dropdown lists the
// enum's members. See docs/authoring-guide for the full type list + hint syntax.
// ----------------------------------------------------------------------------

import gd "godot:godot"

// Signed, with values that do not run 0, 1, 2: the dropdown pairs each label with
// its value, and a negative value reads back negative from the 2-byte field.
Stance :: enum i16 {
    Crouch = -1,
    Stand  = 0,
    Sprint = 1,
}

// Unsigned, with a value above a signed byte's range: 200 reads back as 200, not
// as the -56 a sign-extended read of the 1-byte field would give.
Rank :: enum u8 {
    Low  = 1,
    High = 200,
}

// Values 0, 1, 2, ...: the labels alone, each the member name as Godot's
// String.capitalize shows it.
Label_Case :: enum u8 {
    Friends_Coop,
    RapidFire,
    HTTPServer,
    Level2_Boss,
}

// An exported struct carrying an enum, like kboot.Settings: registers as
// `loadout_stance`.
Loadout :: struct {
    stance: Stance `gd:"export"`,
}

Probe :: struct {
    owner:       gd.Node,
    // scalar atoms with hints
    health:      i32 `gd:"export,range=0:100:5"`, // ranged int (narrowed to i32)
    mode:        i32 `gd:"export,enum=Idle:Walk:Run"`, // enum-int dropdown
    description: gd.String `gd:"export,multiline"`, // multi-line text
    // math structs (whole-struct Variants, no narrowing)
    velocity:    gd.Vector3 `gd:"export"`,
    tint:        gd.Color `gd:"export"`,
    grid:        gd.Vector2i `gd:"export"`,
    // container / path / packed
    scores:      gd.Packed_Int32_Array `gd:"export"`,
    target:      gd.Node_Path `gd:"export"`,
    // typed resource picker
    texture:     gd.Object `gd:"export,resource=Texture2D"`,
    // typed arrays (tag form) — BOTH set from the scene file (regression: scene-assigned
    // typed-array exports used to crash inst_set during SceneState::instantiate; the
    // suite previously only exercised the Inspector/set() path).
    nums:        gd.Array `gd:"export,array=int"`,
    table:       gd.Array `gd:"export,array=Resource"`,
    // enum exports, and a plain unsigned byte read back zero-extended
    stance:      Stance `gd:"export"`,
    rank:        Rank `gd:"export"`,
    labels:      Label_Case `gd:"export"`,
    small:       u8 `gd:"export"`,
    loadout:     Loadout,
}
