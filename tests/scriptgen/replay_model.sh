# ----------------------------------------------------------------------------
# Replay model generation (scriptgen/replay_model.odin). Sourced by run.sh,
# which defines ROOT, ODIN, SGEN, work, fail and has.
#
#   1. A complete model package: every field rule, the generated callbacks,
#      validators that accept and reject boundary values, and content identity.
#   2. Names the package writes itself are kept and listed in the header.
#   3. Determinism, `-check`, and a stale file after a declaration changes.
#   4. The module build writes the file into an imported shared package and
#      removes it when the marker goes.
#   5. Every refused form fails with its file and line.
#   6. Every checked-in replay_model.gen.odin in the repository is current.
#
# Model packages compile with no custom-attribute flags: the fixtures below run
# `odin test` and `odin check` on them without any.
# ----------------------------------------------------------------------------

rm_root="$work/replay_model"
mkdir -p "$rm_root"

# rm_replace FILE OLD NEW — replace OLD, which must occur exactly once in FILE.
rm_replace() {
    python3 - "$1" "$2" "$3" <<'PY' || fail "fixture edit: the anchor must occur exactly once in $1"
import sys
path, old, new = sys.argv[1:]
text = open(path).read()
if text.count(old) != 1:
    sys.exit(1)
open(path, 'w').write(text.replace(old, new))
PY
}

# ---- 1. the complete form -----------------------------------------------------
rm_pkg="$rm_root/game"
mkdir -p "$rm_pkg"
cat >"$rm_pkg/game.odin" <<'ODIN'
//gd:replay_model
package rm_game

import r "godot:replay"

SEATS :: 2
LIMIT :: i32(40)
SWAY :: 3

Kind :: enum u8 {
    Walker = 1,
    Flyer  = 4,
}

Unit :: struct {
    hp:   i16 `replay:"range=1:100"`,
    kind: Kind,
}

Rules :: struct {
    reach:  i32 `replay:"range=1:LIMIT"`,
    speed:  f32 `replay:"range=0.5:4"`,
    sway:   i8 `replay:"range=-SWAY:SWAY"`,
    kinds:  [2]Kind,
    owners: r.Seats,
}

Extra :: union {
    i32,
    f32,
}

World :: struct {
    grid:   [2][3]u8 `replay:"range=0:9"`,
    units:  r.Pool(Unit, 4),
    seats:  r.Seats,
    owner:  r.Seat,
    flying: bool,
    rules:  Rules `replay:"content"`,
    extra:  Extra `replay:"unchecked"`,
    total:  u32,
    secret: Kind `replay:"authority"`,
}

Control :: struct {
    move: [2]i8 `replay:"range=-1:1"`,
    aim:  f32 `replay:"range=-1:1"`,
}

Action :: struct {
    kind:  Kind,
    count: u8 `replay:"range=1:3"`,
}

Event :: struct {
    seat: r.Seat,
}

step :: proc(w: ^World, controls: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {}

action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
    return true
}

world_invariant :: proc(w: World) -> bool {
    return w.total < 1000
}

control_invariant :: proc(c: Control) -> bool {
    return c.move[0] == 0 || c.move[1] == 0
}
ODIN
"$SGEN" -replay-model "$rm_pkg" -godot:"$ROOT" >"$rm_root/full.log" 2>&1 \
    || { cat "$rm_root/full.log"; fail "the complete Replay model fixture must generate"; }
rm_gen="$rm_pkg/replay_model.gen.odin"
[[ -f "$rm_gen" ]] || fail "-replay-model must write replay_model.gen.odin"
grep -q '^package rm_game$' "$rm_gen" || fail "the generated file must join the model package"
grep -q '^import r "godot:replay"$' "$rm_gen" || fail "the generated file must import godot:replay for seat and pool checks"
grep -q '^import schema "godot:replay/schema"$' "$rm_gen" || fail "content identity must import godot:replay/schema"
if grep -E '^import' "$rm_gen" | grep -v -e '"godot:replay"' -e '"godot:replay/net"' -e '"godot:replay/schema"' | grep -q .; then
    fail "the generated file must import only engine-free godot:replay packages"
