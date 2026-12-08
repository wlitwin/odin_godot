#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Golden test for scriptgen's NESTED replicated/tagged-field discovery
# (nested-replicate-fields). Drives the real scriptgen binary — no Godot — over
# three fixtures and asserts the generated output / diagnostics:
#
#   1. SAME-PACKAGE nesting: a `using`/plain sub-struct in a sibling file — the
#      descriptor must carry each nested replicate field via a COMPOSED offset
#      (offset_of(E, m) + offset_of(type_of(E{}.m), x)), depth-first.
#   2. IMPORTED bundle: `using cs: bundle.State` from a godot:kit/* package
#      resolved via -godot:<root> — its replicate fields (and a deeper plain
#      struct inside the bundle) must appear.
#   3. PLAIN embed surfaces export/onready/signal under namespaced `<field>_<leaf>`
#      names — the typed signal emit helper is generated under that name.
#   4. LOUD guardrail: a non-POD field inside a nested struct is a hard error,
#      naming the offending path, never silently dropped.
#   5. GENERIC structs (`Machine($S)`) resolve — the base is found and params are
#      substituted, so `cur: S` and recursion into a param-typed field both work.
#   6. REAL kit bundles (`using cd: kcombat.Cooldowns(3)`, `kitems.Inventory(8)`) —
#      imported generic bundles resolve and their replicated fields are discovered.
#
# Prints SCRIPTGEN_OK on success. Run inside the Nix dev shell, e.g.:
#   nix develop --command bash -c 'bash tests/scriptgen/run.sh'
# ----------------------------------------------------------------------------
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
ODIN="${ODIN:-odin}"

# Reuse a pre-built scriptgen (run_all sets SGEN_BIN) or build one.
SGEN="${SGEN_BIN:-}"
if [[ -z "$SGEN" || ! -x "$SGEN" ]]; then
	tmpsg="$(mktemp -d)"
	SGEN="$tmpsg/scriptgen"
	if ! "$ODIN" build "$ROOT/scriptgen" -collection:godot="$ROOT" -out:"$SGEN" -debug >/dev/null 2>&1; then
		echo "scriptgen: build failed"
		exit 1
	fi
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $1"; exit 1; }

# has GREP_ARGS... — `grep -q GREP_ARGS...` for the end of a pipeline. It reads
# all of its input before matching. A plain `grep -q` stops at its first match,
# and a writer that is still writing to the pipe then dies of SIGPIPE, which
# under pipefail fails the whole pipeline although the text matched. (Sending
# grep's output to /dev/null does not help: GNU grep then also stops early.)
has() {
	local input
	input="$(cat)"
	grep -q "$@" <<<"$input"
}

# ---- fixture 1: same-package `using` + plain, deep --------------------------
sp="$work/samepkg"
mkdir -p "$sp"
cat >"$sp/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class Thing
package sp
import gd "godot:godot"
import knet "godot:kit/net"

Move :: struct { x, y: f32 `gd:"replicate,interp"` }
Deep :: struct { inner: Move, flag: u8 `gd:"replicate"` }

Thing :: struct {
	owner:   gd.Node,
	net_id:  knet.Net_Id,
	hp:      i32 `gd:"replicate"`,
	using m: Move,   // promoted
	d:       Deep,   // plain, one level deeper
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
thing_bump :: proc(self: ^Thing, n: i32) -> bool { self.hp += n; return true }
ODIN

if ! "$SGEN" "$sp" -godot:"$ROOT" >/dev/null 2>&1; then fail "same-package fixture errored"; fi
gen="$sp/odin_godot_scripts.gen.odin"
grep -q "offset_of(Thing, m) + offset_of(type_of(Thing{}.m), x)" "$gen" || fail "missing composed offset for using-nested m.x"
grep -q "offset_of(Thing, d) + offset_of(type_of(Thing{}.d), inner) + offset_of(type_of(Thing{}.d.inner), x)" "$gen" || fail "missing deep composed offset for d.inner.x"
grep -q "size_of(type_of(Thing{}.hp))" "$gen" || fail "top-level hp missing"

# ---- fixture 2: imported bundle (Phase 2) ----------------------------------
coll="$work/coll"                       # a throwaway godot: collection root
mkdir -p "$coll/kit/testbundle" "$coll/godot"
cp "$ROOT/godot/class_table.gen.json" "$coll/godot/" # every collection carries the class table
cat >"$coll/kit/testbundle/bundle.odin" <<'ODIN'
package kit_testbundle
Effect :: struct { kind: u8 `gd:"replicate"`, power: i16 `gd:"replicate"` }
State  :: struct {
	hp:  i32    `gd:"replicate"`,
	fx:  Effect,                 // plain nested WITHIN the bundle
	max: i32    `gd:"export"`,   // reached via the consumer's `using` -> runtime registers
}
ODIN
ip="$work/imp"
mkdir -p "$ip"
cat >"$ip/hero.odin" <<'ODIN'
//gd:extends Node
//gd:class Hero
package imp
import gd "godot:godot"
import knet "godot:kit/net"
import bundle "godot:kit/testbundle"

Hero :: struct {
	owner:    gd.Node,
	net_id:   knet.Net_Id,
	tint:     u8 `gd:"replicate"`,
	using cs: bundle.State,
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
hero_hit :: proc(self: ^Hero, n: i32) -> bool { self.hp -= n; return true }
ODIN

if ! "$SGEN" "$ip" -godot:"$coll" >/dev/null 2>&1; then fail "imported-bundle fixture errored (using-reached export must not error)"; fi
igen="$ip/odin_godot_scripts.gen.odin"
grep -q "offset_of(Hero, cs) + offset_of(type_of(Hero{}.cs), hp)" "$igen" || fail "imported bundle replicate field cs.hp not discovered"
grep -q "offset_of(type_of(Hero{}.cs.fx), kind)" "$igen" || fail "deep field inside imported bundle (cs.fx.kind) not discovered"

# ---- fixture 3: plain embed surfaces export/onready/signal (namespaced) -----
comp="$work/comp"
mkdir -p "$comp"
cat >"$comp/fighter.odin" <<'ODIN'
//gd:extends Node
//gd:class Fighter
package comp
import gd "godot:godot"
import knet "godot:kit/net"

Aim :: struct {
	sensitivity: f32          `gd:"export"`,
	reticle:     gd.Node2d    `gd:"onready=UI/Reticle"`,
	fired:       gd.Signal1(i64) `gd:"args=dir"`,
}
Fighter :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
	aim:    Aim,   // PLAIN embed -> aim_sensitivity / aim_reticle / aim_fired
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
fighter_hit :: proc(self: ^Fighter, n: i32) -> bool { self.hp -= n; return true }
ODIN
if ! "$SGEN" "$comp" -godot:"$ROOT" >/dev/null 2>&1; then fail "plain embed with export/onready/signal must NOT error"; fi
# The signal's typed emit helper is generated under the namespaced name the runtime registers.
grep -q "fighter_emit_aim_fired" "$comp/odin_godot_scripts.gen.odin" || fail "namespaced signal emit helper fighter_emit_aim_fired not generated"

# ---- fixture 4: loud guardrail — a non-POD field inside a nested struct ------
bad="$work/bad"
mkdir -p "$bad"
cat >"$bad/nope.odin" <<'ODIN'
//gd:extends Node
//gd:class Nope
package bad
import gd "godot:godot"
import knet "godot:kit/net"

Inner :: struct { label: string `gd:"replicate"` }   // a string can't ride the wire
Nope :: struct {
	owner:   gd.Node,
	net_id:  knet.Net_Id,
	hp:      i32 `gd:"replicate"`,
	using i: Inner,
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
nope_bump :: proc(self: ^Nope, n: i32) -> bool { self.hp += n; return true }
ODIN

out="$("$SGEN" "$bad" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "non-POD field in a nested struct must fail the build"
echo "$out" | has "Nope.i.label" || fail "error must name the offending nested path Nope.i.label"

# ---- fixture 5: generic structs resolve, with param substitution ------------
gen="$work/gen"
mkdir -p "$gen"
cat >"$gen/g.odin" <<'ODIN'
//gd:extends Node
//gd:class G
package gen
import gd "godot:godot"
import knet "godot:kit/net"

Edge    :: struct($T: typeid) { seen: T }               // nested generic, untagged
Payload :: struct { hp: i32 `gd:"replicate"` }
Machine :: struct($S: typeid) {
	cur:    S `gd:"replicate"`,   // param-typed tagged field -> resolved via type_of
	shadow: Edge(S),              // nested generic -> no-op
}
Holder  :: struct($T: typeid) { tag: u8 `gd:"replicate"`, item: T } // item: T -> recurse into ARG
Gun_State :: enum u8 { Ready, Reload }
G :: struct {
	owner:   gd.Node,
	net_id:  knet.Net_Id,
	using m: Machine(Gun_State),  // m.cur : Gun_State
	hold:    Holder(Payload),     // hold.tag + hold.item.hp (substitution T=Payload)
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
g_bump :: proc(self: ^G, n: i32) -> bool { self.hold.tag += u8(n); return true }
ODIN
if ! "$SGEN" "$gen" -godot:"$ROOT" >/dev/null 2>&1; then fail "generic instantiation must resolve, not error"; fi
ggen="$gen/odin_godot_scripts.gen.odin"
grep -q "offset_of(G, m) + offset_of(type_of(G{}.m), cur)" "$ggen" || fail "generic using field m.cur not resolved"
grep -q "offset_of(type_of(G{}.hold.item), hp)" "$ggen" || fail "substitution into a param-typed field (hold.item.hp) failed"

# ---- fixture 6: REAL kit bundles (imported generic) embed + replicate --------
kit="$work/kitb"
mkdir -p "$kit"
cat >"$kit/hero.odin" <<'ODIN'
//gd:extends Node
//gd:class HeroB
package kitb
import gd "godot:godot"
import knet "godot:kit/net"
import kcombat "godot:kit/combat"
import kitems "godot:kit/items"

Base_Count :: 3
Slot_Count :: (Base_Count + 2) * 2 - 2
HeroB :: struct {
	owner:    gd.Node,
	net_id:   knet.Net_Id,
	hp:       u8 `gd:"replicate"`,     // game-owned, stays flat
	using cd:  kcombat.Cooldowns(3),   // cds:[3]u16 replicate (imported generic bundle)
	using bag: kitems.Inventory(Slot_Count), // slots:[8]Slot replicate (imported generic bundle)
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
herob_fire :: proc(self: ^HeroB, slot: i32) -> bool { return kcombat.cd_try(&self.cd, int(slot), {cooldown = 10}) }
ODIN
if ! "$SGEN" "$kit" -godot:"$ROOT" >/dev/null 2>&1; then fail "embedding real kit bundles (Cooldowns/Inventory) must resolve"; fi
kgen="$kit/odin_godot_scripts.gen.odin"
grep -q "offset_of(HeroB, cd) + offset_of(type_of(HeroB{}.cd), cds)" "$kgen" || fail "kcombat.Cooldowns(3) cds not discovered"
grep -q "offset_of(HeroB, bag) + offset_of(type_of(HeroB{}.bag), slots)" "$kgen" || fail "kitems.Inventory(8) slots not discovered"

# ---- fixture 7: VERB composition — same-package block, owner threading -------
# A @(gd_command) whose receiver is an EMBEDDED sub-struct is hoisted onto the entity: the
# decode thunk routes into &self.<field>, a pointer 2nd param (the wielder) is filled with
# `self`, and two instances of the same block get path-prefixed, non-colliding names.
vc="$work/composed"
mkdir -p "$vc"
cat >"$vc/runner.odin" <<'ODIN'
//gd:extends Node
//gd:class Runner
package composed
import gd "godot:godot"
import knet "godot:kit/net"

Gun :: struct { ammo: u16 `gd:"replicate"` }
// predicted, OWNER-THREADED (reads its wielder): the ^Runner 2nd param is not a wire arg.
@(gd_command = knet.ACTION_OWNER_PREDICTED)
gun_fire :: proc(g: ^Gun, owner: ^Runner, dx: i32) -> bool { if owner.hp == 0 {return false}; g.ammo -= 1; return true }
// plain (non-predicted), no owner, no args.
@(gd_command)
gun_reload :: proc(g: ^Gun) -> bool { g.ammo = 8; return true }

Runner :: struct {
	owner:     gd.Node,
	net_id:    knet.Net_Id,
	hp:        u8 `gd:"replicate"`,
	primary:   Gun,   // -> primary_fire / primary_reload
	secondary: Gun,   // -> secondary_fire / secondary_reload
}
ODIN
if ! "$SGEN" "$vc" -godot:"$ROOT" >/dev/null 2>&1; then fail "verb-composition (same-package) must resolve, not error"; fi
vgen="$vc/odin_godot_scripts.gen.odin"
grep -q "RUNNER_CMD_PRIMARY_FIRE :: knet.Cmd_Id" "$vgen" || fail "composed command index const RUNNER_CMD_PRIMARY_FIRE missing"
grep -q "RUNNER_CMD_SECONDARY_FIRE :: knet.Cmd_Id" "$vgen" || fail "second instance must get its own path-prefixed index (SECONDARY_FIRE)"
grep -q "RUNNER_CMD_PRIMARY_RELOAD :: knet.Cmd_Id" "$vgen" || fail "plain composed command RUNNER_CMD_PRIMARY_RELOAD missing"
grep -q "return gun_fire(&self.primary, self, _a0)" "$vgen" || fail "decode thunk must route into &self.primary and pass self (owner)"
grep -q "return gun_reload(&self.secondary)" "$vgen" || fail "plain composed thunk must route into &self.secondary with no owner/args"
grep -q "runner_secondary_fire_cmd :: proc" "$vgen" || fail "issue wrapper must be named per-entity (runner_secondary_fire_cmd)"
grep -q 'RUNNER_POLICY_PRIMARY_FIRE :: knet.ACTION_OWNER_PREDICTED' "$vgen" || fail "composed predicted policy not carried"
grep -q 'action = {name = "primary_fire", id = RUNNER_CMD_PRIMARY_FIRE, model = .Immediate, policy = RUNNER_POLICY_PRIMARY_FIRE' "$vgen" || fail "composed predicted descriptor (and stable wire id) not carried"
grep -q 'RUNNER_POLICY_PRIMARY_RELOAD :: knet.ACTION_OWNER' "$vgen" || fail "plain composed command must get the owner/non-predicted policy"
grep -q "offset_of(Runner, primary) + offset_of(type_of(Runner{}.primary), ammo)" "$vgen" || fail "the block's replicated state must compose upward beside its verbs"

# ---- fixture 8: VERB composition — IMPORTED block (qualifier + import) --------
# A block imported from a godot: package: the generated file must IMPORT that package and
# qualify the routed proc (play.gun_fire). Owner is the poly `^$E` (a library block that
# can't name the entity) — scriptgen still fills it with `self`.
mkdir -p "$coll/play"
cat >"$coll/play/gun.odin" <<'ODIN'
package play
Gun :: struct { ammo: u16 `gd:"replicate"` }
@(gd_command = knet.ACTION_OWNER_PREDICTED)
gun_fire :: proc(g: ^Gun, owner: ^$E, dx: i32) -> bool { g.ammo -= 1; return true }
ODIN
ic="$work/impcmd"
mkdir -p "$ic"
cat >"$ic/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class Mob
package impcmd
import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

Mob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     u8 `gd:"replicate"`,
	gun:    play.Gun,
}
ODIN
if ! "$SGEN" "$ic" -godot:"$coll" >/dev/null 2>&1; then fail "verb-composition (imported block) must resolve, not error"; fi
icgen="$ic/odin_godot_scripts.gen.odin"
grep -q 'import play "godot:play"' "$icgen" || fail "imported block's package must be imported into the generated file"
grep -q "return play.gun_fire(&self.gun, self, _a0)" "$icgen" || fail "imported composed thunk must qualify (play.) and route + thread owner"
grep -q "MOB_CMD_GUN_FIRE :: knet.Cmd_Id" "$icgen" || fail "imported composed command index MOB_CMD_GUN_FIRE missing"

# ---- fixture 9: the REAL play.Gun library block composes into a consumer ------
# Embeds godot:play's Gun (state + the gun_fire verb) and asserts the whole block drops in: its
# @(gd_command) verb hoists onto the entity (imported + qualified, NO owner param), its Gun_Def
# knob-blob and its plain Gun_Mode mode field both compose into the descriptor.
pg="$work/playgun"
mkdir -p "$pg"
cat >"$pg/turret.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Turret
package playgun
import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

Turret :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	hp:     u8 `gd:"replicate"`,
	weapon: play.Gun,   // the real library block: mag/reload/jam state + the gun_fire verb drop in
}
ODIN
if ! "$SGEN" "$pg" -godot:"$ROOT" >/dev/null 2>&1; then fail "the real play.Gun block must compose into a consumer, not error"; fi
tgen="$pg/odin_godot_scripts.gen.odin"
grep -q 'import play "godot:play"' "$tgen" || fail "play.Gun consumer must import godot:play"
grep -q "return play.gun_fire(&self.weapon, _a0, _a1, _a2, _a3)" "$tgen" || fail "play.gun_fire must route into &self.weapon (imported, qualified, no owner) with aim + the owner-carried origin (dx, dy, ox, oy)"
grep -q "turret_weapon_fire_cmd :: proc(b: ^kboot.Boot, self: ^Turret, dx: f32, dy: f32, ox: f32, oy: f32)" "$tgen" || fail "the issue wrapper must carry the pull's origin after its aim (dx, dy, ox, oy)"
grep -q "TURRET_CMD_WEAPON_FIRE :: knet.Cmd_Id" "$tgen" || fail "play.Gun's verb must hoist as TURRET_CMD_WEAPON_FIRE"
grep -q "size_of(type_of(Turret{}.weapon.def))" "$tgen" || fail "the Gun_Def knob-blob must replicate through the embed"
grep -q "offset_of(type_of(Turret{}.weapon), mode)" "$tgen" || fail "the Gun_Mode mode field must compose through the block"

# ---- fixture 10: METHOD composition — a block's @(gd_method)/@(gd_rpc) hoist ------
# The engine-facing dual of verb composition: a @(gd_method) (owner-threaded, with a return) and a
# @(gd_rpc) whose receiver is an embedded sub-struct register on the ENTITY's method table under a
# path-prefixed name, the trampoline routed into &self.<field>.
mc="$work/methodcomp"
mkdir -p "$mc"
cat >"$mc/robot.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Robot
package methodcomp
import gd "godot:godot"
import knet "godot:kit/net"

Gear :: struct { charge: i32 `gd:"replicate"` }
// owner-threaded @(gd_method) with a return (the ^Robot 2nd param is not a Variant arg).
@(gd_method)
gear_level :: proc(g: ^Gear, owner: ^Robot, bonus: i32) -> i64 { return i64(g.charge + bonus) }
// @(gd_rpc) (implies method), no owner, no args.
@(gd_rpc)
gear_ping :: proc(g: ^Gear) {}

Robot :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	hp:     u8 `gd:"replicate"`,
	gear:   Gear,   // -> gear_level (method) + gear_ping (method + rpc) hoist onto Robot
}
ODIN
if ! "$SGEN" "$mc" -godot:"$ROOT" >/dev/null 2>&1; then fail "method-composition must resolve, not error"; fi
mgen="$mc/odin_godot_scripts.gen.odin"
grep -q '{name = "gear_level", trampoline = _robot_m_gear_level' "$mgen" || fail "composed method must register under the path-prefixed name gear_level"
grep -q "gear_level(&self.gear, self, i32(_a0))" "$mgen" || fail "method trampoline must route into &self.gear, thread the owner (self), and pass the arg"
grep -q '{name = "gear_ping", trampoline = _robot_m_gear_ping' "$mgen" || fail "@(gd_rpc) implies a composed method (gear_ping) too"
grep -q "gear_ping(&self.gear)" "$mgen" || fail "no-owner composed method must route into &self.gear with no self/args"
grep -q '{method = "gear_ping"' "$mgen" || fail "the composed @(gd_rpc) must register its RPC under the namespaced method name"

# ---- fixture 11: play.Ability — two cooldown-cast blocks on one entity ---------
# A second real library block (cooldown-gated cast): two instances prove the composed cast verbs
# get distinct path-prefixed names and the cooldown state composes through each embed.
ab="$work/abilcomp"
mkdir -p "$ab"
cat >"$ab/caster.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Caster
package abilcomp
import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

Caster :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	hp:     u8 `gd:"replicate"`,
	lob:    play.Ability,   // -> caster_lob_cast
	cone:   play.Ability,   // -> caster_cone_cast (distinct)
}
ODIN
if ! "$SGEN" "$ab" -godot:"$ROOT" >/dev/null 2>&1; then fail "play.Ability must compose into a consumer, not error"; fi
agen="$ab/odin_godot_scripts.gen.odin"
grep -q "CASTER_CMD_LOB_CAST :: knet.Cmd_Id" "$agen" || fail "first ability's cast must hoist as CASTER_CMD_LOB_CAST"
grep -q "CASTER_CMD_CONE_CAST :: knet.Cmd_Id" "$agen" || fail "second ability instance must get its own path-prefixed cast (CONE_CAST)"
grep -q "return play.ability_cast(&self.lob, _a0, _a1, _a2, _a3)" "$agen" || fail "cast thunk must route into &self.lob (imported, qualified, no owner) with aim + the owner-carried origin (dx, dy, ox, oy)"
grep -q "caster_lob_cast_cmd :: proc(b: ^kboot.Boot, self: ^Caster, dx: f32, dy: f32, ox: f32, oy: f32)" "$agen" || fail "the cast's issue wrapper must carry the origin after its aim (dx, dy, ox, oy)"
# The knob is FLAT since play went canonical-shelf: play.Ability_Def is gone
# (the def table is kcombat's; a string name can never ride a replicated
# blob), and the block replicates a bare cooldown beside its countdown.
grep -q "offset_of(type_of(Caster{}.lob), cooldown)" "$agen" || fail "the flat cooldown knob must replicate through the embed"
grep -q "offset_of(type_of(Caster{}.lob), cd)" "$agen" || fail "the cooldown cd must compose through the block"

# ---- fixture 12: play.Channel — owner-streamed block state + a composed claim ----
# The third authority model through an embed: the block's `gd:"owner"` fields must carry
# the .Owner_Stream flag through composition, and its plain claim command must hoist.
ch="$work/chancomp"
mkdir -p "$ch"
cat >"$ch/hero.odin" <<'ODIN'
//gd:extends Node2D
//gd:class HeroC
package chancomp
import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

HeroC :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	hp:     u8 `gd:"replicate"`,
	rev:    play.Channel,   // -> heroc_rev_claim; target/pct owner-streamed through the embed
}
ODIN
if ! "$SGEN" "$ch" -godot:"$ROOT" >/dev/null 2>&1; then fail "play.Channel must compose into a consumer, not error"; fi
cgen="$ch/odin_godot_scripts.gen.odin"
grep -q 'offset_of(type_of(HeroC{}.rev), target).*flags = {.Owner_Stream}' "$cgen" || fail "the channel's owner flag must carry through the embed (rev.target)"
grep -q 'offset_of(type_of(HeroC{}.rev), pct).*flags = {.Owner_Stream}' "$cgen" || fail "rev.pct must be owner-streamed through the embed"
grep -q "HERO_C_CMD_REV_CLAIM :: knet.Cmd_Id" "$cgen" || fail "the channel's claim must hoist as HERO_C_CMD_REV_CLAIM"
grep -q "return play.channel_claim(&self.rev, _a0)" "$cgen" || fail "claim thunk must route into &self.rev with the wire target"
grep -q 'HERO_C_POLICY_REV_CLAIM :: knet.ACTION_OWNER' "$cgen" || fail "the claim must use the plain owner policy (no prediction)"

# ---- fixture 13: play.Health — a VERB-FREE block composes state only ----------
# Health ships no @(gd_command) (damage is host-internal, not client intent): its hp/max must
# compose into the descriptor, its Edge scratch must stay off the wire, and NO command artifacts
# may appear for it.
hl="$work/healthcomp"
mkdir -p "$hl"
cat >"$hl/pawn.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Pawn
package healthcomp
import gd "godot:godot"
import knet "godot:kit/net"
import play "godot:play"

Pawn :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	health: play.Health,   // verb-free: state + edge only
}
ODIN
if ! "$SGEN" "$hl" -godot:"$ROOT" >/dev/null 2>&1; then fail "play.Health must compose into a consumer, not error"; fi
hgen="$hl/odin_godot_scripts.gen.odin"
grep -q "offset_of(type_of(Pawn{}.health), hp)" "$hgen" || fail "health.hp must compose into the descriptor"
grep -q "offset_of(type_of(Pawn{}.health), max)" "$hgen" || fail "health.max must compose into the descriptor"
grep -q "offset_of(type_of(Pawn{}.health), seen)" "$hgen" && fail "the Edge scratch must stay OFF the wire"
grep -q "_CMD_" "$hgen" && fail "a verb-free block must hoist NO commands"

# ---- fixture 14: THE METHOD TRAP is a build error -------------------------------
# An attributed proc receiving a DIFFERENT script struct, written in a class's
# HOME file, used to bind to nothing SILENTLY (dead shop-card clicks for a day).
# scriptgen must now refuse the build and say where to move it.
mt="$work/methodtrap"
mkdir -p "$mt"
cat >"$mt/game.odin" <<'ODIN'
//gd:extends Node
//gd:class Game
package methodtrap
import gd "godot:godot"

Game :: struct {
	owner: gd.Node,
}
ODIN
cat >"$mt/panel.odin" <<'ODIN'
//gd:extends Control
//gd:class Panel
package methodtrap
import gd "godot:godot"

Panel :: struct {
	owner: gd.Control,
}

@(gd_method)
game_on_click :: proc(self: ^Game) {} // ^Game method in Panel's home = the trap
ODIN
if "$SGEN" "$mt" -godot:"$ROOT" >"$mt/out.log" 2>&1; then fail "a ^Game @(gd_method) in Panel's home file must FAIL the build"; fi
grep -q "binds to NOTHING" "$mt/out.log" || fail "the method-trap error must name the fix (move to a non-script helper file)"

# ---- fixture 15: HOST MIGRATION hooks -> kboot.boot_migration's table ---------
# The four seams pair on the shell by exact name: thunks + the Succ_Hooks table
# are generated, and the events dispatch grows the boot_migrate_pending tail
# (mechanics AFTER the event hooks). Wrong shape, `_then`, and a prefix typo
# are all teaching errors, never silent no-fires.
sc="$work/succession"
mkdir -p "$sc"
cat >"$sc/depot.odin" <<'ODIN'
//gd:extends Node
//gd:class Depot
package succ
import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"

Depot :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
}

@(gd_hook)
depot_backup :: proc(self: ^Depot, w: ^knet.Writer) {}
@(gd_hook)
depot_took_over :: proc(self: ^Depot, r: ^knet.Reader) {}
@(gd_hook)
depot_wiped :: proc(self: ^Depot) {}
@(gd_hook)
depot_migrating :: proc(self: ^Depot, step: kboot.Migrate_Step, target: string, try: int) {}
@(gd_hook)
depot_welcomed :: proc(self: ^Depot, me: knet.Player_Id) {}
ODIN
if ! "$SGEN" "$sc" -godot:"$ROOT" >/dev/null 2>&1; then fail "migration hooks must resolve, not error"; fi
sgen="$sc/odin_godot_scripts.gen.odin"
grep -q "_depot_succ_backup :: proc(game: rawptr, w: ^knet.Writer)" "$sgen" || fail "backup thunk not generated"
grep -q "depot_succ_hooks := kboot.Succ_Hooks" "$sgen" || fail "the Succ_Hooks table not generated"
grep -q "took_over = _depot_succ_took_over" "$sgen" || fail "took_over not wired into the table"
grep -q "migrating = _depot_succ_migrating" "$sgen" || fail "migrating not wired into the table"
grep -q "kboot.boot_migrate_pending(&self.boot)" "$sgen" || fail "the events tail must drain the kit's noted succession"
grep -q "depot_events :: proc" "$sgen" || fail "declaring migration must emit the events proc (the drain rides it)"

# a migration-only shell (no event hooks) still gets the events proc + drain
so="$work/succonly"
mkdir -p "$so"
cat >"$so/vault.odin" <<'ODIN'
//gd:extends Node
//gd:class Vault
package succonly
import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"

Vault :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
}

@(gd_hook)
vault_backup :: proc(self: ^Vault, w: ^knet.Writer) {}
ODIN
if ! "$SGEN" "$so" -godot:"$ROOT" >/dev/null 2>&1; then fail "a migration-only shell must resolve"; fi
ogen="$so/odin_godot_scripts.gen.odin"
grep -q "vault_events :: proc" "$ogen" || fail "migration alone must still emit the events proc"
grep -q "kboot.boot_migrate_pending(&self.boot)" "$ogen" || fail "migration-only events proc must carry the drain"

# wrong shape = a teaching error naming the expected signature
sb="$work/succbad"
mkdir -p "$sb"
cat >"$sb/depot.odin" <<'ODIN'
//gd:extends Node
//gd:class Depot
package succbad
import gd "godot:godot"
import kboot "godot:kit/boot"

Depot :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
}

@(gd_hook)
depot_backup :: proc(self: ^Depot, blob: []u8) {}
ODIN
if "$SGEN" "$sb" -godot:"$ROOT" >"$sb/out.log" 2>&1; then fail "a wrong-shape migration hook must FAIL the build"; fi
grep -q "knet.Writer" "$sb/out.log" || fail "the shape error must spell the expected ^knet.Writer param"

# `_then` on a migration hook = a teaching error (fixed roles, no authority narrowing)
st="$work/succthen"
mkdir -p "$st"
cat >"$st/depot.odin" <<'ODIN'
//gd:extends Node
//gd:class Depot
package succthen
import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"

Depot :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
}

@(gd_hook)
depot_took_over_then :: proc(self: ^Depot, r: ^knet.Reader) {}
ODIN
if "$SGEN" "$st" -godot:"$ROOT" >"$st/out.log" 2>&1; then fail "a migration _then must FAIL the build"; fi
grep -q "migration hooks have no" "$st/out.log" || fail "the _then error must teach the fixed-role rule"

# A prefix typo. It used to need an EDIT-DISTANCE gate to be noticed at all
# (one edit from the shell's snake, or silence); a declared hook is noticed
# because it is declared, however far the spelling drifted.
sn="$work/succnear"
mkdir -p "$sn"
cat >"$sn/depot.odin" <<'ODIN'
//gd:extends Node
//gd:class Depot
package succnear
import gd "godot:godot"
import kboot "godot:kit/boot"
import knet "godot:kit/net"

Depot :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
}

@(gd_hook)
depo_backup :: proc(self: ^Depot, w: ^knet.Writer) {}
ODIN
if "$SGEN" "$sn" -godot:"$ROOT" >"$sn/out.log" 2>&1; then fail "a near-miss migration prefix must FAIL the build"; fi
grep -q "pairs with nothing" "$sn/out.log" || fail "a typo'd migration hook must be refused, not silently dropped"
grep -q "depot_backup" "$sn/out.log" || fail "the refusal must name the migration half the author meant"

# A command written for an entity of another package. An entity's commands are
# read from the entity's own package, so this one used to generate nothing and
# say nothing; the first sign was "Undeclared name: lamp_toggle_cmd" at the call.
wp="$work/wrongpkg"
mkdir -p "$wp/actors"
cat >"$wp/game.odin" <<'ODIN'
//gd:extends Node
//gd:class Game
package wrongpkg

import actors "actors"
import gd "godot:godot"
import knet "godot:kit/net"

Game :: struct {
	owner: gd.Node,
}

@(gd_command = knet.ACTION_ANY_SEAT)
lamp_toggle :: proc(self: ^actors.Lamp, by: knet.Player_Id) -> bool {
	self.lit = !self.lit
	return true
}
ODIN
cat >"$wp/actors/lamp.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Lamp
package wrongpkg_actors

import gd "godot:godot"
import knet "godot:kit/net"

Lamp :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	lit:    bool `gd:"replicate"`,
}
ODIN
if "$SGEN" "$wp" -godot:"$ROOT" >"$wp/out.log" 2>&1; then fail "a command for another package's entity must FAIL the build"; fi
grep -q "lamp_toggle: @(gd_command) binds to the struct its first parameter points at" "$wp/out.log" || fail "the refusal must name the command and say what it binds to"
grep -q "actors.Lamp is declared in another package" "$wp/out.log" || fail "the refusal must name the type and say it is in another package"
grep -q 'no `lamp_toggle_cmd` is generated' "$wp/out.log" || fail "the refusal must say that no wrapper exists"

# ---- fixture: the silent-footgun lints (raw-verb call, tag namespace typo,
# any_seat off the sim lane) — each compiles fine as Odin and used to
# misbehave silently; each is a named build error now. -----------------------
fg="$work/footguns"
mkdir -p "$fg"
cat >"$fg/chest.odin" <<'ODIN'
//gd:extends Node
//gd:class Chest
package fg
import gd "godot:godot"
import knet "godot:kit/net"

Chest :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	gold:   i32 `gd:"replicate"`,
}

@(gd_command = knet.ACTION_OWNER_PREDICTED)
chest_take :: proc(self: ^Chest, n: i32) -> bool {
	if self.gold < n {return false}
	self.gold -= n
	return true
}
ODIN
cat >"$fg/game.odin" <<'ODIN'
//gd:extends Node
//gd:class FgGame
package fg
import gd "godot:godot"
import knet "godot:kit/net"

FgGame :: struct {
	owner: gd.Node,
	hp:    i32 `gs:"replicate"`, // the NAMESPACE typo: not a gd tag at all
}

fg_game_ready :: proc(self: ^FgGame) {}
ODIN
cat >"$fg/loot.odin" <<'ODIN'
package fg

// The raw-verb call: bypasses the wrapper — no _then, no validation.
loot_all :: proc(c: ^Chest) {
	chest_take(c, 5)
}
ODIN
out="$("$SGEN" "$fg" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "the footgun fixture must fail the build"
echo "$out" | has "direct call skips the framework" || fail "raw-verb call must error pointing at the _cmd wrapper"
echo "$out" | has 'namespace "gs" is not' || fail "the gs: namespace typo must be named"

# `any_seat` is shared by co-op and sim commands: a co-op world interaction
# accepts it and emits the same explicit access policy.
as="$work/anyseat"
mkdir -p "$as"
cat >"$as/door.odin" <<'ODIN'
//gd:extends Node
//gd:class Door
package as
import gd "godot:godot"
import knet "godot:kit/net"

Door :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	open:   u8 `gd:"replicate"`,
}

@(gd_command = knet.ACTION_ANY_SEAT)
door_toggle :: proc(self: ^Door) -> bool {
	self.open = 1 - self.open
	return true
}
ODIN
"$SGEN" "$as" -godot:"$ROOT" >"$as/out.log" 2>&1 \
	|| fail "any_seat on a co-op world interaction must build"
grep -q 'DOOR_POLICY_TOGGLE :: knet.ACTION_ANY_SEAT' "$as/odin_godot_scripts.gen.odin" \
	|| fail "a typed co-op Any_Seat policy must survive generation"

# ---- fixture: generated test probes — per entity kind, count/my/field
# @(gd_method)s the test driver reads replicated state through; a
# hand-written proc wearing a probe's name suppresses it (census-style). ----
pr="$work/probes"
mkdir -p "$pr"
cat >"$pr/game.odin" <<'ODIN'
//gd:extends Node
//gd:class PrGame
package pr
import gd "godot:godot"
import knet "godot:kit/net"
import kboot "godot:kit/boot"

PrGame :: struct {
	owner:      gd.Node,
	boot:       kboot.Boot,
	mob_scene:  ^gd.Resource `gd:"entity=Mob:1"`,
}

// The suppression: a hand-written probe wearing the generated name wins.
@(gd_method)
probe_mob_hp :: proc(self: ^PrGame, id: gd.Int) -> gd.Int { return 42 }
ODIN
cat >"$pr/mob.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Mob
package pr
import gd "godot:godot"
import knet "godot:kit/net"

Mob_Pose :: struct { x, y: f32 `gd:"replicate,interp"` }

Mob :: struct {
	owner:  gd.Node2d,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
	angry:  bool `gd:"replicate"`,
	pose:   Mob_Pose,
	tag:    [4]u8 `gd:"replicate"`, // compound: no generated probe
}
ODIN
"$SGEN" "$pr" -godot:"$ROOT" >"$pr/out.log" 2>&1 || fail "the probes fixture must generate"
gen="$pr/odin_godot_scripts.gen.odin"
grep -q "_pr_game_probe_mob_count" "$gen" || fail "probe_mob_count must generate"
grep -q "_pr_game_probe_my_mob" "$gen" || fail "probe_my_mob must generate"
grep -q "_pr_game_probe_mob_angry" "$gen" || fail "bool fields get a 1/0 probe"
grep -q "_pr_game_probe_mob_pose_x" "$gen" || fail "nested scalar fields probe under their path"
grep -q "_pr_game_probe_mob_hp :: proc" "$gen" && fail "a hand-written probe name must suppress the generated one"
grep -q "_pr_game_probe_mob_tag" "$gen" && fail "compound fields must not probe"
grep -q "yielded: probe_mob_hp" "$pr/out.log" || fail "the generated probe_mob_hp must announce that it yields"
grep -q "generated test probes" "$gen" || fail "the default build must emit the generated probe section"
cp "$pr/odin_godot_guard.gen.odin" "$work/probes-guard-default"

# ---- fixture: -no-probes, the flag export builds pass ----------------------
# The same sources generate no probe methods, while the hand-written
# probe_mob_hp stays registered as an ordinary @(gd_method). The staleness guard
# and the wire fingerprint do not depend on probes, so they are byte-identical.
"$SGEN" "$pr" -godot:"$ROOT" -no-probes >"$pr/out-no-probes.log" 2>&1 || fail "the probes fixture must generate under -no-probes"
grep -q "generated test probes" "$gen" && fail "-no-probes must not emit the generated probe section"
for p in probe_mob_count probe_my_mob probe_mob_angry probe_mob_pose_x probe_mob_pose_y; do
    grep -q "name = \"$p\"" "$gen" && fail "-no-probes must not register the generated $p"
done
grep -q 'name = "probe_mob_hp"' "$gen" || fail "-no-probes must keep the hand-written probe_mob_hp method"
grep -q "yielded:" "$pr/out-no-probes.log" && fail "with no generated probes, nothing yields to the hand-written one"
cmp -s "$pr/odin_godot_guard.gen.odin" "$work/probes-guard-default" || fail "-no-probes must not change the staleness guard or fingerprint"

# A misspelled option is refused instead of being read as the scripts directory.
if "$SGEN" "$pr" -godot:"$ROOT" -no-probe >"$pr/out-bad-option.log" 2>&1; then
    fail "an unknown scriptgen option must fail"
fi
grep -q 'unknown option "-no-probe"' "$pr/out-bad-option.log" || fail "an unknown option must be named"

# ---- the build-script plumbing: dev builds keep probes, export builds drop them,
# ODIN_EXPORT_PROBES=1 restores them, and an unrecognized value fails ----------
# Runs in a subshell: common.sh installs its own EXIT trap, and ROOT and SGEN are the
# values run_scriptgen reads.
probe_build() {
    (
        unset ODIN_EXPORT_PROBES
        source "$ROOT/build/common.sh"
        if [[ "$1" == "export" ]]; then
            if [[ -n "$2" ]]; then
                export ODIN_EXPORT_PROBES="$2"
            fi
            odin_gd_export_probes probe-test || exit $?
        fi
        run_scriptgen "$pr" "$work"
    )
}
probe_build dev "" >"$pr/out-dev.log" 2>&1 || fail "run_scriptgen in a development build must succeed"
grep -q 'name = "probe_mob_count"' "$gen" || fail "a development build must generate probes"
probe_build export "" >"$pr/out-export.log" 2>&1 || fail "run_scriptgen in an export build must succeed"
grep -q 'name = "probe_mob_count"' "$gen" && fail "an export build must leave out generated probes"
grep -q 'name = "probe_mob_hp"' "$gen" || fail "an export build must keep the hand-written probe_mob_hp"
probe_build export 0 >"$pr/out-export-0.log" 2>&1 || fail "ODIN_EXPORT_PROBES=0 must be accepted"
grep -q 'name = "probe_mob_count"' "$gen" && fail "ODIN_EXPORT_PROBES=0 must leave out generated probes"
probe_build export 1 >"$pr/out-export-1.log" 2>&1 || fail "ODIN_EXPORT_PROBES=1 must be accepted"
grep -q 'name = "probe_mob_count"' "$gen" || fail "ODIN_EXPORT_PROBES=1 must restore generated probes in an export build"
grep -q 'ODIN_EXPORT_PROBES=1, generated test probes are included' "$pr/out-export-1.log" \
    || fail "an export build that includes probes must say so"
if probe_build export yes >"$pr/out-export-bad.log" 2>&1; then
    fail "ODIN_EXPORT_PROBES=yes must fail the build"
fi
grep -q "ODIN_EXPORT_PROBES must be 0 or 1 (got 'yes')" "$pr/out-export-bad.log" \
    || fail "an invalid ODIN_EXPORT_PROBES value must be named"

# ---- build_cross.sh prebuilds the scripts library of a Linux or Windows export, so it
# leaves out generated probes the same way, with the same opt-in. Stand-in compiler and
# linker commands write empty outputs: no cross toolchain is needed, and what is checked
# is the source scriptgen generated for the cross build. ----------------------------------
cx="$work/cross"
mkdir -p "$cx/project/scripts" "$cx/tools"
cp "$pr/game.odin" "$pr/mob.odin" "$cx/project/scripts/"
cat >"$cx/tools/odin" <<'SH'
#!/bin/sh
# Stands in for `odin build`: creates the -out: file.
for arg in "$@"; do
    case "$arg" in
        -out:*) : >"${arg#-out:}" ;;
    esac