fi
for want in \
    'Model :: net.Model(World, Control, Action, Event, SEATS)' \
    'Net_Event :: net.Net_Event(Event)' \
    'model_callbacks :: proc() -> Model {' \
    'model :: proc() -> Model {' \
    'hold :: proc(value: Control) -> Control {' \
    'content :: proc(world: World) -> u64 {' \
    'if item2 > 9 {' \
    'if value.seats - r.seats_below(SEATS) != {} {' \
    'if value.owner != r.NO_SEAT && (value.owner < 0 || int(value.owner) >= SEATS) {' \
    'if !r.pool_valid(value.units) {' \
    'if !value.units.alive[slot] {' \
    'if !enum_member(item.kind) {' \
    'if value.rules.reach < 1 || value.rules.reach > LIMIT {' \
    'if !(value.rules.speed >= 0.5 && value.rules.speed <= 4) {' \
    'if value.rules.sway < -SWAY || value.rules.sway > SWAY {' \
    'return world_invariant(value)' \
    'return control_invariant(value)' \
    'if value.count < 1 || value.count > 3 {'; do
    grep -qF "$want" "$rm_gen" || { cat "$rm_gen"; fail "the generated model lacks: $want"; }
done
grep -q 'value.flying' "$rm_gen" && fail "a bool field needs no generated check"
grep -q 'value.extra' "$rm_gen" && fail "an unchecked field must not be checked"
grep -q 'value.secret' "$rm_gen" && fail "an authority-only field, which clients do not receive, must not be checked"
grep -q 'value.total' "$rm_gen" && fail "an untagged integer needs no generated check"
grep -q 'Generated here: Model, Net_Event, model_callbacks, model, control_valid,' "$rm_gen" \
    || fail "the header must list the generated names"
grep -q 'Written in the package and kept: none.' "$rm_gen" || fail "the header must say nothing was kept"

# The generated validators accept and reject the boundary values.
cat >"$rm_pkg/boundary_test.odin" <<'ODIN'
package rm_game

import "core:testing"
import r "godot:replay"
import schema "godot:replay/schema"

@(test)
boundaries :: proc(t: ^testing.T) {
    // The tags the generator reads are accepted by the Replay schema.
    for type in ([3]typeid{World, Control, Action}) {
        s: schema.Schema
        testing.expect_value(t, schema.init(&s, type).error, schema.Error.None)
        schema.destroy(&s)
    }

    testing.expect(t, control_valid({move = {1, 0}, aim = -1}))
    testing.expect(t, !control_valid({move = {2, 0}}))
    testing.expect(t, !control_valid({move = {0, -2}}))
    testing.expect(t, !control_valid({move = {1, 1}}), "the Control invariant joins the validator")
    nan := f32(0)
    nan = nan / nan
    testing.expect(t, !control_valid({aim = nan}), "NaN is outside every float range")
    testing.expect(t, !control_valid({aim = 1.5}))
    testing.expect(t, action_valid({kind = .Flyer, count = 3}))
    testing.expect(t, !action_valid({kind = .Flyer, count = 0}))
    testing.expect(t, !action_valid({kind = .Flyer, count = 4}))
    testing.expect(t, !action_valid({kind = transmute(Kind)u8(2), count = 1}), "an undeclared enum value is refused")

    w := World {
        owner = r.NO_SEAT,
        rules = {reach = 1, speed = 0.5, kinds = {.Walker, .Flyer}},
    }
    testing.expect(t, state_valid(w))
    w.grid[1][2] = 10
    testing.expect(t, !state_valid(w), "a nested array element is range-checked")
    w.grid[1][2] = 9
    w.owner = 1
    testing.expect(t, state_valid(w))
    w.owner = 2
    testing.expect(t, !state_valid(w), "a seat at SEATS is refused")
    w.owner = -2
    testing.expect(t, !state_valid(w), "a seat below NO_SEAT is refused")
    w.owner = r.NO_SEAT
    w.seats = {1}
    testing.expect(t, state_valid(w))
    w.seats = {2}
    testing.expect(t, !state_valid(w), "a seat set holding SEATS is refused")
    w.seats = {}
    w.rules.owners = {5}
    testing.expect(t, !state_valid(w), "r.Seats inside a nested struct is checked")
    w.rules.owners = {}
    w.rules.reach = 41
    testing.expect(t, !state_valid(w), "a range bound may name a package constant")
    w.rules.reach = 40
    w.rules.sway = -3
    testing.expect(t, state_valid(w))
    w.rules.sway = -4
    testing.expect(t, !state_valid(w), "a bound may name a negated package constant")
    w.rules.sway = 4
    testing.expect(t, !state_valid(w))
    w.rules.sway = 3
    testing.expect(t, state_valid(w))
    w.rules.kinds[1] = transmute(Kind)u8(3)
    testing.expect(t, !state_valid(w), "enum elements of an array are checked")
    w.rules.kinds[1] = .Walker
    id, _ := r.pool_insert(&w.units, Unit{hp = 1, kind = .Flyer})
    testing.expect(t, state_valid(w))
    unit, _ := r.pool_get(&w.units, id)
    unit.hp = 0
    testing.expect(t, !state_valid(w), "a live pool value is range-checked")
    r.pool_remove(&w.units, id)
    testing.expect(t, state_valid(w), "a dead pool slot is not checked")
    w.units.count = 3
    testing.expect(t, !state_valid(w), "a pool count that disagrees with its live slots is refused")
    w.units.count = 0
    w.total = 1000
    testing.expect(t, !state_valid(w), "the World invariant joins the validator")
    w.total = 0
    testing.expect(t, hold(Control{move = {1, 0}}) == Control{move = {1, 0}})

    m := model()
    testing.expect(t, m.step != nil && m.action != nil && m.state_valid != nil && m.control_valid != nil)
    testing.expect(t, m.action_valid != nil && m.hold != nil)

    // Content identity: the same rules give the same value; any change differs.
    a := content(w)
    testing.expect(t, a == content(w))
    w.rules.reach = 39
    testing.expect(t, content(w) != a)
    w.rules.reach = 40
    w.rules.speed = 0.75
    testing.expect(t, content(w) != a)
    w.rules.speed = 0.5
    w.grid[0][0] = 3
    testing.expect(t, content(w) == a, "only the content fields enter the digest")
}
ODIN
"$ODIN" test "$rm_pkg" -collection:godot="$ROOT" -out:"$rm_root/boundary" >"$rm_root/boundary.log" 2>&1 \
    || { cat "$rm_root/boundary.log"; fail "the generated validators must accept and reject the boundary values"; }
rm -f "$rm_pkg/boundary_test.odin"
"$ODIN" check "$rm_pkg" -collection:godot="$ROOT" -no-entry-point -target:freestanding_wasm32 >"$rm_root/wasm.log" 2>&1 \
    || { cat "$rm_root/wasm.log"; fail "the generated model must type-check for wasm32"; }

# ---- 2. names the package writes itself ------------------------------------------
rm_keep="$rm_root/keep"
mkdir -p "$rm_keep"
sed -e 's/^package rm_game$/package rm_keep/' "$rm_pkg/game.odin" >"$rm_keep/game.odin"
cat >>"$rm_keep/game.odin" <<'ODIN'

hold :: proc(c: Control) -> Control {
    return {}
}

model :: proc() -> Model {
    m := model_callbacks()
    m.control_timing = .Latest_Observation
    return m
}
ODIN
"$SGEN" -replay-model "$rm_keep" -godot:"$ROOT" >"$rm_root/keep.log" 2>&1 \
    || { cat "$rm_root/keep.log"; fail "a package that writes hold and model must still generate"; }
rm_keep_gen="$rm_keep/replay_model.gen.odin"
grep -q 'Written in the package and kept: model, hold.' "$rm_keep_gen" || { cat "$rm_keep_gen"; fail "the header must name the kept procedures"; }
grep -q '^hold :: ' "$rm_keep_gen" && fail "a hold the package defines must not be generated"
grep -q '^model :: ' "$rm_keep_gen" && fail "a model the package defines must not be generated"
grep -q '^model_callbacks :: ' "$rm_keep_gen" || fail "model_callbacks is generated for a package that writes model"
grep -q '        hold = hold,' "$rm_keep_gen" || fail "the callback table names the package's own hold"
"$ODIN" check "$rm_keep" -collection:godot="$ROOT" -no-entry-point >"$rm_root/keep-check.log" 2>&1 \
    || { cat "$rm_root/keep-check.log"; fail "a package keeping hold and model must compile"; }