done
SH
cat >"$cx/tools/cc" <<'SH'
#!/bin/sh
# Stands in for the cross C compiler: creates the -o file.
while [ $# -gt 0 ]; do
    if [ "$1" = "-o" ]; then
        : >"$2"
    fi
    shift
done
SH
chmod +x "$cx/tools/odin" "$cx/tools/cc"
cross_build() {
    (
        unset ODIN_EXPORT_PROBES BOX3D_NATIVE_LIBRARY CORE_ONLY
        if [[ -n "$1" ]]; then
            export ODIN_EXPORT_PROBES="$1"
        fi
        ODIN="$cx/tools/odin" ODIN_CROSS_LINUX_CC="$cx/tools/cc" SGEN_BIN="$SGEN" \
            bash "$ROOT/build/build_cross.sh" linux "$cx/project" "$cx/out"
    )
}
cxgen="$cx/project/scripts/odin_godot_scripts.gen.odin"
cross_build "" >"$cx/out-default.log" 2>&1 || fail "build_cross.sh with stand-in tools must succeed (log: $cx/out-default.log)"
[[ -f "$cxgen" ]] || fail "build_cross.sh must run scriptgen over the project's scripts"
grep -q 'name = "probe_mob_count"' "$cxgen" && fail "build_cross.sh must leave out generated probes"
grep -q 'name = "probe_mob_hp"' "$cxgen" || fail "build_cross.sh must keep the hand-written probe_mob_hp"
cross_build 1 >"$cx/out-probes.log" 2>&1 || fail "build_cross.sh with ODIN_EXPORT_PROBES=1 must succeed"
grep -q 'name = "probe_mob_count"' "$cxgen" || fail "ODIN_EXPORT_PROBES=1 must keep generated probes in build_cross.sh"
grep -q 'build_cross.sh: ODIN_EXPORT_PROBES=1, generated test probes are included' "$cx/out-probes.log" \
    || fail "build_cross.sh must say that its build includes probes"
if cross_build yes >"$cx/out-bad.log" 2>&1; then
    fail "build_cross.sh must refuse ODIN_EXPORT_PROBES=yes"
fi
grep -q "build_cross.sh: ODIN_EXPORT_PROBES must be 0 or 1 (got 'yes')" "$cx/out-bad.log" \
    || fail "build_cross.sh must name an invalid ODIN_EXPORT_PROBES value"

# ---- fixture: the profile declaration form (gd:"profile=T") -----------------
# The tag on the Session field IS session_profile_install: the install lands
# in the generated ready thunk, the row's field-by-field shape folds into
# NET_FINGERPRINT (same-size layout drift must MOVE the hash — that drift
# used to scramble rows past the version door), and the misuses are loud.
pf="$work/profile"
mkdir -p "$pf"
cat >"$pf/game.odin" <<'ODIN'
//gd:extends Node
//gd:class PfGame
package pf
import gd "godot:godot"
import ksess "godot:kit/session"

Loadout :: struct { look: u8, iron: u8, ready: bool }

PfGame :: struct {
	owner: gd.Node,
	ses:   ksess.Session `gd:"profile=Loadout"`,
}

pf_game_ready :: proc(self: ^PfGame) {}
ODIN
"$SGEN" "$pf" -godot:"$ROOT" >"$pf/out.log" 2>&1 || fail "the profile fixture must generate"
grep -q 'session_profile_install(&(cast(^PfGame)self_raw).ses, Loadout)' "$pf/odin_godot_scripts.gen.odin" \
	|| fail "the ready thunk must install the declared profile row"
grep -q "_register_net_fingerprint" "$pf/odin_godot_guard.gen.odin" \
	|| fail "a profile declaration alone is a kit wire surface (fingerprint default must register)"
fp1=$(grep -oE "NET_FINGERPRINT :: u64\(0x[0-9a-f]+\)" "$pf/odin_godot_guard.gen.odin")
# Swap two same-size fields: the struct's SIZE is unchanged, only the layout —
# exactly the drift the raw install could never catch.
cat >"$pf/game.odin" <<'ODIN'
//gd:extends Node
//gd:class PfGame
package pf
import gd "godot:godot"
import ksess "godot:kit/session"

Loadout :: struct { iron: u8, look: u8, ready: bool }

PfGame :: struct {
	owner: gd.Node,
	ses:   ksess.Session `gd:"profile=Loadout"`,
}

pf_game_ready :: proc(self: ^PfGame) {}
ODIN
"$SGEN" "$pf" -godot:"$ROOT" >"$pf/out2.log" 2>&1 || fail "the reordered profile fixture must generate"
fp2=$(grep -oE "NET_FINGERPRINT :: u64\(0x[0-9a-f]+\)" "$pf/odin_godot_guard.gen.odin")
[[ -n "$fp1" && -n "$fp2" && "$fp1" != "$fp2" ]] \
	|| fail "same-size profile layout drift must move NET_FINGERPRINT (got $fp1 then $fp2)"

# The misuses, all three loud in one run: the tag off the Session field, a row
# type that resolves to nothing, and a class with no ready to wire.
pe="$work/proferr"
mkdir -p "$pe"
cat >"$pe/game.odin" <<'ODIN'
//gd:extends Node
//gd:class PeGame
package pe
import gd "godot:godot"
import ksess "godot:kit/session"

Loadout :: struct { look: u8 }

PeGame :: struct {
	owner: gd.Node,
	bad:   i32 `gd:"profile=Loadout"`,
	ses:   ksess.Session `gd:"profile=Nope"`,
}
ODIN
"$SGEN" "$pe" -godot:"$ROOT" >"$pe/out.log" 2>&1
rc=$?
[[ $rc -ne 0 ]] || fail "the profile-misuse fixture must fail the build"
grep -q "belongs on the ksess.Session field" "$pe/out.log" || fail "a profile tag off the Session field must say where it goes"
grep -q 'profile row Nope does not resolve' "$pe/out.log" || fail "an unresolvable row type must be named"
grep -q "needs a \`pe_game_ready\`" "$pe/out.log" || fail "a profile without a ready must ask for one"

# ---- fixture: the @(gd_message) typed app-message form ----------------------
# One annotated handler becomes an instance-bound Session route, a
# `<class>_messages` registration proc, and two send doors (peer- and
# seat-addressed) over the runtime typed-route API. The payload's field-by-field
# shape folds into NET_FINGERPRINT — a drifted payload must MOVE the hash, like a
# profile row (same-size layout drift used to scramble a message past the door).
mg="$work/message"
mkdir -p "$mg"
cat >"$mg/game.odin" <<'ODIN'
//gd:extends Node
//gd:class MgGame
package mg
import gd "godot:godot"
import knet "godot:kit/net"

Ping :: struct { seq: u16, hop: u16 }

TAG_PING :: u8(5)

MgGame :: struct {
	owner: gd.Node,
}

@(gd_message="TAG_PING")
mg_game_ping :: proc(self: ^MgGame, from: knet.Player_Id, msg: Ping) {}
ODIN
"$SGEN" "$mg" -godot:"$ROOT" >"$mg/out.log" 2>&1 || { cat "$mg/out.log"; fail "the @(gd_message) fixture must generate"; }
gen="$mg/odin_godot_scripts.gen.odin"
grep -q "ksess.Typed_Route" "$gen" && fail "a generated route must not share mutable storage across game instances"
grep -q "mg_game_messages :: proc(self: ^MgGame, s: ^ksess.Session)" "$gen" || fail "the <class>_messages registration proc is missing"
grep -q "session_app_route(s, u8(5), self" "$gen" || fail "the route must register under the declared tag"
grep -q "mg_game_ping_send :: proc(s: ^ksess.Session, msg: Ping, to_peer: ksess.Peer_Id" "$gen" || fail "the peer-addressed send door is missing"
grep -q "session_app_send_typed(s, u8(5), msg, to_peer, channel)" "$gen" || fail "the send door must frame under the declared tag"
grep -q "mg_game_ping_send_to :: proc(s: ^ksess.Session, player: knet.Player_Id, msg: Ping)" "$gen" || fail "the seat-addressed send door is missing"
grep -q "session_app_send_typed_to(s, player, u8(5), msg)" "$gen" || fail "the seat-addressed door must resolve on the authority"
grep -q "_register_net_fingerprint" "$mg/odin_godot_guard.gen.odin" || fail "a @(gd_message) alone is a wire surface (the fingerprint default must register)"
fp1=$(grep -oE "NET_FINGERPRINT :: u64\(0x[0-9a-f]+\)" "$mg/odin_godot_guard.gen.odin")
# Reorder the payload's two same-size fields: SIZE unchanged, only the layout —
# the drift a type NAME can't stand in for. The folded shape must move the hash.
cat >"$mg/game.odin" <<'ODIN'
//gd:extends Node
//gd:class MgGame
package mg
import gd "godot:godot"
import knet "godot:kit/net"

Ping :: struct { hop: u16, seq: u16 }

TAG_PING :: u8(5)

MgGame :: struct {
	owner: gd.Node,
}

@(gd_message="TAG_PING")
mg_game_ping :: proc(self: ^MgGame, from: knet.Player_Id, msg: Ping) {}
ODIN
"$SGEN" "$mg" -godot:"$ROOT" >"$mg/out2.log" 2>&1 || fail "the reordered @(gd_message) fixture must generate"
fp2=$(grep -oE "NET_FINGERPRINT :: u64\(0x[0-9a-f]+\)" "$mg/odin_godot_guard.gen.odin")
[[ -n "$fp1" && -n "$fp2" && "$fp1" != "$fp2" ]] || fail "a drifted @(gd_message) payload must move NET_FINGERPRINT (got $fp1 then $fp2)"

# The misuse: a tagless @(gd_message) is loud (the tag is the game's scarce
# SES_APP byte — scriptgen can't invent it).
mgerr="$work/msgerr"
mkdir -p "$mgerr"
cat >"$mgerr/game.odin" <<'ODIN'
//gd:extends Node
//gd:class MeGame
package me2
import gd "godot:godot"
import knet "godot:kit/net"

Ping :: struct { seq: u16 }

MeGame :: struct { owner: gd.Node }

@(gd_message)
me_game_ping :: proc(self: ^MeGame, from: knet.Player_Id, msg: Ping) {}
ODIN
"$SGEN" "$mgerr" -godot:"$ROOT" >"$mgerr/out.log" 2>&1
[[ $? -ne 0 ]] || fail "a tagless @(gd_message) must fail the build"
grep -q "needs the SES_APP tag" "$mgerr/out.log" || fail "a tagless message must name the tag it needs"

# ---- fixture: the two validation tiers, made one ---------------------------
# `gd:"export,rnage=0:100"` used to sail past scriptgen (the export-spec loop
# had no default arm) and die at BOOT as a record_error on a field that had
# silently lost its hint, while the identical typo behind any OTHER first token
# failed the build. Same tag, two latencies. The spec NAMES now come from
# godot:decl's EXPORT_SPECS; the runtime still owns what each one MEANS.
es="$work/exportspec"
mkdir -p "$es"
cat >"$es/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class EsThing
package es
import gd "godot:godot"

EsThing :: struct {
	owner: gd.Node,
	hp:    i32 `gd:"export,rnage=0:100"`,
	mp:    i32 `gd:"export,wibble=3"`,
}
ODIN
out="$("$SGEN" "$es" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a misspelled export spec must fail the BUILD, not wait for boot"
echo "$out" | has 'unknown export spec "rnage" — did you mean `range`' \
	|| fail "a one-edit typo must name the spec it meant"
echo "$out" | has 'unknown export spec "wibble" — the set is:' \
	|| fail "a spec with no near match must list the whole set"
echo "$out" | has "global_dir, resource, array, dict" \
	|| fail "the listed set must be the EXPORT_SPECS projection, not a hand-kept excerpt"
# Every real spec still passes — the gate refuses typos, not the language.
cat >"$es/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class EsThing
package es
import gd "godot:godot"

EsThing :: struct {
	owner: gd.Node,
	hp:    i32 `gd:"export,range=0:100,group=Combat,default=10"`,
	note:  gd.String `gd:"export,multiline,subgroup=Text"`,
	path:  gd.String `gd:"export,file=*.png"`,
}
ODIN
"$SGEN" "$es" -godot:"$ROOT" >/dev/null 2>&1 || fail "the real export specs must still build"

# ---- fixture: the unknown-token gate reaches NESTED fields ------------------
# Top-level, `gd:"replciate"` has been a hard error for as long as
# decl.field_expected has existed. One comma of depth used to turn that into
# silence: the nested walk handled replicate/backup, deferred export/onready to
# the runtime, and let everything else fall out the bottom unremarked — so a
# typo inside an embedded block was a field that simply never replicated, with
# no diagnostic in either half of the toolchain. Blocks are where deep tags
# live, which is what made this the cheapest door into the recorded
# gun-that-never-replicated failure.
nt="$work/nesttag"
mkdir -p "$nt"
cat >"$nt/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class NtThing
package nt
import gd "godot:godot"
import knet "godot:kit/net"

Inner :: struct {
	hp: i32 `gd:"replciate"`,
}
Blk :: struct { z: i32 `gd:"replicate"` }
Outer :: struct { using i: Inner, sub: Blk `gd:"manual"` }

NtThing :: struct {
	owner:   gd.Node,
	net_id:  knet.Net_Id,
	using o: Outer,
}
ODIN
out="$("$SGEN" "$nt" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a typo'd tag on a NESTED field must fail the build, not vanish"
echo "$out" | has 'NtThing.o.i.hp: unknown gd tag `replciate`' \
	|| fail "the nested unknown-tag refusal must name the field by its full access path"
echo "$out" | has 'expected `export`, `onready=PATH`' \
	|| fail "the nested refusal must list the vocabulary from decl.field_expected, not a local excerpt"
# `gd:"manual"` nested is the same silence wearing a KNOWN token: it matched no
# arm, so the nested walk skipped the sub-block entirely — every predict field,
# backup and tick under it gone, no error. Loud now; whether it should instead
# be made to WORK one level down is a shelf-design call, and the message says
# where to put the embed meanwhile.
echo "$out" | has 'NtThing.o.sub: `gd:"manual"` only works on the class'"'"'s OWN embed' \
	|| fail "a nested gd:\"manual\" must be refused, not silently skip the sub-block"
# The control: the same shapes with everything spelled right still build.
cat >"$nt/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class NtThing
package nt
import gd "godot:godot"
import knet "godot:kit/net"

Inner :: struct {
	hp: i32 `gd:"replicate"`,
}
Outer :: struct { using i: Inner, dressing: i32 `gd:"export,range=0:9"` }

NtThing :: struct {
	owner:   gd.Node,
	net_id:  knet.Net_Id,
	using o: Outer,
}
ODIN
"$SGEN" "$nt" -godot:"$ROOT" >/dev/null 2>&1 || fail "correct nested tags (and deferred exports) must still build"

# ---- fixture: spec ARITY, the other half of the same silent-hint bug --------
# A perfectly spelled spec in the wrong FORM slipped through the gate above:
# `multiline=true` reads like a boolean and the runtime drops the value, and
# bare `range` is a slider with no bounds that used to die at BOOT. Both forms
# now come off decl.EXPORT_SPECS's bare/value columns, which until this item
# were documentation nothing read.
ar="$work/arity"
mkdir -p "$ar"
cat >"$ar/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class ArThing
package ar
import gd "godot:godot"

ArThing :: struct {
	owner: gd.Node,
	note:  gd.String `gd:"export,multiline=true"`,
	hp:    i32 `gd:"export,range"`,
}
ODIN
out="$("$SGEN" "$ar" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a spec in an illegal form must fail the BUILD"
echo "$out" | has '`multiline` takes no value' || fail "a value on a bare-only spec must say so"
echo "$out" | has '`range` needs a value' || fail "a bare value-only spec must say so"
# Both legal forms of a both-ways spec still build — `file` is the reason the
# columns are two bools and not one tri-state enum.
cat >"$ar/thing.odin" <<'ODIN'
//gd:extends Node
//gd:class ArThing
package ar
import gd "godot:godot"

ArThing :: struct {
	owner: gd.Node,
	any:   gd.String `gd:"export,file"`,
	png:   gd.String `gd:"export,file=*.png"`,
}
ODIN
"$SGEN" "$ar" -godot:"$ROOT" >/dev/null 2>&1 || fail "both legal forms of `file` must still build"

# THE EXPORT-SPEC PROJECTION lives in tests/reflect_register now, not here.
# This file used to extract walk_field's and parse_hint_spec's case labels with
# awk and assert them equal to decl.EXPORT_SPECS — a stopgap by the agent who
# could not edit runtime/, and one that could SEE the lists drift but not stop
# them, broke on any reformatting of either switch, and proved only that a label
# had been TYPED. walk_field now DISPATCHES on the table (unknown name refused
# before either switch, then .Meta/.Hint selects which one), so the name set
# cannot drift at all; what remains to prove is that each name MEANS something,
# which is a claim about the runtime's behavior and belongs in a test that runs
# it. tests/reflect_register's `export_spec_vocabulary_is_implemented` walks a
# fixture spelling every spec in every form the columns declare legal and
# requires zero registration errors.

# ---- fixture: //gd:extends is cross-checked against the owner handle --------
# The two spellings of one fact used to be free to disagree. The dangerous
# direction is a handle NARROWER than the base — it registers a plain Node and
# then reaches through the handle with gd.node2d_* calls into an object that
# never was one. The WIDER direction stays legal (most of examples/ declares
# `//gd:extends CharacterBody2D` on an `owner: gd.Node2d`).
xt="$work/extends"
mkdir -p "$xt"
cat >"$xt/bad.odin" <<'ODIN'
//gd:extends Node
//gd:class XtBad
package xt
import gd "godot:godot"

XtBad :: struct {
	owner: gd.Node2d,
}
ODIN
out="$("$SGEN" "$xt" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a handle NARROWER than //gd:extends must fail the build"
echo "$out" | has '`//gd:extends Node` but `owner: gd.Node2d` is a Node2D handle' \
	|| fail "the extends mismatch must name BOTH the comment and the field type"
echo "$out" | has "Write \`//gd:extends Node2D\`" || fail "the refusal must name the fix"
# The widening direction, and the ancestor chains that reach through the
# hand-written roots (Ref_Counted :: ^Object) — all must stay silent.
rm "$xt/bad.odin"
cat >"$xt/ok.odin" <<'ODIN'
//gd:extends CharacterBody2D
//gd:class XtOk
package xt
import gd "godot:godot"

XtOk :: struct {
	owner: gd.Node2d,
}
ODIN
cat >"$xt/ok2.odin" <<'ODIN'
//gd:extends RefCounted
//gd:class XtOk2
package xt
import gd "godot:godot"

XtOk2 :: struct {
	owner: gd.Object,
}
ODIN
# No marker at all: the base is DERIVED from the handle rather than defaulting
# to "Node" — one declaration, not two.
cat >"$xt/derived.odin" <<'ODIN'
//gd:class XtDerived
package xt
import gd "godot:godot"

XtDerived :: struct {
	owner: gd.Area2d,
}
ODIN
"$SGEN" "$xt" -godot:"$ROOT" >/dev/null 2>&1 || fail "a WIDER owner handle (and an ancestor chain through Object) must stay silent"
grep -q 'base = "Area2D"' "$xt/odin_godot_scripts.gen.odin" || fail "a marker-less script must derive its base from the owner handle"

# ---- fixture: the class index reads the class table and never guesses --------
# scriptgen learns the engine classes from godot/class_table.gen.json, which
# bindgen writes beside the bindings. A root whose table is missing, malformed,
# of another format or inconsistent stops the run with a message naming the
# table, and nothing is generated with a guessed base class.
ctab="$work/class_table"
mkdir -p "$ctab/scripts" "$ctab/root/godot"
cat >"$ctab/scripts/coin.odin" <<'ODIN'
//gd:class CtCoin
package ctab
import gd "godot:godot"

CtCoin :: struct {
	owner: gd.Area2d,
}
ODIN
ctab_file="$ctab/root/godot/class_table.gen.json"
class_table_refused() { # <what> <reason the message must give>
	local out rc
	out="$("$SGEN" "$ctab/scripts" -godot:"$ctab/root" 2>&1)"
	rc=$?
	[[ $rc -ne 0 ]] || fail "a class table that is $1 must fail the run"
	has -F "scriptgen: cannot use the engine class table $ctab_file: $2" <<<"$out" \
		|| fail "a class table that is $1 must be named with the reason: $out"
	[[ ! -e "$ctab/scripts/odin_godot_scripts.gen.odin" ]] || fail "a class table that is $1 still generated code"
}
class_table_refused "missing" "cannot read it (file does not exist)"
printf '{"format": 1, "classes": [' >"$ctab_file"
class_table_refused "truncated" "it is not valid JSON"
printf '{"format": 2, "classes": [{"name": "Object", "godot": "Object", "parent": ""}]}\n' >"$ctab_file"
class_table_refused "of another format" "its format is 2, and this scriptgen reads format 1"
printf '{"format": 1, "classes": [{"name": "Object", "godot": "Object", "parent": ""}, {"name": "Area2d", "godot": "Area2D", "parent": "Collision_Object2d"}]}\n' >"$ctab_file"
class_table_refused "missing a parent" 'class "Area2d" has the parent "Collision_Object2d", which is not listed'
printf '{"format": 1, "classes": [{"name": "Object", "godot": "Object", "parent": ""}, {"name": "Area2d", "godot": "Area2D"}]}\n' >"$ctab_file"
class_table_refused "without the root" "2 classes have no parent; exactly one (Object) must"
out="$(env -u ODIN_GODOT_ROOT "$SGEN" "$ctab/scripts" 2>&1)" && fail "a run without a godot: root must fail"
has -F 'cannot use the engine class table godot/class_table.gen.json: no `godot:` collection root was given' <<<"$out" \
	|| fail "a run without a godot: root must say the table needs one: $out"
# The checked-in table drives the same script.
cp "$ROOT/godot/class_table.gen.json" "$ctab_file"
"$SGEN" "$ctab/scripts" -godot:"$ctab/root" >/dev/null 2>&1 || fail "the checked-in class table must be read"
grep -q 'base = "Area2D"' "$ctab/scripts/odin_godot_scripts.gen.odin" || fail "the base must come from the class table"

# ---- fixture: an engine class marker struct is never embedded ----------------
# The gd.<Class>_Class structs only give the type checker the class hierarchy. A
# struct that embeds one with `using` converts to that class handle although it
# is script memory, which the engine would read as an object; a plain field of a
# marker type holds nothing. Both are refused, in a module and in res://shared/.
emb="$work/embedded_class"
mkdir -p "$emb/scripts" "$emb/shared/vocab"
cat >"$emb/scripts/hero.odin" <<'ODIN'
//gd:class EmbHero
package emb
import gd "godot:godot"

Fake_Sprite :: struct {
	using _: gd.Sprite2d_Class,
}

EmbHero :: struct {
	owner:      gd.Node2d,
	using node: gd.Node2d_Class,
	plain:      gd.Object_Class,
	sprite:     gd.Sprite2d `gd:"onready=Sprite"`,
}
ODIN
out="$("$SGEN" "$emb/scripts" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a struct embedding an engine class marker struct must fail the build"
has -F 'Fake_Sprite: the field `_` embeds gd.Sprite2d_Class, the marker struct of the engine class Sprite2D' <<<"$out" \
	|| fail "the refusal must name the struct, the field and the marker: $out"
has -F 'embedding one makes a pointer to Fake_Sprite convert to the handle gd.Sprite2d' <<<"$out" \
	|| fail "the refusal must say what the embedding does: $out"
has -F 'EmbHero: the field `node` embeds gd.Node2d_Class' <<<"$out" || fail "a script struct embedding a marker must be refused: $out"
has -F 'Hold the object in a handle field instead (`node2d: gd.Node2d`)' <<<"$out" || fail "the refusal must name the fix: $out"
has -F 'EmbHero: the field `plain` has the type gd.Object_Class, the marker struct of the engine class Object' <<<"$out" \
	|| fail "a plain marker-typed field must be refused: $out"
# A shared vocabulary package is checked the same way.
cat >"$emb/scripts/hero.odin" <<'ODIN'
//gd:class EmbHero
package emb
import gd "godot:godot"
import vocab "../shared/vocab"

EmbHero :: struct {
	owner: gd.Node2d,
	tag:   vocab.Tag,
}
ODIN
cat >"$emb/shared/vocab/vocab.odin" <<'ODIN'
package emb_vocab
import gd "godot:godot"

Tag :: struct {
	using _: gd.Label_Class,
	id:      i32,
}
ODIN
out="$("$SGEN" "$emb/scripts" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a shared struct embedding an engine class marker struct must fail the build"
has -F 'Tag: the field `_` embeds gd.Label_Class' <<<"$out" || fail "the shared-tree refusal must name the struct: $out"
# Handles stay legal, including ^gd.Label_Class, which is the type gd.Label.
cat >"$emb/scripts/hero.odin" <<'ODIN'
//gd:class EmbHero
package emb
import gd "godot:godot"

EmbHero :: struct {
	owner:  gd.Node2d,
	sprite: gd.Sprite2d `gd:"onready=Sprite"`,
	label:  ^gd.Label_Class,
}
ODIN
"$SGEN" "$emb/scripts" -godot:"$ROOT" >/dev/null 2>&1 || fail "class handle fields must stay legal"

# ---- fixture: the .Boot match is a package, not a suffix -------------------
# `strings.has_suffix(ftype, ".Boot")` was the loosest match in the language:
# ANY package's Boot declared the game shell and got the four transport
# forwards generated onto a class that owns no session.
bt="$work/boot"
mkdir -p "$bt/mine"
cat >"$bt/mine/mine.odin" <<'ODIN'
package mine
Boot :: struct { anything: i32 }
ODIN
cat >"$bt/game.odin" <<'ODIN'
//gd:extends Node
//gd:class BtGame
package bt
import gd "godot:godot"
import mine "./mine"

BtGame :: struct {
	owner: gd.Node,
	boot:  ^mine.Boot,
}
ODIN
"$SGEN" "$bt" -godot:"$ROOT" >/dev/null 2>&1 || fail "a foreign .Boot field must not break the build"
grep -q "_bt_game_std_on_packet" "$bt/odin_godot_scripts.gen.odin" \
	&& fail "a NON-kit/boot .Boot field must not declare the game shell"

# ---- fixture: two declarations, one generated engine method name -----------
# The composed formula (<path>_<verb>) and the direct one
# (strip_struct_prefix(<proc>, <Class>)) are different formulas over different
# inputs, and they could meet: one entry silently never bound.
mn="$work/methodname"
mkdir -p "$mn"
cat >"$mn/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class MnMob
package mn
import gd "godot:godot"

Gun :: struct { ammo: i32 }
@(gd_method)
gun_fire :: proc(self: ^Gun) {}

MnMob :: struct {
	owner: gd.Node,
	gun:   Gun,
}

// Composes to the same engine name as the block's hoisted `gun_fire`.
@(gd_method)
mn_mob_gun_fire :: proc(self: ^MnMob) {}
ODIN
out="$("$SGEN" "$mn" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "two declarations generating one engine method name must fail the build"
echo "$out" | has 'two declarations generate the engine method "gun_fire"' \
	|| fail "the collision must name the generated method"

# ---- fixture: the yields are announced -------------------------------------
# Name shadowing is THE manual-override pattern; a SILENT yield is
# indistinguishable from a typo in the override's own name.
yl="$work/yield"
mkdir -p "$yl"
cat >"$yl/game.odin" <<'ODIN'
//gd:extends Node
//gd:class YlGame
package yl
import gd "godot:godot"
import kboot "godot:kit/boot"

YlGame :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
}

// Takes the generated forward over by name.
@(gd_method)
on_net_down :: proc(self: ^YlGame) {}
ODIN
out="$("$SGEN" "$yl" -godot:"$ROOT" 2>&1)"
echo "$out" | has "scriptgen: yielded: on_net_down" \
	|| fail "a hand-written proc taking a generated name over must be reported"