# ---- 3. determinism, -check and staleness ----------------------------------------
first="$(cat "$rm_gen")"
"$SGEN" -replay-model "$rm_pkg" -godot:"$ROOT" >/dev/null 2>&1 || fail "regeneration must succeed"
[[ "$(cat "$rm_gen")" == "$first" ]] || fail "generation must be deterministic"
"$SGEN" -replay-model -check "$rm_pkg" -godot:"$ROOT" >/dev/null 2>&1 || fail "-check must pass on a current file"
seed_of() { grep -o 'schema.digest(bytes\[:at\], 0x[0-9a-f]*)' "$1"; }
seed1="$(seed_of "$rm_gen")"
[[ -n "$seed1" ]] || fail "content identity must digest with a derived seed"
cp "$rm_pkg/game.odin" "$rm_pkg/game.odin.bak"
rm_replace "$rm_pkg/game.odin" '    speed:  f32 `replay:"range=0.5:4"`,' $'    speed:  f32 `replay:"range=0.5:5"`,\n    spare:  u8,'
out="$("$SGEN" -replay-model -check "$rm_pkg" -godot:"$ROOT" 2>&1)" && fail "-check must fail once the declarations change"
echo "$out" | has "replay_model.gen.odin is stale" || fail "-check must name the stale file: $out"
"$SGEN" -replay-model "$rm_pkg" -godot:"$ROOT" >/dev/null 2>&1 || fail "regeneration after an edit must succeed"
grep -qF 'value.rules.speed <= 5' "$rm_gen" || fail "a changed range must reach the regenerated validator"
seed2="$(seed_of "$rm_gen")"
[[ "$seed1" != "$seed2" ]] || fail "the content seed must change with the content layout ($seed1)"
mv "$rm_pkg/game.odin.bak" "$rm_pkg/game.odin"
"$SGEN" -replay-model "$rm_pkg" -godot:"$ROOT" >/dev/null 2>&1 || fail "regeneration after restoring the declarations must succeed"
[[ "$(cat "$rm_gen")" == "$first" ]] || fail "restoring the declarations must restore the generated file"
rm_other="$rm_root/other"
mkdir -p "$rm_other"
sed -e 's/^package rm_game$/package rm_other/' "$rm_pkg/game.odin" >"$rm_other/game.odin"
"$SGEN" -replay-model "$rm_other" -godot:"$ROOT" >/dev/null 2>&1 || fail "a second game must generate"
[[ "$(seed_of "$rm_other/replay_model.gen.odin")" != "$seed1" ]] || fail "the content seed must differ between games"

# ---- 4. the module build -----------------------------------------------------------
rm_proj="$rm_root/project"
mkdir -p "$rm_proj/scripts" "$rm_proj/shared"
cp -R "$rm_pkg" "$rm_proj/shared/game"
rm -f "$rm_proj/shared/game/replay_model.gen.odin"
cat >"$rm_proj/scripts/board.odin" <<'ODIN'
//gd:extends Node
//gd:class RmBoard
package scripts

import gd "godot:godot"
import game "../shared/game"

RmBoard :: struct {
    owner: gd.Node,
    model: game.Model,
    last:  game.Net_Event,
}

rm_board_ready :: proc(self: ^RmBoard) {
    self.model = game.model()
}
ODIN
"$SGEN" "$rm_proj/scripts" -godot:"$ROOT" -project:"$rm_proj" >"$rm_root/module.log" 2>&1 \
    || { cat "$rm_root/module.log"; fail "a module importing a model package must build"; }
[[ -f "$rm_proj/shared/game/replay_model.gen.odin" ]] || fail "the module build must write the imported model package's file"
cmp -s "$rm_proj/shared/game/replay_model.gen.odin" "$rm_gen" || fail "the module build and -replay-model must write the same file"
"$ODIN" check "$rm_proj/scripts" -collection:godot="$ROOT" -no-entry-point >"$rm_root/module-check.log" 2>&1 \
    || { cat "$rm_root/module-check.log"; fail "a script naming game.Model and game.Net_Event must compile"; }
cp "$rm_proj/shared/game/game.odin" "$rm_proj/shared/game/game.odin.bak"
rm_replace "$rm_proj/shared/game/game.odin" $'//gd:replay_model\n' ''
"$SGEN" "$rm_proj/scripts" -godot:"$ROOT" -project:"$rm_proj" >"$rm_root/module2.log" 2>&1
[[ -f "$rm_proj/shared/game/replay_model.gen.odin" ]] && fail "removing the marker must remove the generated file"
grep -q 'removed .*replay_model.gen.odin' "$rm_root/module2.log" || fail "the removal must be reported"
mv "$rm_proj/shared/game/game.odin.bak" "$rm_proj/shared/game/game.odin"