# ---------------------------------------------------------------------------
# THE ALLOWLIST PROJECTION. Odin refuses an unknown custom attribute outright,
# so every @(gd_*) name the language knows must reach the compiler as
# -custom-attribute:<name> on EVERY build of game scripts. The schema
# (decl/decl.odin's ATTRS) is the source; build/common.sh and
# build_scripts.ps1 are projections of it that nothing could previously check.
# Drift here used to surface as a compile error in someone else's project.
schema_attrs="$(grep -o '{"gd_[a-z_]*"' "$ROOT/decl/decl.odin" | tr -d '{"' | sort -u)"
[[ -n "$schema_attrs" ]] || fail "could not read the attribute schema out of decl/decl.odin"
for src in "build/common.sh" "build/build_scripts.ps1"; do
    [[ -f "$ROOT/$src" ]] || continue
    have="$(grep -o 'custom-attribute:gd_[a-z_]*' "$ROOT/$src" | sed 's/.*://' | sort -u)"
    if [[ "$have" != "$schema_attrs" ]]; then
        fail "$src's attribute allowlist has drifted from decl.ATTRS: schema=[$(echo $schema_attrs)] build=[$(echo $have)]"
    fi
done

# ---------------------------------------------------------------------------
# THE SESSION-EVENT MIRROR. scriptgen's SESSION_EVENTS is transcribed BY HAND
# from kit/session's Event union — it must be, and that is not laziness: this is
# a BUILD-TIME binary that PARSES kit/session as text and cannot import it, and
# an import would make a runtime package a build dependency of the tool that
# generates its callers. Generating either from the other is a build-graph
# fight; the practical ceiling is two guards that between them make a forgotten
# variant impossible to ship, and this is the second of them.
#
#   1. kit/boot/forward.odin holds ONE non-`#partial` switch over every variant,
#      so a new Event does not COMPILE in kit/boot until someone decides what the
#      kit does about it. (That guard is the compiler's; nothing here to check.)
#   2. This: the scriptgen table names every variant, so a new Event is also a
#      pairable hook in every game, not a thing only the kit can hear.
#
# Without #2 a variant added with a forward in #1 is invisible to game code and
# fails in the quietest possible way — the game writes `<snake>_thing_happened`,
# nothing generates a call, and the proc simply never runs.
ev_union="$(awk '/^Event :: union \{/{f=1;next} f&&/^\}/{f=0} f&&match($0,/Ev_[A-Za-z0-9_]+/){print substr($0,RSTART,RLENGTH)}' "$ROOT/kit/session/session.odin" | sort -u)"
[[ -n "$ev_union" ]] || fail "could not read the Event union out of kit/session/session.odin"
ev_table="$(awk '/^SESSION_EVENTS := \[\?\]Session_Ev \{/{f=1;next} f&&/^\}/{f=0} f&&match($0,/variant = "Ev_[A-Za-z0-9_]+"/){print substr($0,RSTART+11,RLENGTH-12)}' "$ROOT/scriptgen/main.odin" | sort -u)"
[[ -n "$ev_table" ]] || fail "could not read SESSION_EVENTS out of scriptgen/main.odin"
if [[ "$ev_union" != "$ev_table" ]]; then
    fail "scriptgen's SESSION_EVENTS has drifted from ksess.Event: union-only=[$(comm -23 <(echo "$ev_union") <(echo "$ev_table") | tr '\n' ' ')] table-only=[$(comm -13 <(echo "$ev_union") <(echo "$ev_table") | tr '\n' ' ')] — give the new variant a row (suffix, role, params) in scriptgen/main.odin"
fi

# ---------------------------------------------------------------------------
# THE TWO GRAMMAR BREAKS, and the only thing that makes them survivable: a
# refusal that names the REPLACEMENT TAG. Three games build against a vendored
# copy of this addon and are not in this tree, so for them the error message IS
# the upgrade documentation. Accepting both spellings was never on the table —
# a language with two forms for one declaration teaches neither — which puts
# the entire migration weight on these strings.
gr="$work/grammar"
mkdir -p "$gr"

# (a) THE LANE IS THE FIRST TOKEN. `owner`/`predict` used to be options inside
# `gd:"replicate,…"`, which cost the parser a pairwise constraint matrix and
# hid the one decision that matters (who writes these bytes) among smoothing
# constants. The one-release migration door that rewrote the old form has been
# removed (the three downstream games are retagged); what must still hold is
# the permanent law — a lane in the option list means the field named TWO, and
# the refusal has to say which token was the second one and where a lane goes.
cat >"$gr/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class GrMob
package gr
import gd "godot:godot"
import knet "godot:kit/net"

GrMob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	x, y:   f32 `gd:"replicate,interp,owner,wire=f16"`,
	hp:     i32 `gd:"replicate,predict"`,
}
ODIN
out="$("$SGEN" "$gr" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a lane in the option list must fail the build, not be quietly accepted"
echo "$out" | has 'is a LANE, not an option' \
	|| fail "a second lane token must be named as a LANE, not reported as an unknown option"
echo "$out" | has 'exactly ONE lane' \
	|| fail "the refusal must state the one-lane law (whoever writes the bytes owns them)"
echo "$out" | has 'the FIRST token' \
	|| fail "the refusal must say where a lane goes — that is the whole fix"

# The lane's option set is CLOSED, which is what replaced the matrix: `slack=`
# is not "an option that requires predict", it is an option the predict lane
# HAS — so on the delta lane it is simply unknown, and the error names what
# that lane does take rather than a cross-token implication to reconstruct.
cat >"$gr/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class GrMob
package gr
import gd "godot:godot"
import knet "godot:kit/net"

GrMob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	x:      f32 `gd:"replicate,slack=0.5"`,
	y:      f32 `gd:"owner,cut=32"`,
}
ODIN
out="$("$SGEN" "$gr" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a knob outside its lane's option set must fail the build"
echo "$out" | has 'unknown `replicate` option "slack=0.5" — the replicate lane takes' \
	|| fail "an off-lane knob must be answered by the lane's own closed option set"
echo "$out" | has 'unknown `owner` option "cut=32" — the owner lane takes' \
	|| fail "the owner lane must name its own options, not predict's"

# One lane per field, said as such: a second lane token is not an unknown
# option, it is two writers fighting over the same bytes.
cat >"$gr/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class GrMob
package gr
import gd "godot:godot"
import knet "godot:kit/net"

GrMob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	x:      f32 `gd:"owner,predict"`,
}
ODIN
out="$("$SGEN" "$gr" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "two lane tokens on one field must fail the build"
echo "$out" | has 'is a LANE, not an option' \
	|| fail "a second lane token must be diagnosed as a lane, not as a typo'd option"

# All three lanes, spelled the new way, must BUILD — the gate refuses the old
# grammar, not the language.
cat >"$gr/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class GrMob
package gr
import gd "godot:godot"
import knet "godot:kit/net"

GrMob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
	x, y:   f32 `gd:"owner,wire=f16"`,
	px:     f32 `gd:"predict,interp,slack=0.5,glide=0.1,cut=32"`,
	fuel:   u16 `gd:"predict"`,
}
ODIN
"$SGEN" "$gr" -godot:"$ROOT" >/dev/null 2>&1 || fail "all three lanes in their new spelling must build"

# (b) `entity=Name:id` LEADS ITS TAG. It is a wire declaration — a permanent
# public type id, a fingerprint input, a factory-table row — and it rode as a
# trailing spec of `export` purely by accident of build order. An entity field
# is NECESSARILY an exported PackedScene, so both leading tokens are synthesized.
en="$work/entityfirst"
mkdir -p "$en"
cat >"$en/game.odin" <<'ODIN'
//gd:extends Node
//gd:class EnGame
package en
import gd "godot:godot"
import kboot "godot:kit/boot"

EnGame :: struct {
	owner:     gd.Node,
	boot:      kboot.Boot,
	mob_scene: ^gd.Resource `gd:"export,resource=PackedScene,entity=EnMob:1"`,
}
ODIN
cat >"$en/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class EnMob
package en
import gd "godot:godot"
import knet "godot:kit/net"

EnMob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
}
ODIN
out="$("$SGEN" "$en" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "the old trailing entity= spec must fail the build"
echo "$out" | has 'is a WIRE declaration, not an export spec' \
	|| fail "the old entity= form must be named for WHAT it got wrong, not just refused"
echo "$out" | has 'write `gd:"entity=EnMob:1"`' \
	|| fail "the entity= refusal must spell the replacement tag"
echo "$out" | has 'are synthesized' \
	|| fail "the refusal must say the export and PackedScene hint come for free, or the fix reads like a loss"

# The new form builds, and the synthesis is real: the entity reaches the
# factory table exactly as the four-token spelling did.
perl -pi -e 's/gd:"export,resource=PackedScene,entity=EnMob:1"/gd:"entity=EnMob:1"/' "$en/game.odin"
"$SGEN" "$en" -godot:"$ROOT" >/dev/null 2>&1 || fail "the first-token entity= form must build"
grep -q "EnMob" "$en/odin_godot_scripts.gen.odin" || fail "the synthesized export must still produce the entity's factory row"
grep -q 'NET_FINGERPRINT' "$en/odin_godot_guard.gen.odin" || fail "the entity must still reach the fingerprint"

# A resource hint beside `entity=` is refused rather than silently outranked —
# the declaration already fixed the hint, so a second one is a disagreement.
perl -pi -e 's/gd:"entity=EnMob:1"/gd:"entity=EnMob:1,resource=Texture2D"/' "$en/game.odin"
out="$("$SGEN" "$en" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "a resource= beside entity= must fail the build"
echo "$out" | has 'already fixes the resource hint to PackedScene' \
	|| fail "the redundant-hint refusal must say the hint is already decided"

# ---------------------------------------------------------------------------
# @(gd_hook): PRESENCE IS DECLARED, THE NAME STILL DECIDES THE PAIRING.
#
# Hooks used to be collected by SUFFIX, which could only ever catch half the
# typos. A bad PREFIX (`hf_bump_thn`) still wore `_then`, so the unclaimed sweep
# saw it and guessed; a bad SUFFIX (`hf_bump_after`) wore nothing anyone
# indexed, so scriptgen never looked at it and Odin does not flag an unused
# package-level proc — the hook silently never fired, which is the one failure
# this whole language is built to make impossible. The attribute turns "did the
# author mean to pair?" from a heuristic into a fact, so the check is arithmetic
# (claimed, or not) and both typos land in the same error.
hf="$work/hook"
mkdir -p "$hf"
cat >"$hf/game.odin" <<'ODIN'
//gd:extends Node
//gd:class HfGame
package hf
import gd "godot:godot"
import knet "godot:kit/net"

HfGame :: struct {
	owner: gd.Node,
	mob:   gd.Object `gd:"entity=HfMob:1"`,
}
ODIN
cat >"$hf/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class HfMob
package hf
import gd "godot:godot"
import knet "godot:kit/net"

HfMob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
}

@(gd_command)
hf_bump :: proc(self: ^HfMob, n: i32) -> bool { self.hp += n; return true }

@(gd_hook)
hf_bump_then :: proc(game: ^HfGame, self: ^HfMob, by: knet.Player_Id, n: i32) {}
ODIN
"$SGEN" "$hf" -godot:"$ROOT" >/dev/null 2>&1 || fail "a correctly named @(gd_hook) must build"

# THE BUG THAT HAD NO NET: a wrong suffix. Nothing wore `_then`, so nothing
# looked, and the consequence never fired.
perl -pi -e 's/^hf_bump_then ::/hf_bump_after ::/' "$hf/mob.odin"
out="$("$SGEN" "$hf" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "an @(gd_hook) that pairs with nothing must fail the build"
echo "$out" | has 'pairs with nothing' \
	|| fail "the unpaired-hook refusal must say the hook pairs with nothing"
echo "$out" | has 'silently never fire' \
	|| fail "the unpaired-hook refusal must name the bug it is preventing"
echo "$out" | has 'HfMob pairs: hf_bump_then' \
	|| fail "the unpaired-hook refusal must name the real pairing targets, not just the problem"

# A wrong PREFIX under a right suffix — the case the deleted ~600 lines of
# edit-distance guessing existed for — lands in the same one check.
perl -pi -e 's/^hf_bump_after ::/hf_bmp_then ::/' "$hf/mob.odin"
out="$("$SGEN" "$hf" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "a prefix-typo'd @(gd_hook) must fail the build"
echo "$out" | has 'HfMob pairs: hf_bump_then' \
	|| fail "the prefix-typo refusal must name the real pairing targets"

# The pairing target is read off the ^Struct params, and the leading `game:`
# handle is the CONTEXT, not what the hook pairs on — so the class named is the
# one the author was writing against, and the shell's thirty-odd session-event
# names never bury it.
echo "$out" | has 'HfGame pairs:' \
	&& fail "the game handle must not be offered as the pairing class when a second class is named"

# The census hooks are the one mispairing whose fix is not a rename: they key on
# the entity-tagged struct, so an untagged target means a missing `entity=` tag.
perl -pi -e 's/^hf_bmp_then ::/hf_bump_then ::/' "$hf/mob.odin"
cat >>"$hf/mob.odin" <<'ODIN'

@(gd_hook)
hf_game_spawned :: proc(game: ^HfGame, self: ^HfGame, id: knet.Net_Id, owner: knet.Player_Id) {}
ODIN
out="$("$SGEN" "$hf" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "a census hook on an untagged struct must fail the build"
echo "$out" | has 'no scene field declares `entity=Name:id`' \
	|| fail "an untagged census hook must name the TAG as the fix, not a rename"

# @(gd_event) and @(gd_hook) are the two sides of one line — an event DECLARES the
# door scriptgen generates, a hook PAIRS with a declaration made elsewhere — so
# wearing both is refused rather than resolved into a proc that is somehow each.
perl -pi -e 's/^\@\(gd_hook\)\nhf_game_spawned.*\n//' "$hf/mob.odin"
perl -0777 -pi -e 's/\n\@\(gd_hook\)\nhf_game_spawned[^\n]*\n//' "$hf/mob.odin"
perl -0777 -pi -e 's/\@\(gd_hook\)\nhf_bump_then/\@(gd_event)\n\@(gd_hook)\nhf_bump_then/' "$hf/mob.odin"
out="$("$SGEN" "$hf" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "@(gd_event) plus @(gd_hook) on one proc must fail the build"
echo "$out" | has 'declares the presentation event' \
	|| fail "the event/hook overlap refusal must say which attribute declares and which pairs"
echo "$out" | has 'Drop @(gd_hook)' \
	|| fail "the event/hook overlap refusal must name the fix"

# ---------------------------------------------------------------------------
# THE FORGOTTEN ATTRIBUTE — the same bug one step earlier than the sweep above.
# `check_unpaired_hooks` catches a hook that DECLARED itself and paired with
# nothing. This is the case nothing ever caught: exactly the right name, no
# @(gd_hook) at all. Scriptgen collects by attribute so it never looked; Odin
# does not flag an unused package-level proc so it never looked either; the
# consequence compiled, read correctly, and never fired. Every resolve_* pass
# already computes the name before looking it up, so on a miss it asks the
# package's proc index whether that exact name exists anyway — and when it
# does, the answer is not "no hook was written" but "one was, and never said
# so".
hf2="$work/hook_undeclared"
mkdir -p "$hf2"
cat >"$hf2/game.odin" <<'ODIN'
//gd:extends Node
//gd:class H2Game
package h2
import gd "godot:godot"
import knet "godot:kit/net"
import kboot "godot:kit/boot"

H2Game :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
	mob:   gd.Object `gd:"entity=H2Mob:1"`,
}
ODIN
cat >"$hf2/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class H2Mob
package h2
import gd "godot:godot"
import knet "godot:kit/net"

H2Mob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
}

@(gd_command)
h2_bump :: proc(self: ^H2Mob, n: i32) -> bool { self.hp += n; return true }

h2_bump_then :: proc(game: ^H2Game, self: ^H2Mob, by: knet.Player_Id, n: i32) {}
ODIN
out="$("$SGEN" "$hf2" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "a correctly named hook with no @(gd_hook) must fail the build"
echo "$out" | has 'h2_bump_then exists but never declared itself' \
	|| fail "the forgotten-attribute refusal must say the proc exists and never declared itself"
echo "$out" | has 'silently never fires' \
	|| fail "the forgotten-attribute refusal must name the bug it is preventing"
echo "$out" | has 'Add @(gd_hook)' \
	|| fail "the forgotten-attribute refusal must name the fix, not just the problem"
echo "$out" | has 'collects hooks by ATTRIBUTE' \
	|| fail "the forgotten-attribute refusal must say why the name alone was not enough"
# The weaker diagnostic stands down: "returns a payload but no `_then` consumes
# it" only SUSPECTS the consequence is missing, and this one KNOWS it was
# written. Both firing would argue for writing the proc sitting right there.
echo "$out" | has 'no `h2_bump_then` consequence proc consumes it' \
	&& fail "the payload warning must not fire beside the refusal that supersedes it"

# The other lookup sites reach the same answer — an entity hook, a delta edge
# and a sim-lane apply, each named for what it would have been.
cat >>"$hf2/game.odin" <<'ODIN'

h2_mob_spawned :: proc(self: ^H2Game, id: knet.Net_Id, owner: knet.Player_Id) {}
ODIN
cat >>"$hf2/mob.odin" <<'ODIN'

h2_mob_hp_edge :: proc(self: ^H2Mob, old, new: i32) {}
h2_bump_apply :: proc(self: ^H2Mob, n: i32) {}
ODIN
out="$("$SGEN" "$hf2" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "undeclared hooks at the hook/edge/apply sites must fail the build"
echo "$out" | has "h2_mob_spawned exists but never declared itself" \
	|| fail "the entity spawn-hook site must demand the attribute too"
echo "$out" | has "h2_mob_hp_edge exists but never declared itself" \
	|| fail "the delta-edge site must demand the attribute too"
echo "$out" | has "h2_bump_apply exists but never declared itself" \
	|| fail "the sim-lane apply site must demand the attribute too"

# THE NEGATIVE CONTROL. Name shadowing is THE way to take a generated thing over
# by hand — census accessors, test probes and the four transport forwards all
# yield to a proc of their name, and every yield is ANNOUNCED, never refused.
# The new demand keys on names the HOOK passes compute, and no generated-yield
# name is one of those, so a deliberate override must still land in `yielded:`
# with a zero exit. A yield turning into an error would break the only override
# mechanism the language has.
rm -rf "$hf2" && mkdir -p "$hf2"
cat >"$hf2/game.odin" <<'ODIN'
//gd:extends Node
//gd:class H2Game
package h2
import gd "godot:godot"
import knet "godot:kit/net"
import kboot "godot:kit/boot"

H2Game :: struct {
	owner: gd.Node,
	boot:  kboot.Boot,
	mob:   gd.Object `gd:"entity=H2Mob:1"`,
}

h2_mob_of :: proc(self: ^H2Game, id: knet.Net_Id) -> ^H2Mob { return nil }
h2_mob_spawn :: proc(self: ^H2Game) -> ^H2Mob { return nil }
probe_h2_mob_count :: proc(self: ^H2Game) -> gd.Int { return 0 }

@(gd_method)
on_packet :: proc(self: ^H2Game, id: gd.Int, packet: gd.Packed_Byte_Array) {}
ODIN
cat >"$hf2/mob.odin" <<'ODIN'
//gd:extends Node
//gd:class H2Mob
package h2
import gd "godot:godot"
import knet "godot:kit/net"

H2Mob :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
}

@(gd_command)
h2_bump :: proc(self: ^H2Mob, n: i32) -> bool { self.hp += n; return true }

@(gd_hook)
h2_bump_then :: proc(game: ^H2Game, self: ^H2Mob, by: knet.Player_Id, n: i32) {}
ODIN
out="$("$SGEN" "$hf2" -godot:"$ROOT" 2>&1)"
[[ $? -eq 0 ]] || fail "deliberately shadowed census/probe/forward names must still build: $out"
echo "$out" | has 'never declared itself' \
	&& fail "a yielded proc must never be read as a forgotten hook"
for y in h2_mob_of h2_mob_spawn probe_h2_mob_count on_packet; do
	echo "$out" | has "yielded: $y" || fail "$y must still yield to the hand-written proc"
done
# The transport calls a hand-written forward by name too, so it is unlisted like
# a generated one.
grep -E '\{name = "on_packet", .*, unlisted = true\},' "$hf2/odin_godot_scripts.gen.odin" | has . \
	|| fail "a hand-written transport forward must be registered unlisted"