# ---- 5. refused forms ---------------------------------------------------------------
# rm_refuse NAME WANT — generate the package in $rm_bad (its game.odin written by the
# caller) and require a failure whose output names game.odin and contains WANT.
rm_bad="$rm_root/bad"
rm_refuse() {
    local out
    out="$("$SGEN" -replay-model "$rm_bad" -godot:"$ROOT" 2>&1)" && fail "$1 must fail generation"
    echo "$out" | has -F "$2" || fail "$1 must say: $2 (got: $out)"
    echo "$out" | has -E "game\.odin:[0-9]+:" || fail "$1 must name the file and line (got: $out)"
    [[ -f "$rm_bad/replay_model.gen.odin" ]] && fail "$1 must leave no generated file"
    return 0
}
# rm_bad_model FIELD_LINE [EXTRA] — a model whose World carries FIELD_LINE.
rm_bad_model() {
    rm -rf "$rm_bad"
    mkdir -p "$rm_bad"
    {
        printf '//gd:replay_model\npackage rm_bad\n\nimport r "godot:replay"\n\nSEATS :: 2\n\n'
        printf 'Mode :: enum u8 {\n    A,\n    B,\n}\n\nPlain :: enum {\n    A,\n}\n\n'
        printf 'Inner :: struct {\n    x: u8 `replay:"content"`,\n}\n\n'
        printf 'World :: struct {\n%s\n}\n\n' "$1"
        printf 'Control :: struct {\n    move: i8,\n}\n\nAction :: struct {\n    go: bool,\n}\n\nEvent :: struct {\n    seat: r.Seat,\n}\n\n'
        printf 'step :: proc(w: ^World, c: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {}\n'
        printf '%s\n' "${2:-}"
    } >"$rm_bad/game.odin"
}
rm_bad_model '    hp: u8 `replay:"rnage=0:9"`,'
rm_refuse "an unknown replay option" 'unknown replay tag option "rnage=0:9"'
rm_bad_model '    alive: bool `replay:"range=0:1"`,'
rm_refuse "range on a bool" '`range=` applies to integer and float fields'
rm_bad_model '    mode: Mode `replay:"range=0:1"`,'
rm_refuse "range on an enum" 'not to an enum'
rm_bad_model '    inner: Inner `replay:"range=0:1"`,'
rm_refuse "range on a struct" 'not to a struct'
rm_bad_model '    hp: u8 `replay:"range=0:300"`,'
rm_refuse "a range above the type's maximum" 'is outside the limits of u8 (0 to 255)'
rm_bad_model '    hp: i8 `replay:"range=-200:1"`,'
rm_refuse "a range below the type's minimum" 'is outside the limits of i8 (-128 to 127)'
rm_bad_model '    hp: u8 `replay:"range=9:1"`,'
rm_refuse "a reversed range" 'has its minimum above its maximum'
rm_bad_model '    hp: u8 `replay:"range=0:MISSING"`,'
rm_refuse "a range naming no constant" 'bounds are numbers or the names of package constants'
rm_bad_model '    hp: u8 `replay:"range=-MISSING:0"`,'
rm_refuse "a negated bound naming no constant" 'optionally negated as in `-MAX_SPEED`'
rm_bad_model '    hp: u8 `replay:"range=-LOW:0"`,' $'LOW :: 5'
rm_refuse "a negated constant below an unsigned type's minimum" 'is outside the limits of u8 (0 to 255)'
rm_bad_model '    hp: u8 `replay:"range=0:2.5"`,'
rm_refuse "a fractional bound on an integer" 'needs two integers'
rm_bad_model '    hp: u8 `replay:"range=09"`,'
rm_refuse "a range without a colon" '`range=` wants min:max'
rm_bad_model '    extra: union {i32, f32},'
rm_refuse "a union field without unchecked" "a union's active variant has no range rules"
rm_bad_model '    next: ^u8,'
rm_refuse "a pointer field without unchecked" 'a pointer refers to memory outside the value'
rm_bad_model '    list: []u8,'
rm_refuse "a slice field" 'a slice refers to memory outside the value'
rm_bad_model '    inner: Inner,'
rm_refuse "content on a nested field" 'belongs on a field of World'
rm_bad_model '    plain: Plain `replay:"content"`,'
rm_refuse "content on an enum without a backing type" 'give Plain an explicit backing type'
rm_bad_model '    hp: u8 `replay:"range=0:9,unchecked"`,'
rm_refuse "range with unchecked" 'contradict each other'
rm_bad_model '    hp: u8 `replay:"authority,range=1:9"`,'
rm_refuse "range on an authority field" 'a client holds its own value there'
rm_bad_model '    hp: u8,' $'world_invariant :: proc(w: World, extra: int) -> bool {\n    return true\n}'
rm_refuse "a world_invariant with two parameters" 'world_invariant must be a procedure taking one World and returning bool'
rm_bad_model '    hp: u8,' $'action_invariant :: proc(w: World) -> bool {\n    return true\n}'
rm_refuse "an action_invariant taking a World" 'action_invariant must be a procedure taking one Action and returning bool'
rm_bad_model '    hp: u8,' $'control_invariant :: proc(e: Event) -> bool {\n    return true\n}'
rm_refuse "a control_invariant taking an Event" 'control_invariant must be a procedure taking one Control and returning bool'
rm_bad_model '    hp: u8,' $'world_invariant :: proc(w: World) -> int {\n    return 1\n}'
rm_refuse "a world_invariant returning int" 'world_invariant must be a procedure taking one World and returning bool'
rm_bad_model '    hp: u8,' $'world_invariant :: 3'
rm_refuse "a world_invariant that is a constant" 'world_invariant must be a procedure taking one World and returning bool'
rm_bad_model '    hp: u8,' $'world_invariant :: proc(w: World) -> bool {\n    return true\n}\n\nstate_valid :: proc(w: World) -> bool {\n    return true\n}'
rm_refuse "a world_invariant the package's own validator ignores" 'the package writes state_valid itself'
rm_bad_model '    hp: u8 `replay:"range=0:9"`,' $'state_valid :: proc(w: World) -> bool {\n    return true\n}'
rm_refuse "a range the package's own validator ignores" 'which ignores the tag'
rm_bad_model '    owner: r.Seat,' $'r :: 3'
rm_refuse "a package name the generated imports need" 'the name the generated file imports a Replay package under'
rm_bad_model '    hp: u8,'
rm_replace "$rm_bad/game.odin" 'World :: struct {' 'Planet :: struct {'
rm_refuse "a model without World" 'declares no World'
rm_bad_model '    hp: u8,'
rm_replace "$rm_bad/game.odin" 'step :: proc' 'stride :: proc'
rm_refuse "a model without step" 'declares neither step nor step_view'
rm_bad_model '    hp: u8,'
rm_replace "$rm_bad/game.odin" $'//gd:replay_model\n' $'//gd:replay_model\n//gd:replay_model\n'
rm_refuse "a duplicated marker" 'appears twice'
rm_bad_model '    hp: u8,'
rm_replace "$rm_bad/game.odin" $'//gd:replay_model\n' ''
printf '\n//gd:replay_model\n' >>"$rm_bad/game.odin"
rm_refuse "a marker after the package clause" 'must come before the package declaration'
out="$("$SGEN" -replay-model "$rm_bad" -godot:"$ROOT" 2>&1)" && fail "a package without the marker is not a model"
echo "$out" | has "has no //gd:replay_model marker" || fail "-replay-model on an unmarked package must say so: $out"

# ---- 6. checked-in model files are current ---------------------------------------------
rm_stale=0
rm_count=0
while IFS= read -r marked; do
    dir="$(dirname "$marked")"
    rm_count=$((rm_count + 1))
    if ! "$SGEN" -replay-model -check "$dir" -godot:"$ROOT" >>"$rm_root/repo.log" 2>&1; then
        rm_stale=1
    fi
done < <(cd "$ROOT" && grep -rlx --include='*.odin' '//gd:replay_model' build/template examples tests 2>/dev/null | grep -v '^tests/scriptgen/' | sed "s#^#$ROOT/#" | sort)
[[ "$rm_count" -gt 0 ]] || fail "the repository's Replay model packages must be found"
[[ "$rm_stale" == 0 ]] || { cat "$rm_root/repo.log"; fail "a checked-in replay_model.gen.odin is stale; regenerate it with scriptgen -replay-model"; }
echo "  ok  Replay model generation ($rm_count repository model packages current)"