# ---- fixture 16: ONE dispatch — a nested tag is checked like a top-level one --
# The two field walks (parse_script's own-fields loop, recurse_into's embedded
# one) used to be separate hand-written token chains, and `export`/`onready=`
# were deferred to the runtime UNVALIDATED in the nested one. So the spelling
# and bare/value arity gates were top-level only: `gd:"export,rnage=0:100"` one
# comma deep sailed past the build and died at boot, while the identical typo on
# the class's own field was a hard error. Both walks now funnel through
# walk_tagged_field with a decl.Field_Site, and these are the three that slipped.
#
# TEETH: every one of these was accepted SILENTLY (exit 0) before the merge.
nested_tag_must_fail() {
	local tag="$1" want="$2"
	local nd="$work/nested_$3"
	mkdir -p "$nd"
	cat >"$nd/f.odin" <<ODIN
//gd:extends Node
//gd:class NestedTag
package nested_$3
import gd "godot:godot"
import knet "godot:kit/net"

Aim :: struct {
	sens: f32 \`gd:"$tag"\`,
}
NestedTag :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 \`gd:"replicate"\`,
	aim:    Aim,
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
nestedtag_hit :: proc(self: ^NestedTag, n: i32) -> bool { self.hp -= n; return true }
ODIN
	local out rc
	out="$("$SGEN" "$nd" -godot:"$ROOT" 2>&1)"
	rc=$?
	[[ $rc -ne 0 ]] || fail "nested gd:\"$tag\" must fail the build (it was silently accepted before the walks merged)"
	echo "$out" | has "$want" || fail "nested gd:\"$tag\" errored, but not with $want — got: $out"
	# The diagnostic must name the full ACCESS PATH, not the leaf: the whole
	# point is that you can find the tag inside the block it lives in.
	echo "$out" | has "NestedTag.aim.sens" || fail "nested tag error must name the path NestedTag.aim.sens — got: $out"
}
nested_tag_must_fail 'export,rnage=0:100' 'did you mean `range`' spell
nested_tag_must_fail 'export,multiline=true' 'takes no value' arity
nested_tag_must_fail 'onready=' 'needs a node path' onready

# ---- fixture 17: `entity=` LEADS the tag — for EVERY kind, not just export ---
# The trailing-`entity=` refusal used to live inside the export arm, so the rule
# stopped applying the moment another token led: `gd:"backup,entity=M:1"` went
# to an arm that never looks past specs[0] and was accepted SILENTLY (verified
# against the pre-merge binary) — an entity id that folds into NET_FINGERPRINT
# and mints a factory row, written down and read by nothing. The check now runs
# once for all kinds, before the dispatch.
ent="$work/entlead"
mkdir -p "$ent"
entity_trailing_must_fail() {
	cat >"$ent/f.odin" <<ODIN
//gd:extends Node
//gd:class EntLead
package entlead
import gd "godot:godot"
import knet "godot:kit/net"
import kboot "godot:kit/boot"

Blk :: struct { $2 }
EntLead :: struct {
	owner:  gd.Node,
	boot:   kboot.Boot,
	net_id: knet.Net_Id,
	$1
	blk:    Blk,
}
ODIN
	local out rc
	out="$("$SGEN" "$ent" -godot:"$ROOT" 2>&1)"
	rc=$?
	[[ $rc -ne 0 ]] || fail "$3: a trailing \`entity=\` must fail the build whatever token leads"
	echo "$out" | has "$4" || fail "$3: wrong diagnostic — got: $out"
}
entity_trailing_must_fail 'hp: i32 `gd:"backup,entity=M:1"`,' 'x: i32,' \
	'top-level backup' 'is a WIRE declaration'
entity_trailing_must_fail 'x: i32,' 'h: i32 `gd:"backup,entity=M:1"`,' \
	'nested backup' "declares on the class's OWN scene field"

# ---- fixture 18: the policy TABLE is honored — its Refuse rows still refuse ---
# The per-context policy is decl.FIELD_POLICY now (a decl.Field_Site keyed
# table), consulted once at the top of walk_tagged_field. check_field_policy
# proves every token has a WELL-FORMED row (it fails scriptgen's own build if
# not, which is why there is no fixture for it — a hole cannot produce a working
# binary). This fixture proves the other half: that the gate HONORS the rows —
# the two refusals the table owns that fixtures 16/17 don't already cover, each
# with the exact reason string the table carries, so a row silently losing its
# effect (or its wording) is caught here.
pol="$work/policy"
mkdir -p "$pol"
policy_nested_must_fail() {
	cat >"$pol/f.odin" <<ODIN
//gd:extends Node
//gd:class PolT
package policy
import gd "godot:godot"
import knet "godot:kit/net"
import kboot "godot:kit/boot"
import ksess "godot:kit/session"

Blk :: struct { $1 }
PolT :: struct {
	owner:  gd.Node,
	boot:   kboot.Boot,
	ses:    ksess.Session,
	net_id: knet.Net_Id,
	blk:    Blk,
}
ODIN
	local out rc
	out="$("$SGEN" "$pol" -godot:"$ROOT" 2>&1)"
	rc=$?
	[[ $rc -ne 0 ]] || fail "$2: a nested \`$3\` must be refused by the policy gate"
	echo "$out" | has "$4" || fail "$2: wrong diagnostic (the table's reason string drifted?) — got: $out"
	echo "$out" | has "PolT.blk" || fail "$2: refusal must name the nested path PolT.blk.* — got: $out"
}
policy_nested_must_fail 'p: ksess.Session `gd:"profile=Loadout"`,' \
	'nested profile=' 'profile=' 'silently never installs'
policy_nested_must_fail 'a: knet.Angle `gd:"manual"`,' \
	'nested manual' 'manual' 'silently skips the whole sub-block'

# ---- fixture 19: the map_variant seam is DELIBERATE — nested type-shape is the ---
# runtime's job, not scriptgen's. export/onready are Reflect-home tokens; the
# runtime reflection walk type-checks them at every depth and drops a bad one
# with a loud record_error at boot. So scriptgen runs the TYPE-shape check at top
# level only. This is a DECISION, not an oversight (see parse.odin's Tagged_Field
# seam note): widening it would false-positive on foreign-package bundle types,
# which map_variant (gd.-only) cannot classify but the runtime's typeid check
# resolves. This fixture is that decision's teeth — the same tag+type ERRORS at
# top level and is ACCEPTED nested. Flip either half and someone changed the
# seam without meaning to.
seam="$work/seam"
mkdir -p "$seam"
# nested: a type map_variant cannot classify, exported inside a block — ACCEPTED
# (deferred to the runtime), byte-for-byte the case a naive widening would break.
cat >"$seam/f.odin" <<'ODIN'
//gd:extends Node
//gd:class SeamT
package seam
import gd "godot:godot"
import knet "godot:kit/net"

Gadget :: struct { x: i32 }
Blk :: struct {
	g: Gadget `gd:"export"`,
}
SeamT :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
	blk:    Blk,
}
ODIN
"$SGEN" "$seam" -godot:"$ROOT" >/dev/null 2>&1 \
	|| fail "a nested export of a map_variant-unclassifiable type must be ACCEPTED (type-shape is the runtime's job at depth) — widening the seam broke this"
# top level: the identical tag+type — ERRORS "unsupported type" (scriptgen owns
# the top-level type check).
cat >"$seam/f.odin" <<'ODIN'
//gd:extends Node
//gd:class SeamT
package seam
import gd "godot:godot"
import knet "godot:kit/net"

Gadget :: struct { x: i32 }
SeamT :: struct {
	owner:  gd.Node,
	net_id: knet.Net_Id,
	hp:     i32 `gd:"replicate"`,
	g:      Gadget `gd:"export"`,
}
ODIN
out="$("$SGEN" "$seam" -godot:"$ROOT" 2>&1)"
[[ $? -ne 0 ]] || fail "a TOP-LEVEL export of an unsupported type must still error — the seam is asymmetric by design"
echo "$out" | has "unsupported type" || fail "top-level unsupported export must say so — got: $out"

# ---- fixture 20: a predicted quat GLIDES its correction, on every lane --------
# present.odin's render-error glide grew a .Quat arm (error as a rotation delta,
# eased toward identity, re-applied), so `gd:"predict,interp"` on a quaternion is
# now a first-class predicted rotation — no longer refused. All four lane/interp
# combinations that carry a quaternion must build; the unit glide behaviour is
# pinned in kitsim (predicted_quat_glides_its_correction).
qpin="$work/quatpin"
mkdir -p "$qpin"
quat_lane() {
	cat >"$qpin/f.odin" <<ODIN
//gd:extends Node3D
//gd:class QuatPin
package quatpin
import gd "godot:godot"
import knet "godot:kit/net"

QuatPin :: struct {
	owner:  gd.Node3d,
	net_id: knet.Net_Id,
	rot:    gd.Quaternion \`gd:"$1"\`,
}
ODIN
	"$SGEN" "$qpin" -godot:"$ROOT" >/dev/null 2>&1
}
quat_lane 'predict,interp' || fail "gd:\"predict,interp\" on a quat must be ACCEPTED — the sim lane glides predicted rotations now"
quat_lane 'predict' || fail "gd:\"predict\" (no interp) on a quat must be ACCEPTED — a non-interp predicted field snaps by design"
quat_lane 'owner' || fail "gd:\"owner\" on a quat must be ACCEPTED — owner-streamed quats glide (quat_nlerp)"
quat_lane 'replicate,interp' || fail "gd:\"replicate,interp\" on a quat must be ACCEPTED — delta-lane quats glide (quat_nlerp)"

# ---- fixture 21: a gd-tagged BUNDLE from res://shared/ names its limitation ---
# A shared package (the read-only vocabulary tree every module may import) is NOT a
# bundle source: nested resolution reaches the module's own tree and godot: collections
# only. Embedding a tagged struct from shared/ must be a COMPREHENSIBLE error naming the
# limitation — never a crash and never a silently dropped replicate field. Supporting it
# for real is out of scope; being quiet about it is the bug this pins.
shb="$work/sharedbundle"
mkdir -p "$shb/scripts" "$shb/shared/ids"
cat >"$shb/shared/ids/ids.odin" <<'ODIN'
package shb_ids
Bundle :: struct { hp: i32 `gd:"replicate"` }
ODIN
cat >"$shb/scripts/hero.odin" <<'ODIN'
//gd:extends Node
//gd:class ShHero
package shb_main
import gd "godot:godot"
import knet "godot:kit/net"
import ids "../shared/ids"

ShHero :: struct {
	owner:   gd.Node,
	net_id:  knet.Net_Id,
	using b: ids.Bundle,
}
ODIN
out="$("$SGEN" "$shb/scripts" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a gd-tagged bundle embedded from res://shared/ must fail the build, not drop the field"
grep -qF -- 'comes from the SHARED package' <<<"$out" || fail "the shared-bundle error must name the shared tree: $out"
grep -qF -- 'ShHero.b' <<<"$out" || fail "the shared-bundle error must name the offending field ShHero.b: $out"
[ -z "$(find "$shb/scripts" -name '*.gen.odin' -print -quit)" ] || fail "the refused shared-bundle tree still left generated code"

# ---- fixture: object exports — typed handles derive the resource hint, ------
# hint-less erased/node handles refuse. The hint is load-bearing (it switches
# on inst_set's refcount hold); a hint-less object export dangles after scene
# load, so the build must either derive the class or stop.
oex="$work/oex"
mkdir -p "$oex"
cat >"$oex/shooter.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Shooter
package oex
import gd "godot:godot"

Shooter :: struct {
	owner:        gd.Node,
	bullet_scene: gd.Packed_Scene `gd:"export"`,                      // typed -> derived hint
	portrait:     gd.Object       `gd:"export,resource=Texture2D"`,   // explicit -> untouched
}
ODIN
if ! "$SGEN" "$oex" -godot:"$ROOT" >/dev/null 2>&1; then fail "typed resource-handle export must NOT error"; fi
grep -q 'resource_class = "PackedScene"' "$oex/odin_godot_scripts.gen.odin" || fail "typed gd.Packed_Scene export must derive resource_class=PackedScene in Field_Meta"
grep -q 'resource_class = "Texture2D"' "$oex/odin_godot_scripts.gen.odin" && fail "an explicit resource= spec must not ALSO synthesize resource_class"

oerase="$work/oerase"
mkdir -p "$oerase"
cat >"$oerase/erased.odin" <<'ODIN'
//gd:extends Node
//gd:class Erased
package oerase
import gd "godot:godot"

Erased :: struct {
	owner: gd.Node,
	thing: gd.Object `gd:"export"`,   // type-erased AND hint-less: refuse
}
ODIN
out="$("$SGEN" "$oerase" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a hint-less gd.Object export must fail the build (it dangles after scene load)"
grep -qF -- 'resource=<Class>' <<<"$out" || fail "the erased-object error must point at resource=<Class>: $out"

onode="$work/onode"
mkdir -p "$onode"
cat >"$onode/noder.odin" <<'ODIN'
//gd:extends Node
//gd:class Noder
package onode
import gd "godot:godot"

Noder :: struct {
	owner: gd.Node,
	buddy: gd.Node2d `gd:"export"`,   // a NODE is not an Inspector resource: refuse
}
ODIN
out="$("$SGEN" "$onode" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "an exported node handle must fail the build"
grep -qF -- 'onready=' <<<"$out" || fail "the node-handle error must point at onready=: $out"

# ---- script-resolving onready (`buddy: ^Buddy `gd:"onready=..."``) ----------
# Happy path: the pointee is a script struct declared in a file that sorts AFTER the
# referencing one — resolve_onready_scripts must validate module-wide, not parse-order.
oscript="$work/oscript"
mkdir -p "$oscript"
cat >"$oscript/a_leader.odin" <<'ODIN'
//gd:extends Node
//gd:class Leader
package oscript
import gd "godot:godot"

Leader :: struct {
	owner: gd.Node,
	buddy: ^Buddy `gd:"onready=Allies/Buddy"`,
	spot:  gd.Node2d `gd:"onready=Spot"`,       // a plain handle rides beside it
	cards: [3]gd.Node2d `gd:"onready=Deck/Card%d"`, // array form: %d template
	squad: [2]^Buddy `gd:"onready=Squad%d"`,        // array of SCRIPT refs
	hud:   gd.Node2d `gd:"onready=%Hud"`,           // scene-unique name
	dock:  ^Buddy `gd:"onready=%dock"`,             // unique name starting with 'd' (NOT a template)
	slots: [2]gd.Node2d `gd:"onready=%dock/Slot%d"`, // unique prefix + mid-name template
}
ODIN
cat >"$oscript/z_buddy.odin" <<'ODIN'
//gd:extends Node
//gd:class Buddy
package oscript
import gd "godot:godot"

Buddy :: struct {
	owner: gd.Node,
	hp:    i32 `gd:"export"`,
}
ODIN
"$SGEN" "$oscript" -godot:"$ROOT" >/dev/null 2>&1 || fail "a ^ScriptStruct onready must build (target declared in a later file)"

# Refuse: a pointer to a NON-script struct — silently accepting it used to hand the
# field a raw node pointer reinterpreted as ^T.
obad="$work/obad"
mkdir -p "$obad"
cat >"$obad/bad.odin" <<'ODIN'
//gd:extends Node
//gd:class BadRef
package obad
import gd "godot:godot"

Plain :: struct { x: int }

BadRef :: struct {
	owner: gd.Node,
	oops:  ^Plain `gd:"onready=Nope"`,
}
ODIN
out="$("$SGEN" "$obad" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a ^non-script onready must fail the build"
grep -qF -- 'not a script struct' <<<"$out" || fail "the ^non-script error must name the problem: $out"

# Array-onready template contract: array without %d, %d on a scalar, a stray '%'
# inside a name, and an array whose only "%d" bytes are a unique-name marker — refused.
oarr="$work/oarr"
mkdir -p "$oarr"
cat >"$oarr/arr.odin" <<'ODIN'
//gd:extends Node
//gd:class ArrBad
package oarr
import gd "godot:godot"

ArrBad :: struct {
	owner:  gd.Node,
	cards:  [3]gd.Node2d `gd:"onready=Deck/Card"`,
	scalar: gd.Node2d `gd:"onready=Deck/Card%d"`,
	stray:  gd.Node2d `gd:"onready=Deck/Ca%rd"`,
	umark:  [2]gd.Node2d `gd:"onready=%dock"`,
}
ODIN
out="$("$SGEN" "$oarr" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "array-onready template violations must fail the build"
grep -qF -- 'needs exactly one mid-name `%d`' <<<"$out" || fail "missing-template error absent: $out"
grep -qF -- "for FIXED-ARRAY fields" <<<"$out" || fail "template-on-scalar error absent: $out"
grep -qF -- "ArrBad.stray" <<<"$out" || fail "stray mid-name %% must be refused: $out"
grep -qF -- "ArrBad.umark" <<<"$out" || fail "array with only a unique marker must be refused: $out"

# ---- path-qualified gd_connect (`@(gd_connect="Path/To/Node:signal")`) ------
oconn="$work/oconn"
mkdir -p "$oconn"
cat >"$oconn/listener.odin" <<'ODIN'
//gd:extends Node
//gd:class Listener
//gd:group sentries watchers
package oconn
import gd "godot:godot"

Listener :: struct {
	owner: gd.Node,
}

@(gd_method, gd_connect = "Turret/Barrel:fired")
listener_on_fired :: proc(self: ^Listener) {}

@(gd_method, gd_connect = "area_entered")
listener_on_area :: proc(self: ^Listener) {}

@(gd_method, gd_connect = "Row/Btn%d:pressed")
listener_on_btn :: proc(self: ^Listener, idx: gd.Int) {}

@(gd_method, gd_connect = "%SavePanel:saved")
listener_on_saved :: proc(self: ^Listener) {}

@(gd_method, gd_connect = "%dock:docked")
listener_on_dock :: proc(self: ^Listener) {}
ODIN
"$SGEN" "$oconn" -godot:"$ROOT" >/dev/null 2>&1 || fail "path-qualified gd_connect must build"
cgen="$oconn/odin_godot_scripts.gen.odin"
grep -qF -- '{signal = "fired", method = "on_fired", path = "Turret/Barrel"}' "$cgen" || fail "path-qualified connection row missing/wrong"
grep -qF -- '{signal = "area_entered", method = "on_area"}' "$cgen" || fail "plain connection row must stay path-less"
grep -qF -- '_listener_groups := [?]cstring {"sentries", "watchers"}' "$cgen" || fail "//gd:group table missing/wrong"
grep -qF -- 'groups = raw_data(_listener_groups[:])' "$cgen" || fail "//gd:group Class_Info wiring missing"
grep -qF -- '{signal = "pressed", method = "on_btn", path = "Row/Btn%d", indexed = true}' "$cgen" || fail "indexed connection row missing/wrong"
grep -qF -- '{signal = "saved", method = "on_saved", path = "%SavePanel"}' "$cgen" || fail "scene-unique connection row missing/wrong"
grep -qF -- '{signal = "docked", method = "on_dock", path = "%dock"}' "$cgen" || fail "a %d-prefixed unique name must stay a plain (non-indexed) row"

# Refuse the malformed forms loudly: empty path, empty/garbage signal.
obadc="$work/obadc"
mkdir -p "$obadc"
cat >"$obadc/badc.odin" <<'ODIN'
//gd:extends Node
//gd:class BadConn
package obadc
import gd "godot:godot"

BadConn :: struct {
	owner: gd.Node,
}

@(gd_method, gd_connect = ":fired")
badconn_a :: proc(self: ^BadConn) {}

@(gd_method, gd_connect = "Turret:")
badconn_b :: proc(self: ^BadConn) {}

@(gd_method, gd_connect = "Row%d/Btn%d:pressed")
badconn_c :: proc(self: ^BadConn) {}

@(gd_method, gd_connect = "Tur%ret:fired")
badconn_d :: proc(self: ^BadConn) {}
ODIN
out="$("$SGEN" "$obadc" -godot:"$ROOT" 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "malformed gd_connect forms must fail the build"
grep -qF -- "the path part before ':' is empty" <<<"$out" || fail "empty-path error missing: $out"
grep -qF -- 'is not a signal name' <<<"$out" || fail "empty-signal error missing: $out"
grep -qF -- 'only valid as ONE mid-name `%d` template' <<<"$out" || fail "double-%d error missing: $out"
grep -qF -- '"badconn_d"' <<<"$out" || fail "stray mid-name %% in a connect path must be refused: $out"

# ---- handle refusal: a ^script_struct is NOT an engine handle ----------------
# Passing a typed onready ref (a SCRIPT STRUCT pointer) where a node handle belongs
# must refuse at compile time: class handles are pointers to the opaque gd.*_Class
# structs (godot/Variant.odin), and no other pointer converts to them. If it
# compiled, the engine would read the struct as an Object and crash.
hguard="$work/handle_guard"
mkdir -p "$hguard"
cat >"$hguard/world.odin" <<'ODIN'
package handle_guard
import gd "godot:godot"

Menu :: struct {
	owner: gd.Node,
}

World :: struct {
	owner: gd.Node,
	menu:  ^Menu,
}

hide_menu :: proc (w: ^World) {
	gd.canvas_item_set_visible(w.menu, false)
}
ODIN
out="$("$ODIN" check "$hguard" -collection:godot="$ROOT" -no-entry-point 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a ^script_struct passed as a node handle must NOT compile"
grep -q "Cannot assign value 'w.menu' of type '\^Menu'" <<<"$out" || fail "handle-guard refusal shape changed: $out"
# The positive twin: the same call through the node (`.owner`) must build — so this
# pin can never rot into "fails for an unrelated reason".
cat >"$hguard/world.odin" <<'ODIN'
package handle_guard
import gd "godot:godot"

Menu :: struct {
	owner: gd.Control,
}

World :: struct {
	owner: gd.Node,
	menu:  ^Menu,
}

hide_menu :: proc (w: ^World) {
	gd.canvas_item_set_visible(w.menu.owner, false)
}
ODIN
"$ODIN" check "$hguard" -collection:godot="$ROOT" -no-entry-point >/dev/null 2>&1 || fail "the .owner spelling must compile (handle family broke)"

# ---- wrong-class refusal: a handle converts only to its own class or a base ----
# A base handle (gd.Node) where a derived class (CanvasItem) is required must not
# compile: a gd.canvas_item_* call on a plain Node reaches into an object that is
# not a CanvasItem.
wclass="$work/wrong_class"
mkdir -p "$wclass"
cat >"$wclass/world.odin" <<'ODIN'
package wrong_class
import gd "godot:godot"

Menu :: struct {
	owner: gd.Node,
}

hide_menu :: proc (m: ^Menu) {
	gd.canvas_item_set_visible(m.owner, false)
}
ODIN
out="$("$ODIN" check "$wclass" -collection:godot="$ROOT" -no-entry-point 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "a gd.Node passed where gd.Canvas_Item is required must NOT compile"
grep -q "Cannot assign value 'm.owner' of type '\^Node_Class' to '\^Canvas_Item_Class'" <<<"$out" || fail "wrong-class refusal shape changed: $out"
# The positive twin: a derived handle (gd.Control) passes where its base is required.
sed -i.bak 's/owner: gd.Node,/owner: gd.Control,/' "$wclass/world.odin" && rm -f "$wclass/world.odin.bak"
"$ODIN" check "$wclass" -collection:godot="$ROOT" -no-entry-point >/dev/null 2>&1 || fail "a derived handle must convert to its base handle"

# ---- cast_class: casts along one branch of the class hierarchy only -----------
# gd.cast_class downcasts or upcasts between related classes; a cast between
# unrelated classes (Label and Node2d share only Canvas_Item) does not compile.
ccast="$work/cast_class"
mkdir -p "$ccast"
cat >"$ccast/cast.odin" <<'ODIN'
package cast_class_pin
import gd "godot:godot"

along :: proc "contextless" (node: gd.Node, sprite: gd.Sprite2d) -> bool {
	_, down := gd.cast_class(node, gd.Label)
	_, up := gd.cast_class(sprite, gd.Node)
	_, root := gd.cast_class(node, gd.Object)
	return down && up && root
}
ODIN
"$ODIN" check "$ccast" -collection:godot="$ROOT" -no-entry-point >/dev/null 2>&1 || fail "cast_class along the hierarchy must compile"
cat >>"$ccast/cast.odin" <<'ODIN'

across :: proc "contextless" (label: gd.Label) -> bool {
	_, ok := gd.cast_class(label, gd.Node2d)
	return ok
}
ODIN
out="$("$ODIN" check "$ccast" -collection:godot="$ROOT" -no-entry-point 2>&1)"
rc=$?
[[ $rc -ne 0 ]] || fail "cast_class between unrelated classes must NOT compile"
grep -q "where' clause evaluated to false" <<<"$out" || fail "cast_class refusal shape changed: $out"

# ---- class-handle getters: get= on an exported resource handle ---------------
# The generated getter wrapper asserts that the getter returns the export's class
# handle or a derived class handle. A scalar, an unrelated class or a base class
# (which may hold a different resource) stops the build with the assertion.
tgetter="$work/typed_getter"
mkdir -p "$tgetter"
for ret in "gd.Texture2d|ok" "gd.Image_Texture|ok" "i64|bad" "gd.Mesh|bad" "gd.Resource|bad"; do
	ret_type="${ret%%|*}"
	expect="${ret##*|}"
	ret_value="nil"
	[[ "$ret_type" == "i64" ]] && ret_value="0"
	cat >"$tgetter/skin.odin" <<ODIN
//gd:extends Node
//gd:class Skin
package typed_getter
import gd "godot:godot"

Skin :: struct {
	owner:   gd.Node,
	texture: gd.Texture2d \`gd:"export,get=skin_get_texture"\`,
}

skin_get_texture :: proc(self: ^Skin) -> $ret_type {
	return $ret_value
}
ODIN
	"$SGEN" "$tgetter" -godot:"$ROOT" >"$work/typed-getter.log" 2>&1 || fail "typed getter fixture generation ($ret_type): $(cat "$work/typed-getter.log")"
	grep -q '_skin_get_texture' "$tgetter/odin_godot_scripts.gen.odin" || fail "typed getter wrapper missing ($ret_type)"
	out="$("$ODIN" check "$tgetter" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method 2>&1)"
	rc=$?
	if [[ "$expect" == ok ]]; then
		[[ $rc -eq 0 ]] || fail "getter returning $ret_type for a gd.Texture2d export must compile: $out"
	else
		[[ $rc -ne 0 ]] || fail "getter returning $ret_type for a gd.Texture2d export must NOT compile"
		grep -q "getter must return the export's class handle or a derived class handle" <<<"$out" || fail "typed getter refusal shape changed ($ret_type): $out"
	fi
done

# Method value ownership is explicit and survives the composed-method path.
mv="$work/method_values"
mkdir -p "$mv"
cat >"$mv/value.odin" <<'ODIN'
//gd:extends Node
//gd:class Values
package method_values
import gd "godot:godot"
Block :: struct {n:int}
@(gd_method="owned_return")
block_title :: proc(self:^Block)->gd.String {return gd.new_string_odin("block")}
Values :: struct {owner:gd.Node,part:Block}
@(gd_method)
values_echo :: proc(self:^Values,value:string)->string {return value}
@(gd_method="owned_return")
values_clone :: proc(self:^Values,value:gd.Array)->gd.Array {return gd.new_array_array(value)}
ODIN
"$SGEN" "$mv" -godot:"$ROOT" >"$work/method-values.log" 2>&1 || fail "method value fixture generation"
"$ODIN" check "$mv" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method || fail "method value fixture compilation"
grep -q 'defer _destroy_r' "$mv/odin_godot_scripts.gen.odin" || fail "owned return destructor missing"
grep -q 'defer _destroy_a0' "$mv/odin_godot_scripts.gen.odin" || fail "borrowed argument destructor missing"
grep -q 'block_title(&self.part)' "$mv/odin_godot_scripts.gen.odin" || fail "composed return route missing"
for invalid in typo scalar node native dynamic variant borrowed; do
 cat >"$mv/value.odin" <<'ODIN'
//gd:extends Node
//gd:class Values
package method_values
import gd "godot:godot"
Values :: struct {owner:gd.Node}
ODIN
 case "$invalid" in
  typo) echo '@(gd_method="typo") values_bad :: proc(self:^Values) {}' >>"$mv/value.odin" ;;
  borrowed) echo '@(gd_method="borrowed_args") values_bad :: proc(self:^Values) {}' >>"$mv/value.odin" ;;
  scalar) echo '@(gd_method="owned_return") values_bad :: proc(self:^Values)->i64 {return 1}' >>"$mv/value.odin" ;;
  node) echo '@(gd_method="owned_return") values_bad :: proc(self:^Values)->gd.Node {return self.owner}' >>"$mv/value.odin" ;;
  native) echo '@(gd_method="owned_return") values_bad :: proc(self:^Values)->string {return "text"}' >>"$mv/value.odin" ;;
  variant) echo '@(gd_method) values_bad :: proc(self:^Values)->gd.Variant {return {}}' >>"$mv/value.odin" ;;
  dynamic) echo '@(gd_method=123) values_bad :: proc(self:^Values) {}' >>"$mv/value.odin" ;;
 esac
 if "$SGEN" "$mv" -godot:"$ROOT" >"$work/method-$invalid.log" 2>&1; then fail "invalid method ownership $invalid accepted"; fi
 grep -q 'method.*values_bad' "$work/method-$invalid.log" || fail "missing ownership diagnostic for $invalid"
done
cat >"$mv/value.odin" <<'ODIN'
//gd:extends Node
//gd:class Values
package method_values
import gd "godot:godot"
Values :: struct {owner:gd.Node,text:string `gd:"export"`}
ODIN
if "$SGEN" "$mv" -godot:"$ROOT" >"$work/native-export.log" 2>&1; then fail "native string export accepted incompatible storage"; fi
grep -q 'native string exports' "$work/native-export.log" || fail "missing native string export diagnostic"

# Odin type names and their generated snake-case API must agree. Cover the Kit
# command path, Godot lifecycle/method/signal bindings, and the Replay descriptor.
names="$work/odin_names"
mkdir -p "$names"
cat >"$names/player.odin" <<'ODIN'
//gd:extends Node
package odin_names
import gd "godot:godot"
import knet "godot:kit/net"
Player_Controller :: struct {
	owner: gd.Node,
	net_id: knet.Net_Id,
	hp: i32 `gd:"replicate"`,
	changed: gd.Signal1(i64),
}
player_controller_ready :: proc(self: ^Player_Controller) {}
@(gd_method)
player_controller_add :: proc(self: ^Player_Controller, amount: i64) -> i64 {return amount}
@(gd_command)
player_controller_heal :: proc(self: ^Player_Controller, amount: i32) -> bool {
	self.hp += amount
	return true
}
ODIN
cat >"$names/view.odin" <<'ODIN'
//gd:extends Node2D
//gd:replay_view value=value,present=hud_view_present
package odin_names
import gd "godot:godot"
HUD_View :: struct {owner: gd.Node2d, value: u8}
hud_view_ready :: proc(self: ^HUD_View) {}
hud_view_present :: proc(self: ^HUD_View, value: u8) {self.value = value}
ODIN
cat >"$names/camel.odin" <<'ODIN'
//gd:extends Node
package odin_names
import gd "godot:godot"
HttpServer :: struct {owner: gd.Node}
http_server_ready :: proc(self: ^HttpServer) {}
ODIN
cat >"$names/acronym.odin" <<'ODIN'
//gd:extends Node
package odin_names
import gd "godot:godot"
HTTPServer :: struct {owner: gd.Node}
http_server_ready :: proc(self: ^HTTPServer) {}
ODIN
# PascalCase compatibility is checked independently because both spellings
# intentionally produce the same generated symbol prefix.
mv "$names/acronym.odin" "$work/acronym.odin"
"$SGEN" "$names" -godot:"$ROOT" >"$work/odin-names.log" 2>&1 || fail "Odin naming fixture generation"
ngen="$names/odin_godot_scripts.gen.odin"
for expected in \
	'player_controller_heal_cmd :: proc' \
	'player_controller_emit_changed :: proc' \
	'name = "add", trampoline = _player_controller_m_add' \
	'ready = _player_controller_lc_ready' \
	'hud_view_replay_binding :: proc' \
	'ready = _hud_view_lc_ready' \
	'ready = _http_server_lc_ready'; do
	grep -qF "$expected" "$ngen" || fail "missing canonical Odin name: $expected"
done
"$ODIN" check "$names" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command || fail "Odin naming fixture compilation"
"$ODIN" check "$names" -collection:godot="$ROOT" -target:freestanding_wasm32 -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command || fail "Odin naming fixture WASM compilation"
mv "$names/camel.odin" "$work/camel.odin"
mv "$work/acronym.odin" "$names/acronym.odin"
"$SGEN" "$names" -godot:"$ROOT" >"$work/odin-acronym.log" 2>&1 || fail "acronym naming fixture generation"
grep -qF 'ready = _http_server_lc_ready' "$ngen" || fail "acronym runs must form one word"
"$ODIN" check "$names" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command || fail "acronym naming fixture compilation"
mv "$work/camel.odin" "$names/camel.odin"
if "$SGEN" "$names" -godot:"$ROOT" >"$work/odin-name-collision.log" 2>&1; then
	fail "script types with the same generated prefix were accepted"
fi
grep -qF 'generate the same snake_case prefix "http_server"' "$work/odin-name-collision.log" \
	|| fail "generated-prefix collision must name the conflicting prefix"

# Former per-capital prefixes fail with a migration instead of silently losing
# their lifecycle or changing the exposed Godot method name.
legacy_names="$work/legacy_names"
mkdir -p "$legacy_names"
for suffix in ready add; do
	cat >"$legacy_names/server.odin" <<'ODIN'
//gd:extends Node
package legacy_names
import gd "godot:godot"
HTTP_Server :: struct {owner: gd.Node}
ODIN
	if [[ "$suffix" == add ]]; then printf '@(gd_method)\n' >>"$legacy_names/server.odin"; fi
	printf 'h_t_t_p__server_%s :: proc(self: ^HTTP_Server) {}\n' "$suffix" >>"$legacy_names/server.odin"
	if "$SGEN" "$legacy_names" -godot:"$ROOT" >"$work/legacy-$suffix.log" 2>&1; then
		fail "legacy $suffix prefix was silently accepted"
	fi
	grep -qF "HTTP_Server now uses the snake_case prefix \"http_server_\"" "$work/legacy-$suffix.log" \
		|| fail "legacy $suffix lacks a prefix migration diagnostic"
	grep -qF "http_server_$suffix" "$work/legacy-$suffix.log" \
		|| fail "legacy $suffix diagnostic lacks the corrected name"
done

# Composed components use the same prefixes as directly attached scripts.
composed_names="$work/composed_names"
composed_collection="$work/composed_collection"
python3 - "$ROOT" "$composed_collection" <<'PY'
from pathlib import Path
import sys
root, collection = map(Path, sys.argv[1:])
collection.mkdir()
for source in root.iterdir():
    if not source.name.startswith('.'):
        (collection/source.name).symlink_to(source, target_is_directory=source.is_dir())
PY
composed_blocks="$composed_collection/naming_blocks"
mkdir -p "$composed_names" "$composed_blocks"
cat >"$composed_blocks/block.odin" <<'ODIN'
package composed_blocks
HTTP_Server :: struct {value: i32 `gd:"replicate"`}
@(gd_method)
http_server_title :: proc(self: ^HTTP_Server) -> i64 {return i64(self.value)}
@(gd_command)
http_server_add :: proc(self: ^HTTP_Server, amount: i32) -> bool {
	self.value += amount
	return true
}
ODIN
cat >"$composed_names/player.odin" <<'ODIN'
//gd:extends Node
package composed_names
import gd "godot:godot"
import knet "godot:kit/net"
import blocks "godot:naming_blocks"
Player :: struct {owner: gd.Node, net_id: knet.Net_Id, server: blocks.HTTP_Server}
ODIN
"$SGEN" "$composed_names" -godot:"$composed_collection" >"$work/composed-names.log" 2>&1 || { cat "$work/composed-names.log"; fail "composed Odin naming fixture generation"; }
cngen="$composed_names/odin_godot_scripts.gen.odin"
grep -qF 'name = "server_title"' "$cngen" || fail "composed method did not strip its Ada_Case prefix"
grep -qF 'player_server_add_cmd :: proc' "$cngen" || fail "composed command did not strip its Ada_Case prefix"
"$ODIN" check "$composed_names" -collection:godot="$composed_collection" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command || fail "composed Odin naming fixture compilation"
"$ODIN" check "$composed_names" -collection:godot="$composed_collection" -target:freestanding_wasm32 -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command || fail "composed Odin naming fixture WASM compilation"
for verb in title add; do
	python3 - "$composed_blocks/block.odin" "$verb" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace('h_t_t_p__server_', 'http_server_')
s = s.replace('http_server_' + sys.argv[2], 'h_t_t_p__server_' + sys.argv[2])
p.write_text(s)
PY
	if "$SGEN" "$composed_names" -godot:"$composed_collection" >"$work/composed-legacy-$verb.log" 2>&1; then
		fail "legacy composed $verb prefix was silently accepted"
	fi
	grep -qF 'HTTP_Server now uses the snake_case prefix "http_server_"' "$work/composed-legacy-$verb.log" \
		|| fail "legacy composed $verb lacks a prefix migration diagnostic"
done

# A predicted callback must not receive authority-owned cross-entity state.
authority_rule="$work/authority-rule"
mkdir -p "$authority_rule"
sed 's/thing_bump :: proc(self: \^Thing, n:/thing_bump :: proc(self: ^Thing, game: ^Thing, n:/' "$sp/thing.odin" > "$authority_rule/thing.odin"
if "$SGEN" "$authority_rule" -godot:"$ROOT" >"$work/authority-rule.log" 2>&1; then
    fail "predicted command was allowed an authority game pointer"
fi
grep -q 'requires a non-predicted authority decision' "$work/authority-rule.log" || fail "missing authority-decision diagnostic"

interaction="$work/interaction"
mkdir "$interaction"
cat >"$interaction/use.odin" <<'ODIN'
//gd:extends Node
//gd:class Thing
package interactions
import gd "godot:godot"
import knet "godot:kit/net"
Thing :: struct {
    owner: gd.Node,
    net_id: knet.Net_Id,
    revision: u32 `gd:"replicate"`,
}
@(gd_command = knet.ACTION_ANY_SEAT, gd_interaction = "revision=revision,advance")
thing_use :: proc(self: ^Thing, game: ^Thing) -> bool {return true}
ODIN
"$SGEN" "$interaction" -godot:"$ROOT" >"$work/interaction.log" 2>&1 || fail "revision-only interaction"
grep -q 'interaction-v1 revision=' "$interaction/odin_godot_guard.gen.odin" || fail "missing interaction wire contract"
original_schema=$(grep '^NET_ABI_FINGERPRINT ::' "$interaction/odin_godot_guard.gen.odin")
cp "$interaction/use.odin" "$work/advance-rule"
sed 's/revision=revision,advance/revision=revision/' "$work/advance-rule" >"$interaction/use.odin"
"$SGEN" "$interaction" -godot:"$ROOT" >"$work/observe-revision.log" 2>&1 || fail "externally advanced revision"
observed_schema=$(grep '^NET_ABI_FINGERPRINT ::' "$interaction/odin_godot_guard.gen.odin")
[[ "$original_schema" != "$observed_schema" ]] || fail "changing revision semantics kept the wire fingerprint"
mv "$work/advance-rule" "$interaction/use.odin"
for bad in 'revision=missing' 'advance' 'origin=reader' 'revision=revision,revision=revision'; do
    sed "s/revision=revision,advance/$bad/" "$interaction/use.odin" >"$work/invalid-use"
    cp "$interaction/use.odin" "$work/valid-use"
    cp "$work/invalid-use" "$interaction/use.odin"
    if "$SGEN" "$interaction" -godot:"$ROOT" >"$work/invalid-interaction.log" 2>&1; then fail "accepted invalid interaction: $bad"; fi
    grep -q 'gd_interaction' "$work/invalid-interaction.log" || fail "missing interaction diagnostic"
    mv "$work/valid-use" "$interaction/use.odin"
done

# ---- generated imports follow generated code --------------------------------
# Every import in a generated file, other than the gd/gdext/rt lines every file
# carries, must be referenced by the code below it.
assert_imports_used() {
    local gen="$1" line alias
    while IFS= read -r line; do
        case "$line" in
            'import gd "godot:godot"' | 'import "godot:gdext"' | 'import rt "godot:runtime"') continue ;;
        esac
        if [[ "$line" =~ ^import\ ([A-Za-z_][A-Za-z0-9_]*)\ \" ]]; then
            alias="${BASH_REMATCH[1]}"
        elif [[ "$line" =~ ^import\ \"[^\"]*[/:]([A-Za-z_][A-Za-z0-9_]*)\"$ ]]; then
            alias="${BASH_REMATCH[1]}"
        else
            continue
        fi
        grep -v '^import ' "$gen" | has -E "(^|[^A-Za-z0-9_])${alias}\\." \
            || fail "$gen imports $alias but no generated code uses it"
    done <"$gen"
}

# A replay view's file imports godot:replay/godot as `rgd`. A plain field
# whose generic type comes from that package emits no code, so it must add no
# import: neither a second alias for the package nor anything else it mentions.
import_scope="$work/import_scope"
mkdir -p "$import_scope"
cat >"$import_scope/probe.odin" <<'ODIN'
//gd:extends Node2D
//gd:replay_view value=value,present=probe_view_present
package import_scope
import gd "godot:godot"
import rgd "godot:replay/godot"
Probe_View :: struct {
    owner: gd.Node2d,
    value: u8,
    pool:  rgd.View_Pool2(u8, u8, ^Probe_View),
}
probe_view_present :: proc(self: ^Probe_View, value: u8) {self.value = value}
ODIN
"$SGEN" "$import_scope" -godot:"$ROOT" >"$work/import-scope.log" 2>&1 \
    || { cat "$work/import-scope.log"; fail "a code-free generic field from the replay view package broke generation"; }
isgen="$import_scope/odin_godot_scripts.gen.odin"
[[ "$(grep -c '^import .*"godot:replay/godot"' "$isgen")" == 1 ]] || fail "replay view package imported more than once"
grep -q '^import rgd "godot:replay/godot"$' "$isgen" || fail "replay view package lost its rgd alias"
assert_imports_used "$isgen"
"$ODIN" check "$import_scope" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command \
    || fail "code-free generic field fixture compilation"
# A one-element array of the same pool is plain data: View_Pool2 carries no tags.
sed 's/pool:  rgd.View_Pool2/pool:  [1]rgd.View_Pool2/' "$import_scope/probe.odin" >"$work/import-scope-array"
mv "$work/import-scope-array" "$import_scope/probe.odin"
"$SGEN" "$import_scope" -godot:"$ROOT" >"$work/import-scope-array.log" 2>&1 \
    || { cat "$work/import-scope-array.log"; fail "an array of a tag-free pool was refused"; }
assert_imports_used "$isgen"

# Code that does name a fixed-alias package spells it with the fixed alias, so a
# composed method from godot:replay/godot shares the replay view's import.
# The collection overlays the real tree with one extra block in that package.
alias_collection="$work/alias_collection"
python3 - "$ROOT" "$alias_collection" replay/godot <<'PY'
from pathlib import Path
import sys
root, overlay, rel = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
source, target = root, overlay
target.mkdir()
for part in rel.parts:
    for entry in source.iterdir():
        if entry.name != part and not entry.name.startswith('.'):
            (target/entry.name).symlink_to(entry, target_is_directory=entry.is_dir())
    source, target = source/part, target/part
    target.mkdir()
for entry in source.iterdir():
    (target/entry.name).symlink_to(entry, target_is_directory=entry.is_dir())
PY
cat >"$alias_collection/replay/godot/probe_meter.odin" <<'ODIN'
package replay_godot

Probe_Meter :: struct {
    level: i32,
}

@(gd_method)
probe_meter_level :: proc(self: ^Probe_Meter) -> i64 {
    return i64(self.level)
}
ODIN
shared_alias="$work/shared_alias"
mkdir -p "$shared_alias"
cat >"$shared_alias/probe.odin" <<'ODIN'
//gd:extends Node2D
//gd:replay_view value=value,present=probe_view_present
package shared_alias
import gd "godot:godot"
import rgd "godot:replay/godot"
Probe_View :: struct {
    owner: gd.Node2d,
    value: u8,
    meter: rgd.Probe_Meter,
}
probe_view_present :: proc(self: ^Probe_View, value: u8) {self.value = value}
ODIN
"$SGEN" "$shared_alias" -godot:"$alias_collection" >"$work/shared-alias.log" 2>&1 \
    || { cat "$work/shared-alias.log"; fail "a composed method from the replay view package broke generation"; }
sagen="$shared_alias/odin_godot_scripts.gen.odin"
[[ "$(grep -c '^import .*"godot:replay/godot"' "$sagen")" == 1 ]] || fail "composed replay view package imported twice"
grep -qF '_r := rgd.probe_meter_level(&self.meter)' "$sagen" || fail "composed method does not use the fixed rgd alias"
assert_imports_used "$sagen"
"$ODIN" check "$shared_alias" -collection:godot="$alias_collection" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_command \
    || fail "shared-alias fixture compilation"

# ---- tags and signals behind a fixed array are refused ----------------------
# Neither scriptgen nor the runtime registrar walks into an array element, so a
# tagged or signal member there would silently register nothing.
array_embed="$work/array_embed"
mkdir -p "$array_embed"
cat >"$array_embed/holder.odin" <<'ODIN'
//gd:extends Node
//gd:class Holder
package array_embed
import gd "godot:godot"
Part :: struct {
    speed: f32 `gd:"export"`,
    hit:   gd.Signal0,
}
Holder :: struct {
    owner: gd.Node,
    part:  Part,
}
ODIN
"$SGEN" "$array_embed" -godot:"$ROOT" >"$work/array-plain.log" 2>&1 \
    || { cat "$work/array-plain.log"; fail "plain tagged embed must generate"; }
grep -q 'holder_emit_part_hit :: proc' "$array_embed/odin_godot_scripts.gen.odin" || fail "plain embed lost its signal helper"
sed 's/    part:  Part,/    parts: [1]Part,/' "$array_embed/holder.odin" >"$work/array-wrapped"
mv "$work/array-wrapped" "$array_embed/holder.odin"
if "$SGEN" "$array_embed" -godot:"$ROOT" >"$work/array-wrapped.log" 2>&1; then
    fail "a fixed array of a tagged struct was accepted"
fi
grep -qF 'Holder.parts: the fixed array "[1]Part" holds Part, whose `gd:"export"` field `speed` never registers' "$work/array-wrapped.log" \
    || { cat "$work/array-wrapped.log"; fail "array diagnostic must name the field, element type and first tagged member"; }
grep -qF 'Make it a plain field of type Part (one field per element), or move the tagged and signal members out of Part.' "$work/array-wrapped.log" \
    || fail "array diagnostic must say how to fix it"

# Inside an embed, through nested arrays, a signal-only element is refused too.
cat >"$array_embed/holder.odin" <<'ODIN'
//gd:extends Node
//gd:class Holder
package array_embed
import gd "godot:godot"
Pulse :: struct {
    fired: gd.Signal1(i64),
}
Rig :: struct {
    label:  u8,
    pulses: [2][3]Pulse,
}
Holder :: struct {
    owner: gd.Node,
    rig:   Rig,
}
ODIN
if "$SGEN" "$array_embed" -godot:"$ROOT" >"$work/array-nested.log" 2>&1; then
    fail "a nested fixed array of a signal struct was accepted"
fi
grep -qF 'Holder.rig.pulses: the fixed array "[2][3]Pulse" holds Pulse, whose signal field `fired` never registers' "$work/array-nested.log" \
    || { cat "$work/array-nested.log"; fail "nested array diagnostic"; }

# A generic block's `[N]T` resolves T before deciding; the member path is reported.
cat >"$array_embed/holder.odin" <<'ODIN'
//gd:extends Node
//gd:class Holder
package array_embed
import gd "godot:godot"
Deep :: struct {
    hp: i32 `gd:"backup"`,
}
Part :: struct {
    inner: Deep,
}
Pool :: struct($T: typeid) {
    count: u8,
    slots: [2]T,
}
Holder :: struct {
    owner: gd.Node,
    pool:  Pool(Part),
}
ODIN
if "$SGEN" "$array_embed" -godot:"$ROOT" >"$work/array-generic.log" 2>&1; then
    fail "a generic fixed array of a tagged struct was accepted"
fi
grep -qF 'Holder.pool.slots: the fixed array "[2]T" holds Part, whose `gd:"backup"` field `inner.hp` never registers' "$work/array-generic.log" \
    || { cat "$work/array-generic.log"; fail "generic array diagnostic"; }

# Arrays that declare nothing inside stay legal: plain data (top level and in an
# embed), an onready node array, replicated arrays, and @(gd_input) rows whose
# tags are admission rules rather than registrations.
cat >"$array_embed/holder.odin" <<'ODIN'
//gd:extends Node
//gd:class Holder
package array_embed
import gd "godot:godot"
import knet "godot:kit/net"
Sample :: struct {
    x, y: f32,
}
Bundle :: struct {
    history: [4]Sample,
    ring:    [8]f32,
}
@(gd_input)
Pad :: struct {
    move: [2]f32 `gd:"range=-1:1"`,
}
Holder :: struct {
    owner:   gd.Node,
    net_id:  knet.Net_Id,
    samples: [4]Sample,
    buttons: [3]gd.Button `gd:"onready=Row/Button%d"`,
    tail:    [4]f32 `gd:"replicate"`,
    trail:   [2]Sample `gd:"replicate"`,
    pads:    [8]Pad,
    nested:  Bundle,
}
@(gd_command = knet.ACTION_OWNER_PREDICTED)
holder_bump :: proc(self: ^Holder, n: i32) -> bool {return true}
ODIN
"$SGEN" "$array_embed" -godot:"$ROOT" >"$work/array-legal.log" 2>&1 \
    || { cat "$work/array-legal.log"; fail "tag-free, onready, replicated and input arrays must generate"; }
grep -q 'name = "tail"' "$array_embed/odin_godot_scripts.gen.odin" || fail "replicated scalar array missing"
grep -q 'name = "trail"' "$array_embed/odin_godot_scripts.gen.odin" || fail "replicated struct array missing"

# ---- the default session flow ------------------------------------------------
# A class with the standard stack (one Boot, Session and Comms) that writes no
# lobby handlers gets on_host, on_join, on_start and on_chat generated, plus a
# spawn procedure for its one `avatar` kind, a late-join handler, and a role
# switch in the generated attach. Each hand-written handler replaces only its
# own default; the role switch exists only while on_host and on_join are both
# the defaults. Errors name the fix.
#
# df_fixture DIR GAME_FIELDS GAME_CODE — a game DfGame with a Pawn entity
# (tagged by GAME_FIELDS) and a Crate entity, plus GAME_CODE after the struct.
df_fixture() {
    local dir="$1"
    rm -rf "$dir"
    mkdir -p "$dir"
    cat >"$dir/pawn.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Pawn
package df
import gd "godot:godot"
import knet "godot:kit/net"
Pawn :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    x:      f32 `gd:"owner"`,
}
ODIN
    cat >"$dir/crate.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Crate
package df
import gd "godot:godot"
import knet "godot:kit/net"
Crate :: struct {
    owner:  gd.Node2d,
    net_id: knet.Net_Id,
    load:   u8 `gd:"replicate"`,
}
ODIN
    {
        cat <<'ODIN'
//gd:extends Node2D
//gd:class DfGame
package df
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
DfGame :: struct {
    owner: gd.Node2d,
    ses:   ksess.Session,
    comms: kcomms.Comms,
    boot:  kboot.Boot,
ODIN
        printf '%s\n}\n' "$2"
        printf '%s\n' "$3"
    } >"$dir/game.odin"
}
DF_FIELDS='    pawn_scene:  ^gd.Resource `gd:"entity=Pawn:1,avatar"`,
    crate_scene: ^gd.Resource `gd:"entity=Crate:2"`,'
DF_SEATED='@(gd_hook)
pawn_seated :: proc(game: ^DfGame, self: ^Pawn, seat: knet.Player_Id) {
    self.x = f32(seat)
}'
DF_JOINED='@(gd_hook)
df_game_player_joined_then :: proc(self: ^DfGame, id: knet.Player_Id, rejoin: bool) {}'
DF_START='@(gd_method)
df_game_on_start :: proc(self: ^DfGame) {}'
dfdir="$work/defaultflow"
dfgen="$dfdir/odin_godot_scripts.gen.odin"

# Defaults generated when absent, and the generated code compiles.
df_fixture "$dfdir" "$DF_FIELDS" "$DF_SEATED"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-defaults.log" 2>&1 \
    || { cat "$work/df-defaults.log"; fail "a standard stack without lobby handlers must generate the default flow"; }
for h in on_host on_join on_start on_chat; do
    grep -q "^df_game_${h} :: proc(self: ^DfGame" "$dfgen" || fail "the default $h handler was not generated"
    grep -q "{name = \"${h}\", trampoline = _df_game_m_${h}" "$dfgen" || fail "the default $h handler is not registered"
done
grep -qF 'if kboot.boot_default_host(&self.boot) && self.boot.min_players <= 1 {' "$dfgen" \
    || fail "the default on_host must host and start a one-player game at once"
grep -qF 'kboot.boot_default_join(&self.boot)' "$dfgen" || fail "the default on_join must call kboot.boot_default_join"
# Host migration follows the setting, and a game without migration hooks still
# carries a noted succession out after its events.
grep -qF 'kboot.boot_migration_setting(&self.boot, opts.host_migration, self, kboot.Succ_Hooks{})' "$dfgen" \
    || fail "the generated attach must hand Options.host_migration to kboot.boot_migration_setting"
grep -qF 'kboot.boot_migrate_pending(&self.boot)' "$dfgen" \
    || fail "the generated pump must drain a noted succession for a game without migration hooks"
grep -qF 'for seat in kboot.boot_player_seats(&self.boot) {' "$dfgen" || fail "the default on_start must spawn every player seat"
grep -qF 'kboot.boot_default_chat(&self.boot, text)' "$dfgen" || fail "the default on_chat must call kboot.boot_default_chat"
grep -q '^df_game_spawn_avatar :: proc(self: ^DfGame, seat: knet.Player_Id) -> bool {' "$dfgen" \
    || fail "the avatar spawn procedure was not generated"
grep -qF 'ksess.session_spawn_make(self.boot.ses, PAWN_TYPE, seat)' "$dfgen" || fail "the avatar spawn must make the avatar kind"
grep -qF 'CRATE_TYPE, seat' "$dfgen" && fail "the avatar spawn must not make a kind without avatar"
grep -qF 'pawn_seated(self, cast(^Pawn)_e, seat)' "$dfgen" || fail "the avatar spawn must call pawn_seated"
grep -qF '_df_game_std_player_joined_then(self, e.id, e.rejoin)' "$dfgen" || fail "the default late join is not dispatched"
grep -qF 'kboot.boot_default_flow(&self.boot)' "$dfgen" || fail "the attach must turn on the default flow's lobby behavior"
grep -qF 'switch kboot.boot_role(&self.boot) {' "$dfgen" || fail "the attach must start the role launch setting"
grep -qF 'if kboot.boot_default_serve(&self.boot) {' "$dfgen" || fail "the serve role must start a dedicated authority"
grep -A1 -F 'if kboot.boot_default_solo(&self.boot) {' "$dfgen" | has -F 'df_game_on_start(self)' \
    || fail "the solo role must play alone and start the game at once"
grep -qF 'kboot.boot_default_watch(&self.boot)' "$dfgen" || fail "the watch role must take a spectator seat"
for p in probe_phase probe_me probe_room_code; do
    grep -q "{name = \"$p\"" "$dfgen" || fail "the session probe $p was not generated"
done
# The editor's method pickers offer the lobby handlers and roster(); the test
# probes and transport forwards stay registered but unlisted.
for m in probe_phase probe_me probe_room_code probe_pawn_count on_packet on_peer_left on_net_up on_net_down; do
    grep -E "\{name = \"$m\", .*, unlisted = true\}," "$dfgen" | has . || fail "$m must be registered unlisted"
done
for m in on_host on_join on_start on_chat roster; do
    grep -F "{name = \"$m\"," "$dfgen" | has -F "{name = \"$m\"," || fail "$m is not registered"
    grep -F "{name = \"$m\"," "$dfgen" | has -F 'unlisted' && fail "$m must stay in the method list"
done
# roster(): the session's roster as Godot data, for a GDScript listener.
grep -qF '{name = "roster", trampoline = _df_game_m_roster, return_type = .Array},' "$dfgen" \
    || fail "the roster method is not registered"
grep -A1 -F '_df_game_roster :: proc(self: ^DfGame) -> gd.Array {' "$dfgen" | has -F 'return kboot.boot_roster(&self.boot)' \
    || fail "the roster method must return kboot.boot_roster"
assert_imports_used "$dfgen"
"$ODIN" check "$dfdir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_hook \
    || fail "the default flow fixture must compile"
# A hand-written roster method wins, announced like the other yields.
df_fixture "$dfdir" "$DF_FIELDS" "$DF_SEATED
@(gd_method)
df_game_roster :: proc(self: ^DfGame) -> gd.Array { return gd.new_array_default() }"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-roster.log" 2>&1 \
    || { cat "$work/df-roster.log"; fail "a hand-written roster method must build"; }
has -F 'yielded: roster' <"$work/df-roster.log" || { cat "$work/df-roster.log"; fail "the roster method must yield to a hand-written one"; }
grep -qF '_df_game_roster ::' "$dfgen" && fail "a hand-written roster method must replace the generated one"
grep -qF '{name = "roster", trampoline = _df_game_m_roster, return_type = .Array},' "$dfgen" \
    || fail "the hand-written roster method must be registered"
df_fixture "$dfdir" "$DF_FIELDS" "$DF_SEATED"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-defaults.log" 2>&1 \
    || { cat "$work/df-defaults.log"; fail "a standard stack without lobby handlers must generate the default flow"; }
grep -qF 'settings_merge' "$dfgen" && fail "a class without a kboot.Settings field must not merge one"
grep -qF '_net_pump :: proc' "$dfgen" || fail "the default flow fixture must generate a pump"
grep -qF 'boot_emit_signals' "$dfgen" && fail "a class without a kboot.Session_Signals field must not emit session signals"

# ---- the Inspector's Session group (kboot.Settings) ----------------------------
# One direct kboot.Settings field makes the generated attach merge the scene's
# Session group into its arguments (kboot.settings_merge) before configuring the
# network or attaching Boot. The framework struct's typed scene slots derive their
# resource hint under their registered `session_*` names, as a top-level typed
# handle does. Two Settings fields are refused while the attach is generated.
df_fixture "$dfdir" "$DF_FIELDS
    session:     kboot.Settings," "$DF_SEATED"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-settings.log" 2>&1 \
    || { cat "$work/df-settings.log"; fail "a standard stack with a kboot.Settings field must build"; }
merge_at="$(grep -nF 'opts, net_cfg := kboot.settings_merge(&self.session, opts, net_cfg)' "$dfgen" | cut -d: -f1)"
configure_at="$(grep -nF 'kboot.network_configure(&self.ses, net_cfg)' "$dfgen" | cut -d: -f1)"
[[ -n "$merge_at" && -n "$configure_at" && "$merge_at" -lt "$configure_at" ]] \
    || fail "the generated attach must merge the Settings field before it configures the network"
for slot in lobby chat score; do
    grep -qF "{field = \"session_${slot}_scene\", line = 0, resource_class = \"PackedScene\"}" "$dfgen" \
        || fail "the Settings slot session_${slot}_scene must derive its PackedScene hint"
done
grep -qF 'field = "session_title"' "$dfgen" && fail "a nested export with no build-time metadata must not get a Field_Meta row"
assert_imports_used "$dfgen"
"$ODIN" check "$dfdir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_hook \
    || fail "the Settings fixture must compile"
df_fixture "$dfdir" "$DF_FIELDS
    session:     kboot.Settings,
    lobby:       kboot.Settings," "$DF_SEATED"
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-settings-two.log" 2>&1; then
    fail "two kboot.Settings fields must fail the build while the attach is generated"
fi
grep -qF 'DfGame declares 2 kboot.Settings fields, but the generated df_game_net_attach reads one Session group' "$work/df-settings-two.log" \
    || { cat "$work/df-settings-two.log"; fail "the two-Settings error must name the generated attach"; }

# ---- the session's signals (kboot.Session_Signals) ------------------------------
# One direct kboot.Session_Signals field makes the generated pump emit the node's
# session signals (kboot.boot_emit_signals) after the class's own session-event
# handlers have run for the frame's events. Each signal field is tagged
# `no_emit_helper`, so the game gets no typed emit helper for any of them: only
# the pump emits them. A class without the field emits nothing (checked on the
# default flow fixture above), and two are refused.
df_fixture "$dfdir" "$DF_FIELDS
    using signals: kboot.Session_Signals," "$DF_SEATED"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-signals.log" 2>&1 \
    || { cat "$work/df-signals.log"; fail "a standard stack with a kboot.Session_Signals field must build"; }
events_at="$(grep -nF '	df_game_events(self, events)' "$dfgen" | cut -d: -f1)"
emit_at="$(grep -nF '	kboot.boot_emit_signals(&self.boot, &self.signals, cast(gd.Node)self.owner, events)' "$dfgen" | cut -d: -f1)"
[[ -n "$events_at" && -n "$emit_at" && "$events_at" -lt "$emit_at" ]] \
    || fail "the generated pump must emit the session signals after the class's session-event handlers"
for sig in seated player_joined player_left started phase_changed; do
    grep -q "df_game_emit_${sig}" "$dfgen" && fail "the session signal $sig must not get an emit helper the game could call"
done
assert_imports_used "$dfgen"
"$ODIN" check "$dfdir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_hook \
    || fail "the Session_Signals fixture must compile"
df_fixture "$dfdir" "$DF_FIELDS
    using signals: kboot.Session_Signals,
    more:          kboot.Session_Signals," "$DF_SEATED"
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-signals-two.log" 2>&1; then
    fail "two kboot.Session_Signals fields must fail the build while the pump is generated"
fi
grep -qF 'DfGame declares 2 kboot.Session_Signals fields, but a node registers each session signal once' "$work/df-signals-two.log" \
    || { cat "$work/df-signals-two.log"; fail "the two-Session_Signals error must say why"; }

# Each hand-written handler wins individually; the role switch needs both
# connection handlers to be the defaults.
for h in on_host on_join on_start on_chat; do
    code="@(gd_method)
df_game_${h} :: proc(self: ^DfGame) {}"
    [[ "$h" == on_chat ]] && code="@(gd_method)
df_game_on_chat :: proc(self: ^DfGame, text: gd.String) {}"
    [[ "$h" == on_start ]] && code="$code
$DF_JOINED"
    df_fixture "$dfdir" "$DF_FIELDS" "$DF_SEATED
$code"
    "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-$h.log" 2>&1 \
        || { cat "$work/df-$h.log"; fail "a hand-written $h must be accepted"; }
    grep -q "scriptgen: yielded: $h" "$work/df-$h.log" && fail "a hand-written $h is the ordinary case and must not be announced"
    grep -q "^df_game_${h} :: proc" "$dfgen" && fail "a hand-written $h must suppress the generated one"
    grep -q "{name = \"${h}\", trampoline = _df_game_m_${h}" "$dfgen" || fail "the hand-written $h must stay registered"
    for other in on_host on_join on_start on_chat; do
        [[ "$other" == "$h" ]] && continue
        grep -q "^df_game_${other} :: proc(self: ^DfGame" "$dfgen" || fail "writing $h must keep the default $other"
    done
    case "$h" in
    on_host | on_join)
        grep -qF 'switch kboot.boot_role' "$dfgen" && fail "a hand-written $h must turn off the role switch"
        ;;
    *)
        grep -qF 'switch kboot.boot_role(&self.boot) {' "$dfgen" || fail "a hand-written $h must keep the role switch"
        ;;
    esac
    grep -qF 'kboot.boot_default_flow(&self.boot)' "$dfgen" || fail "a game with any default handler keeps the default lobby behavior"
    "$ODIN" check "$dfdir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_hook \
        || fail "the fixture with a hand-written $h must compile"
done
# The hand-written start is what the default host and the solo and serve roles call, and
# a declared player_joined_then replaces the default late join.
df_fixture "$dfdir" "$DF_FIELDS" "$DF_SEATED
$DF_START
$DF_JOINED"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-start.log" 2>&1 || fail "a hand-written on_start must be accepted"
grep -A1 -F 'kboot.boot_default_host(&self.boot)' "$dfgen" | has -F 'df_game_on_start(self)' \
    || fail "the default host must call the hand-written on_start"
grep -A1 -F 'kboot.boot_default_serve(&self.boot)' "$dfgen" | has -F 'df_game_on_start(self)' \
    || fail "the serve role must call the hand-written on_start"
grep -A1 -F 'kboot.boot_default_solo(&self.boot)' "$dfgen" | has -F 'df_game_on_start(self)' \
    || fail "the solo role must call the hand-written on_start"
grep -qF '_df_game_std_player_joined_then' "$dfgen" && fail "a declared player_joined_then must replace the default late join"
grep -q '^df_game_spawn_avatar :: proc' "$dfgen" || fail "the spawn procedure stays available to a hand-written start"

# All four written: no default flow in the attach.
df_fixture "$dfdir" "$DF_FIELDS" "$DF_START
$DF_JOINED
@(gd_method)
df_game_on_host :: proc(self: ^DfGame) {}
@(gd_method)
df_game_on_join :: proc(self: ^DfGame) {}
@(gd_method)
df_game_on_chat :: proc(self: ^DfGame, text: gd.String) {}"
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-none.log" 2>&1 || fail "a game writing all four handlers must be accepted"
grep -qF 'kboot.boot_default_flow' "$dfgen" && fail "a game writing all four handlers must not get the default lobby behavior"
grep -qF 'kboot.boot_role' "$dfgen" && fail "a game writing all four handlers must not get the role switch"

# A hand-written spawn procedure replaces the generated one and is what the
# default start and late join call.
df_fixture "$dfdir" "$DF_FIELDS" 'df_game_spawn_avatar :: proc(self: ^DfGame, seat: knet.Player_Id) {}'
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-spawn.log" 2>&1 \
    || { cat "$work/df-spawn.log"; fail "a hand-written spawn procedure must be accepted"; }
grep -q "scriptgen: yielded: df_game_spawn_avatar" "$work/df-spawn.log" || fail "the hand-written spawn procedure must be announced"
grep -qF 'df_game_spawn_avatar :: proc(self: ^DfGame, seat: knet.Player_Id) -> bool' "$dfgen" \
    && fail "a hand-written spawn procedure must suppress the generated one"
grep -qF 'df_game_spawn_avatar(self, seat)' "$dfgen" || fail "the default start must call the hand-written spawn"
"$ODIN" check "$dfdir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_hook \
    || fail "the fixture with a hand-written spawn procedure must compile"

# No avatar kind: the default start only starts replicating, and there is no
# spawn procedure or late join.
df_fixture "$dfdir" '    crate_scene: ^gd.Resource `gd:"entity=Crate:2"`,' ""
"$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-noavatar.log" 2>&1 || fail "a game without an avatar kind must get the default flow"
grep -qF 'ksess.session_start_replicating(self.boot.ses)' "$dfgen" || fail "the default start must start replicating"
grep -qF 'boot_player_seats' "$dfgen" && fail "with no avatar kind the default start must spawn nothing"
grep -qF 'spawn_avatar' "$dfgen" && fail "with no avatar kind there is no spawn procedure"
grep -qF '_df_game_std_player_joined_then' "$dfgen" && fail "with no avatar kind there is no default late join"

# Errors. (1) on_start written, late joiners left to the default spawn.
df_fixture "$dfdir" "$DF_FIELDS" "$DF_START"
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-err-start.log" 2>&1; then
    fail "a hand-written on_start relying on the default late join must fail the build"
fi
grep -qF 'DfGame writes its own on_start (df_game_on_start), so the default late join would spawn players who join mid-game differently' "$work/df-err-start.log" \
    || { cat "$work/df-err-start.log"; fail "the on_start error must explain the late-join conflict"; }
grep -qF '@(gd_hook) df_game_player_joined_then :: proc(self: ^DfGame, id: knet.Player_Id, rejoin: bool)' "$work/df-err-start.log" \
    || fail "the on_start error must show the player_joined_then to declare"

# (2) Two avatar kinds.
df_fixture "$dfdir" '    pawn_scene:  ^gd.Resource `gd:"entity=Pawn:1,avatar"`,
    crate_scene: ^gd.Resource `gd:"entity=Crate:2,avatar"`,' ""
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-err-two.log" 2>&1; then
    fail "two avatar kinds with the default spawn must fail the build"
fi
grep -qF 'DfGame tags 2 entity kinds `avatar` (Pawn, Crate), so the default session flow cannot choose' "$work/df-err-two.log" \
    || { cat "$work/df-err-two.log"; fail "the two-avatar error must name both kinds"; }
grep -qF 'Write `df_game_spawn_avatar :: proc(self: ^DfGame, seat: knet.Player_Id)`' "$work/df-err-two.log" \
    || fail "the two-avatar error must show the spawn procedure to write"

# (3) A seating procedure with the wrong signature.
df_fixture "$dfdir" "$DF_FIELDS" '@(gd_hook)
pawn_seated :: proc(game: ^DfGame, self: ^Pawn) {}'
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-err-shape.log" 2>&1; then
    fail "a wrong-shape pawn_seated must fail the build"
fi
grep -qF 'pawn_seated: expected `proc(game: ^DfGame, self: ^Pawn, seat: knet.Player_Id)`' "$work/df-err-shape.log" \
    || { cat "$work/df-err-shape.log"; fail "the seating error must spell the expected signature"; }

# (4) A seating procedure for a kind that is not an avatar.
df_fixture "$dfdir" "$DF_FIELDS" '@(gd_hook)
crate_seated :: proc(game: ^DfGame, self: ^Crate, seat: knet.Player_Id) {}'
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-err-kind.log" 2>&1; then
    fail "crate_seated on a kind without avatar must fail the build"
fi
grep -qF 'crate_seated sets an avatar'"'"'s spawn fields, but Crate is not an avatar kind' "$work/df-err-kind.log" \
    || { cat "$work/df-err-kind.log"; fail "the seating error must say the kind is not an avatar"; }
grep -qF 'Add `avatar` to the entity tag on DfGame.crate_scene' "$work/df-err-kind.log" \
    || fail "the seating error must say where to add avatar"

# (5) A handler-named proc that is not a method, and a seating procedure that
# nothing calls because the game writes its own spawn procedure.
df_fixture "$dfdir" "$DF_FIELDS" 'df_game_on_join :: proc(self: ^DfGame) {}'
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-err-method.log" 2>&1; then
    fail "a df_game_on_join without @(gd_method) must fail the build"
fi
grep -qF "df_game_on_join is the default session flow's on_join handler, but it is not marked @(gd_method)" "$work/df-err-method.log" \
    || { cat "$work/df-err-method.log"; fail "the handler error must ask for @(gd_method)"; }
df_fixture "$dfdir" "$DF_FIELDS" "$DF_SEATED
df_game_spawn_avatar :: proc(self: ^DfGame, seat: knet.Player_Id) {}"
if "$SGEN" "$dfdir" -godot:"$ROOT" >"$work/df-err-uncalled.log" 2>&1; then
    fail "pawn_seated beside a hand-written spawn procedure must fail the build"
fi
grep -qF 'pawn_seated is called only by the generated df_game_spawn_avatar, and DfGame writes its own df_game_spawn_avatar' "$work/df-err-uncalled.log" \
    || { cat "$work/df-err-uncalled.log"; fail "the uncalled seating error must say why"; }

# ---- the node's position and the avatar spawn points ----------------------
# `position` on a lane tag links the declaration that holds the position (one
# vector field, or its f32 axes declared together) to the node: the generated
# _process shows it on the node after the script's own process, and the game's
# event dispatch shows it at birth, before <kind>_born. `onready=PATH,
# spawn_points` on the game names the node whose children are the spawn
# points; the generated avatar spawn starts each avatar at its seat's point.
# Without either declaration nothing is generated (the df fixtures above: no
# _pawn_lc_process).
df_fixture "$dfdir" "$DF_FIELDS" ""
"$SGEN" "$dfdir" -godot:"$ROOT" >/dev/null 2>&1 || fail "the plain default flow fixture must build"
grep -qF '_pawn_lc_process' "$dfgen" && fail "an entity without \`position\` must get no generated process"
grep -qF 'boot_spawn_point' "$dfgen" && fail "a game without \`spawn_points\` must not place avatars"

# pos_fixture DIR BASE OWNER PAWN_FIELDS PAWN_CODE GAME_FIELDS GAME_CODE — a
# standard-stack game PosGame whose avatar is Pawn (extends BASE, owner handle
# OWNER, fields PAWN_FIELDS, code PAWN_CODE).
pos_fixture() {
    local dir="$1"
    rm -rf "$dir"
    mkdir -p "$dir"
    {
        printf '//gd:extends %s\n//gd:class Pawn\npackage pos\n' "$2"
        printf 'import gd "godot:godot"\nimport knet "godot:kit/net"\n'
        printf 'Pawn :: struct {\n    owner:  %s,\n    net_id: knet.Net_Id,\n%s\n}\n%s\n' "$3" "$4" "$5"
    } >"$dir/pawn.odin"
    {
        cat <<'ODIN'
//gd:extends Node2D
//gd:class PosGame
package pos
import gd "godot:godot"
import kboot "godot:kit/boot"
import kcomms "godot:kit/comms"
import knet "godot:kit/net"
import ksess "godot:kit/session"
PosGame :: struct {
    owner:      gd.Node2d,
    ses:        ksess.Session,
    comms:      kcomms.Comms,
    boot:       kboot.Boot,
    pawn_scene: ^gd.Resource `gd:"entity=Pawn:1,avatar"`,
ODIN
        printf '%s\n}\n%s\n' "$6" "$7"
    } >"$dir/game.odin"
}
posdir="$work/position"
posgen="$posdir/odin_godot_scripts.gen.odin"
pos_check() {
    "$ODIN" check "$posdir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method -custom-attribute:gd_hook \
        || fail "$1 must compile"
}
POS_SPAWNS='    spawns:     gd.Node2d `gd:"onready=Spawns,spawn_points"`,'

# Owner-streamed axes, no process written, with spawn points.
pos_fixture "$posdir" Node2D gd.Node2d '    x, y:   f32 `gd:"owner,wire=f16,position"`,' "" "$POS_SPAWNS" ""
"$SGEN" "$posdir" -godot:"$ROOT" >"$work/pos-axes.log" 2>&1 \
    || { cat "$work/pos-axes.log"; fail "owner axes with \`position\` and spawn points must be accepted"; }
grep -qF '_pawn_lc_process :: proc "c" (self_raw: rawptr, delta: f64) {' "$posgen" || fail "\`position\` must generate a process"
grep -qF 'gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.x, self.y})' "$posgen" \
    || fail "the generated process must show the axes on the node"
grep -qF 'lifecycle = rt.Lifecycle{process = _pawn_lc_process, }' "$posgen" || fail "the generated process must be registered"
grep -A3 -F 'case PAWN_TYPE:' "$posgen" | has -F 'gd.node2d_set_position(cast(gd.Node2d)_entity.owner, {_entity.x, _entity.y})' \
    || fail "the game's dispatch must show the position at birth"
grep -qF '_pos_game_events_thunk' "$posgen" || fail "a \`position\` kind needs the event dispatch installed for birth"
grep -qF 'if _at, _ok := kboot.boot_spawn_point(&self.boot, self.spawns, seat); _ok {' "$posgen" \
    || fail "the avatar spawn must read the spawn points"
grep -qF '_avatar.x, _avatar.y = _at.x, _at.y' "$posgen" || fail "the avatar spawn must store the spawn point in the axes"
grep -qF 'NET_FINGERPRINT ::' "$posdir/odin_godot_guard.gen.odin" || fail "the guard must carry the fingerprint"
fp_with="$(grep -F 'NET_FINGERPRINT ::' "$posdir/odin_godot_guard.gen.odin")"
assert_imports_used "$posgen"
pos_check "the owner-axes fixture"
# `position` and `spawn_points` are presentation: the wire contract is the same without them.
pos_fixture "$posdir" Node2D gd.Node2d '    x, y:   f32 `gd:"owner,wire=f16"`,' "" '    spawns:     gd.Node2d `gd:"onready=Spawns"`,' ""
"$SGEN" "$posdir" -godot:"$ROOT" >/dev/null 2>&1 || fail "the fixture without \`position\` must build"
[[ "$(grep -F 'NET_FINGERPRINT ::' "$posdir/odin_godot_guard.gen.odin")" == "$fp_with" ]] \
    || fail "\`position\` and \`spawn_points\` must not change the wire fingerprint"

# A predicted vector with a hand-written process and born hook; the spawn
# point node is a Marker2D, so the generated spawn casts it to Node2D.
pos_fixture "$posdir" CharacterBody2D gd.Node2d '    pos:    [2]f32 `gd:"predict,interp,position"`,' 'pawn_process :: proc(self: ^Pawn, delta: f64) {}' \
    '    spawns:     gd.Marker2d `gd:"onready=%Spawns,spawn_points"`,' '@(gd_hook)
pawn_born :: proc(game: ^PosGame, self: ^Pawn, id: knet.Net_Id, owner: knet.Player_Id) {}'
"$SGEN" "$posdir" -godot:"$ROOT" >"$work/pos-vector.log" 2>&1 \
    || { cat "$work/pos-vector.log"; fail "a predicted vector with \`position\` must be accepted"; }
grep -A4 -F '_pawn_lc_process :: proc "c"' "$posgen" | has -F 'pawn_process(self, delta)' \
    || fail "the generated process must call the script's own process first"
grep -A5 -F '_pawn_lc_process :: proc "c"' "$posgen" | has -F 'gd.node2d_set_position(cast(gd.Node2d)self.owner, self.pos)' \
    || fail "the generated process must show the vector on the node after the script's process"
grep -A4 -F 'case PAWN_TYPE:' "$posgen" | has -F 'pawn_born(self, _entity, e.id, e.owner)' \
    || fail "the born hook must run after the position is shown"
grep -qF 'kboot.boot_spawn_point(&self.boot, cast(gd.Node2d)self.spawns, seat)' "$posgen" \
    || fail "a Marker2D spawn point node must be cast to Node2D"
grep -qF '_avatar.pos = _at' "$posgen" || fail "the avatar spawn must store the spawn point in the vector"
pos_check "the predicted-vector fixture"

# A delta-lane position inside a `using` embed.
pos_fixture "$posdir" Node2D gd.Node2d '    using m: Motion,' 'Motion :: struct {
    x, y: f32 `gd:"replicate,interp,position"`,
}' "" ""
"$SGEN" "$posdir" -godot:"$ROOT" >"$work/pos-nested.log" 2>&1 \
    || { cat "$work/pos-nested.log"; fail "a nested delta-lane \`position\` must be accepted"; }
grep -qF 'gd.node2d_set_position(cast(gd.Node2d)self.owner, {self.m.x, self.m.y})' "$posgen" \
    || fail "a nested position must be reached through its embed"
pos_check "the nested fixture"

# 3D: a Node3D avatar, a gd.Vector3 position and Marker3D spawn points.
pos_fixture "$posdir" Node3D gd.Node3d '    at:     gd.Vector3 `gd:"owner,position"`,' "" '    spawns:     gd.Node3d `gd:"onready=Spawns,spawn_points"`,' ""
"$SGEN" "$posdir" -godot:"$ROOT" >"$work/pos-3d.log" 2>&1 \
    || { cat "$work/pos-3d.log"; fail "a Node3D avatar with \`position\` must be accepted"; }
grep -qF 'gd.node3d_set_position(cast(gd.Node3d)self.owner, self.at)' "$posgen" || fail "a 3D position must use node3d_set_position"
grep -qF 'kboot.boot_spawn_point(&self.boot, self.spawns, seat)' "$posgen" || fail "3D spawn points must be read"
pos_check "the 3D fixture"
pos_fixture "$posdir" Node3D gd.Node3d '    x, y, z: f32 `gd:"owner,position"`,' "" "" ""
"$SGEN" "$posdir" -godot:"$ROOT" >/dev/null 2>&1 || fail "three f32 axes on a Node3D must be accepted"
grep -qF 'gd.node3d_set_position(cast(gd.Node3d)self.owner, {self.x, self.y, self.z})' "$posgen" \
    || fail "three axes must be shown as a Vector3"
pos_check "the 3D axes fixture"

# pos_error LABEL PAWN_BASE PAWN_OWNER PAWN_FIELDS PAWN_CODE GAME_FIELDS GAME_CODE EXPECTED
pos_error() {
    pos_fixture "$posdir" "$2" "$3" "$4" "$5" "$6" "$7"
    if "$SGEN" "$posdir" -godot:"$ROOT" >"$work/pos-err.log" 2>&1; then
        fail "$1 must fail the build"
    fi
    grep -qF "$8" "$work/pos-err.log" || { cat "$work/pos-err.log"; fail "$1: the error must say: $8"; }
}
AXES='    x, y:   f32 `gd:"owner,position"`,'
pos_error "a non-float position" Node2D gd.Node2d '    hp:     i32 `gd:"owner,position"`,' "" "" "" \
    'Pawn.hp: `position` needs f32 position data, and "i32" is not: write one vector field (`pos: [2]f32`'
pos_error "a single axis" Node2D gd.Node2d '    x:      f32 `gd:"owner,position"`,' "" "" "" \
    'Pawn.x: `position` on f32 fields needs every axis in this one declaration, in order: `x, y: f32` for a Node2D'
pos_error "two vectors in one declaration" Node2D gd.Node2d '    a, b:   [2]f32 `gd:"owner,position"`,' "" "" "" \
    'Pawn.a: `position` marks one field as the node'"'"'s position, but this declaration binds 2 vectors (a, b)'
pos_error "two position declarations" Node2D gd.Node2d "$AXES
    pos:    [2]f32 \`gd:\"owner,position\"\`," "" "" "" \
    'Pawn.pos: `position` is already declared on x; one declaration holds the node'"'"'s position'
pos_error "a node without a position" Control gd.Control "$AXES" "" "" "" \
    'Pawn.x: `position` shows the field on the node'"'"'s position, but Pawn extends Control, which has none. Extend Node2D or Node3D'
pos_error "2D axes on a Node3D" Node3D gd.Node3d "$AXES" "" "" "" \
    'Pawn.x: `position` declares 2 axes, but Pawn extends Node3D, whose position has 3. Declare `x, y, z: f32` or one `[3]f32` field with `position`'
pos_error "a misspelled lane option" Node2D gd.Node2d '    x, y:   f32 `gd:"owner,postion"`,' "" "" "" \
    'unknown `owner` option "postion" — the owner lane takes `snap`, `interp=angle`, `interp=BLEND_PROC`, `wire=f16`, `wire=CODEC`, or `position`'
pos_error "spawn points on a 3D node for a 2D avatar" Node2D gd.Node2d "$AXES" "" '    spawns:     gd.Node3d `gd:"onready=Spawns,spawn_points"`,' "" \
    'PosGame.spawns: `spawn_points` is a gd.Node3d, but the avatar Pawn has a 2D position, so its spawn points are Marker2D children of a Node2D. Write `spawns: gd.Node2d `gd:"onready=Spawns,spawn_points"``'
pos_error "spawn points on a Control" Node2D gd.Node2d "$AXES" "" '    spawns:     gd.Control `gd:"onready=Spawns,spawn_points"`,' "" \
    'PosGame.spawns: `spawn_points` is a gd.Control, but the avatar Pawn has a 2D position'
pos_error "spawn points as an array" Node2D gd.Node2d "$AXES" "" '    spawns:     [2]gd.Marker2d `gd:"onready=Places/Spawn%d,spawn_points"`,' "" \
    'PosGame.spawns: `spawn_points` names one node whose children are the spawn points, so the field is that node'"'"'s class handle, not "[2]gd.Marker2d". Write `spawns: gd.Node2d `gd:"onready=Places,spawn_points"``'
pos_error "spawn points for an avatar without a position" Node2D gd.Node2d '    x, y:   f32 `gd:"owner"`,' "" "$POS_SPAWNS" "" \
    'PosGame.spawns: `spawn_points` sets each avatar'"'"'s position, but Pawn declares no position field. Add `position` to the lane tag'
pos_error "spawn points beside a hand-written spawn" Node2D gd.Node2d "$AXES" "" "$POS_SPAWNS" \
    'pos_game_spawn_avatar :: proc(self: ^PosGame, seat: knet.Player_Id) {}' \
    'PosGame.spawns: `spawn_points` is read only by the generated pos_game_spawn_avatar, and PosGame writes its own. Call `kboot.boot_spawn_point(&self.boot, self.spawns, seat)`'
pos_error "two spawn point nodes" Node2D gd.Node2d "$AXES" "" "$POS_SPAWNS
    more:       gd.Node2d \`gd:\"onready=More,spawn_points\"\`," "" \
    'PosGame.more: PosGame.spawns already holds the spawn points'
pos_error "an unknown onready option" Node2D gd.Node2d "$AXES" "" '    spawns:     gd.Node2d `gd:"onready=Spawns,spawn_point"`,' "" \
    'PosGame.spawns: unknown `onready=` option "spawn_point" — the only option is `spawn_points`'
pos_error "nested spawn points" Node2D gd.Node2d "$AXES" "" '    using places: Places,' 'Places :: struct {
    spawns: gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}' \
    'PosGame.places.spawns: `spawn_points` belongs on the game'"'"'s own field'
# No avatar kind: the game tags the pawn scene without `avatar`.
pos_fixture "$posdir" Node2D gd.Node2d "$AXES" "" "$POS_SPAWNS" ""
sed -i.bak 's/entity=Pawn:1,avatar/entity=Pawn:1/' "$posdir/game.odin" && rm -f "$posdir/game.odin.bak"
if "$SGEN" "$posdir" -godot:"$ROOT" >"$work/pos-err.log" 2>&1; then
    fail "spawn points without an avatar kind must fail the build"
fi
grep -qF 'PosGame.spawns: `spawn_points` places each player'"'"'s avatar, but no entity kind on PosGame is tagged `avatar`' "$work/pos-err.log" \
    || { cat "$work/pos-err.log"; fail "the no-avatar spawn points error must name the missing tag"; }
# No standard stack: a plain Node2D with spawn points.
mkdir -p "$work/pos-nostack" && rm -f "$work/pos-nostack"/*.odin
cat >"$work/pos-nostack/plain.odin" <<'ODIN'
//gd:extends Node2D
//gd:class Plain
package plain
import gd "godot:godot"
Plain :: struct {
    owner:  gd.Node2d,
    spawns: gd.Node2d `gd:"onready=Spawns,spawn_points"`,
}
ODIN
if "$SGEN" "$work/pos-nostack" -godot:"$ROOT" >"$work/pos-err.log" 2>&1; then
    fail "spawn points without the standard stack must fail the build"
fi
grep -qF 'Plain.spawns: `spawn_points` places the avatars of the default session flow, which only a class with the standard stack gets' "$work/pos-err.log" \
    || { cat "$work/pos-err.log"; fail "the no-stack spawn points error must name the standard stack"; }

# ---- fixture: enum exports -----------------------------------------------------
# An enum-typed field exports as an Int whose dropdown the registrar builds from
# the enum's members: one of this package's enums, one from an imported package,
# one through an alias, and one inside an exported struct. get=/set= marshal it
# through the Int path. A hint spec beside an enum is refused at either depth,
# since the members are the only list of choices.
enum_dir="$work/enum_exports"
enum_fixture() {
    mkdir -p "$enum_dir"
    rm -f "$enum_dir"/*.odin
    cat >"$enum_dir/probe.odin" <<ODIN
//gd:extends Node
//gd:class EnumProbe
package enum_exports
import gd "godot:godot"
import "godot:launch"

Mode :: enum u8 {
    Idle,
    Walk,
    Run,
}

Mode_Alias :: Mode

Bundle :: struct {
    mode: Mode $2,
}

EnumProbe :: struct {
    owner:   gd.Node,
    mode:    Mode $1,
    routed:  Mode \`gd:"export,get=enum_probe_get_routed,set=enum_probe_set_routed"\`,
    role:    launch.Role \`gd:"export"\`,
    aliased: Mode_Alias \`gd:"export"\`,
    bundle:  Bundle,
}

enum_probe_get_routed :: proc(self: ^EnumProbe) -> Mode { return self.routed }
enum_probe_set_routed :: proc(self: ^EnumProbe, value: Mode) { self.routed = value }
ODIN
}
enum_fixture '`gd:"export"`' '`gd:"export"`'
"$SGEN" "$enum_dir" -godot:"$ROOT" >"$work/enum.log" 2>&1 \
    || { cat "$work/enum.log"; fail "enum-typed exports must build"; }
egen="$enum_dir/odin_godot_scripts.gen.odin"
for f in mode routed role aliased; do
    grep -qF "{field = \"$f\", line = " "$egen" || fail "the enum export $f is missing its field row"
done
grep -qF 'enum_probe_set_routed(self, Mode(_v))' "$egen" || fail "an enum setter must convert the Int to the enum"
grep -qF '_rv := i64(_r)' "$egen" || fail "an enum getter must widen the enum to an Int"
assert_imports_used "$egen"
"$ODIN" check "$enum_dir" -collection:godot="$ROOT" -no-entry-point -custom-attribute:gd_method \
    || fail "the enum export fixture must compile"
enum_refused() {
    local own="$1" nested="$2" want="$3"
    enum_fixture "$own" "$nested"
    if "$SGEN" "$enum_dir" -godot:"$ROOT" >"$work/enum-err.log" 2>&1; then
        fail "a hint spec on an enum export must fail the build: $own / $nested"
    fi
    grep -qF "$want" "$work/enum-err.log" || { cat "$work/enum-err.log"; fail "the enum hint refusal must say why: $want"; }
}
enum_refused '`gd:"export,enum=Idle:Walk:Run"`' '`gd:"export"`' \
    'EnumProbe.mode: Mode is an enum, so the Inspector'"'"'s dropdown lists its members; remove `enum=Idle:Walk:Run`'
enum_refused '`gd:"export,range=0:2"`' '`gd:"export"`' \
    'EnumProbe.mode: Mode is an enum, so the Inspector'"'"'s dropdown lists its members; remove `range=0:2`'
enum_refused '`gd:"export"`' '`gd:"export,enum=A:B:C"`' \
    'EnumProbe.bundle.mode: Mode is an enum, so the Inspector'"'"'s dropdown lists its members; remove `enum=A:B:C`'
# kboot.Settings' Role and Profile rows are enum exports of a framework struct; the
# kboot.Settings fixture above builds them nested.

# ---- fixture: `no_emit_helper` signal fields -------------------------------------
# A signal field tagged `no_emit_helper` registers like any other, but the class
# that embeds it gets no typed emit helper: the code that declares the field
# emits it. The other signals of the same struct keep theirs. The token rides
# only on a signal field; on any other field it is refused at either depth.
neh_dir="$work/no_emit_helper"
mkdir -p "$neh_dir"
cat >"$neh_dir/probe.odin" <<'ODIN'
//gd:extends Node
//gd:class NehProbe
package neh
import gd "godot:godot"

Bus :: struct {
    started: gd.Signal0 `gd:"no_emit_helper"`,
    seated:  gd.Signal1(int) `gd:"no_emit_helper,args=me"`,
    noted:   gd.Signal1(int) `gd:"args=value"`,
}

NehProbe :: struct {
    owner:     gd.Node,
    using bus: Bus,
    aside:     Bus,
    own:       gd.Signal0 `gd:"no_emit_helper"`,
    wide:      gd.SignalN(struct {
            amount: int,
        }) `gd:"no_emit_helper"`,
}
ODIN
"$SGEN" "$neh_dir" -godot:"$ROOT" >"$work/neh.log" 2>&1 \
    || { cat "$work/neh.log"; fail "no_emit_helper signal fields must build"; }
nehgen="$neh_dir/odin_godot_scripts.gen.odin"
for s in started seated aside_started aside_seated own wide; do
    grep -q "neh_probe_emit_${s} ::" "$nehgen" && fail "the no_emit_helper signal $s must get no emit helper"
done
for s in noted aside_noted; do
    grep -q "^neh_probe_emit_${s} :: proc" "$nehgen" || fail "the plain signal $s must keep its emit helper"
done
assert_imports_used "$nehgen"
"$ODIN" check "$neh_dir" -collection:godot="$ROOT" -no-entry-point || fail "the no_emit_helper fixture must compile"
neh_refused() {
    local field="$1" want="$2"
    cat >"$neh_dir/probe.odin" <<ODIN
//gd:extends Node
//gd:class NehProbe
package neh
import gd "godot:godot"

Inner :: struct {
    hp: i32 \`gd:"no_emit_helper"\`,
}

NehProbe :: struct {
    owner: gd.Node,
$field
}
ODIN
    if "$SGEN" "$neh_dir" -godot:"$ROOT" >"$work/neh-err.log" 2>&1; then
        fail "a misplaced no_emit_helper must fail the build: $field"
    fi
    grep -qF "$want" "$work/neh-err.log" || { cat "$work/neh-err.log"; fail "the no_emit_helper refusal must say why: $want"; }
}
neh_refused '    hp: i32 `gd:"no_emit_helper"`,' \
    'NehProbe.hp: `no_emit_helper` is only valid on a signal field (gd.Signal0 … gd.Signal4, gd.SignalN)'
neh_refused '    inner: Inner,' \
    'NehProbe.inner.hp: `no_emit_helper` is only valid on a signal field (gd.Signal0 … gd.Signal4, gd.SignalN)'
neh_refused '    seated: gd.Signal1(int) `gd:"args=me,no_emit_helper"`,' \
    'NehProbe.seated: `args=` must name each of the signal'"'"'s 1 payload parameter(s) exactly once'
neh_refused '    wide: gd.SignalN(struct { amount: int }) `gd:"no_emit_helper,args=amount"`,' \
    'NehProbe.wide: a SignalN field takes no gd tag but `no_emit_helper`'

# ---- `prefix=NAME`: a plain embed registers under NAME instead of its field ----
# name, at the top level and one level down. The registration names reach the
# generated file through the resource class a nested PackedScene implies, so
# `session_scene` (not `settings_scene`) proves the prefix took. A `using` embed,
# a field that is not a struct and a prefix that is not an identifier are refused.
pfx_dir="$work/prefix"
mkdir -p "$pfx_dir"
pfx_write() {
    cat >"$pfx_dir/probe.odin" <<ODIN
//gd:extends Node
//gd:class PfxProbe
package pfx
import gd "godot:godot"

Rows :: struct {
    port:  int \`gd:"export,group=Session"\`,
    scene: gd.Packed_Scene \`gd:"export"\`,
}

Outer :: struct {
    rows: Rows \`gd:"prefix=inner"\`,
}

PfxProbe :: struct {
    owner: gd.Node,
$1
}
ODIN
}
pfx_write '    settings: Rows `gd:"prefix=session"`,
    outer: Outer,'
"$SGEN" "$pfx_dir" -godot:"$ROOT" >"$work/pfx.log" 2>&1 || { cat "$work/pfx.log"; fail "a prefix= embed must build"; }
pfx_gen="$pfx_dir/odin_godot_scripts.gen.odin"
grep -qF 'field = "session_scene"' "$pfx_gen" || fail "prefix=session must register the embed's scene slot as session_scene"
grep -qF 'field = "outer_inner_scene"' "$pfx_gen" || fail "a nested prefix=inner must register outer_inner_scene"
grep -qF 'settings_scene' "$pfx_gen" && fail "prefix=session must replace the field's own name, not add to it"
pfx_refused() {
    pfx_write "$1"
    if "$SGEN" "$pfx_dir" -godot:"$ROOT" >"$work/pfx-err.log" 2>&1; then
        fail "a misplaced prefix= must fail the build: $1"
    fi
    grep -qF "$2" "$work/pfx-err.log" || { cat "$work/pfx-err.log"; fail "the prefix= refusal must say why: $2"; }
}
pfx_refused '    using settings: Rows `gd:"prefix=session"`,' \
    'PfxProbe.settings: `prefix=` names a plain embed'"'"'s properties; a `using` embed has none to rename'
pfx_refused '    port: int `gd:"prefix=session"`,' \
    'PfxProbe.port: `prefix=` applies to a struct field; "int" is not one'
pfx_refused '    settings: Rows `gd:"prefix=1st"`,' \
    'PfxProbe.settings: `prefix=` needs an identifier'

# ---- Replay model packages (//gd:replay_model) --------------------------------
source "$ROOT/tests/scriptgen/replay_model.sh"

echo "SCRIPTGEN_OK"
