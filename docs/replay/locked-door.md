# Add a shared-key door to a Replay game

Extend the [working pickup starter](godot.md) with a door that costs the party one shared key. Two players can reach it together. The accepted opener appears on both screens, pressing Up again leaves it open, and each screen plays one sound. Keep the coin on Space.

This guide assumes a fresh copy of the starter with working pickup audio and the current frame-group and effect APIs. The edits below are relative to the game directory. Lines beginning with `+` are additions and `-` marks the lines they replace. The other lines locate each change. You can apply the edits by hand, or save the five diff blocks in order as one patch and run `patch -p1 < door.patch` in that fresh project. For an unaided exercise, use the starter's `dev/locked_door.md` brief before opening the worked solution.

## Put shared ownership in the World

Use `keys = 1` and `opened_by = r.NO_SEAT` to represent a locked door. When it opens, `keys` becomes zero and `opened_by` records the winning `r.Seat`. Both values live in the same restorable World as player positions, so the reach check uses the position for the tick being simulated. The framework only calls `action` with one of the game's seats, counted from 0, so the seat indexes `positions` directly. The shared rule rejects requests when the seat is not connected, the player is outside pickup reach of the door, which stands at the coin (`w.level.coin`, read from the Coin node in `main.tscn`), or the key has already been spent. The validators are generated from these declarations when you rebuild: the `replay:"range=0:1"` tag bounds `keys`, the generated `state_valid` accepts a stored opener only when it is `r.NO_SEAT` or one of the game's seats, and `world_invariant`, which the generated `state_valid` calls after the field checks, now also ties the key to the opener.

Give unlock its own action bit. Changing `action_invariant` to `a.take != a.unlock` makes the generated `action_valid` accept exactly one of the two operations. Give the door occurrence its own event key, `DOOR_KEY`, because the coin already uses `PICKUP_KEY`. Naming the `source` and `key` arguments of `r.emit` keeps the two occurrences readable. A change of winner can now revise or cancel the appropriate presentation. The generated content identity is seeded from the World's layout, so builds with and without the door refuse each other.

**Edits to `shared/game/game.odin`**

```diff
--- a/shared/game/game.odin
+++ b/shared/game/game.odin
@@ -27,6 +27,8 @@
     bags:      [SEATS]u8 `replay:"range=0:1"`,
     pickup:    Pickup_Rules `replay:"content"`,
     level:     Level `replay:"content"`,
+    keys:      u8 `replay:"range=0:1"`,
+    opened_by: r.Seat,
 }
 
 Control :: struct {
@@ -34,19 +36,24 @@
 }
 
 Action :: struct {
-    take: bool,
+    take, unlock: bool,
 }
 
 Event :: struct {
     seat: r.Seat,
+    door: bool,
 }
 
 // Event key of a pickup. The taking seat is the event source, and one accepted
 // action takes at most one coin.
 PICKUP_KEY :: 1
 
+// Event key of the door opening. It differs from PICKUP_KEY, so one seat can
+// open the door and take the coin in the same tick.
+DOOR_KEY :: 2
+
 initial :: proc(level: Level, pickup := DEFAULT_PICKUP) -> World {
-    return {positions = {220, 420}, coins = 1, pickup = pickup, level = level}
+    return {positions = {220, 420}, coins = 1, keys = 1, opened_by = r.NO_SEAT, pickup = pickup, level = level}
 }
 
 step :: proc(w: ^World, inputs: [SEATS]Control, joins, leaves: r.Seats, ctx: ^r.Step(Event)) {
@@ -59,6 +66,15 @@
 }
 
 action :: proc(w: ^World, seat: r.Seat, value: Action, ctx: ^r.Step(Event)) -> bool {
+    if value.unlock {
+        if !action_valid(value) || seat not_in w.connected ||
+           abs(w.positions[seat] - w.level.coin) > w.pickup.reach ||
+           w.keys != 1 || w.opened_by != r.NO_SEAT {return false}
+        w.keys = 0
+        w.opened_by = seat
+        r.emit(ctx, source = r.seat_source(seat), key = DOOR_KEY, value = Event{seat = seat, door = true})
+        return true
+    }
     if !value.take ||
        seat not_in w.connected ||
        w.coins == 0 ||
@@ -68,16 +84,17 @@
 
     w.coins -= 1
     w.bags[seat] += 1
-    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat})
+    r.emit(ctx, source = r.seat_source(seat), key = PICKUP_KEY, value = Event{seat = seat})
     return true
 }
 
-// An action is one request: the pickup.
+// An action is one request: the pickup or the door.
 action_invariant :: proc(a: Action) -> bool {
-    return a.take
+    return a.take != a.unlock
 }
 
-// The one coin is either on the board or in one bag.
+// The one coin is either on the board or in one bag, and the key is spent
+// exactly when a seat has opened the door.
 world_invariant :: proc(w: World) -> bool {
     total := u32(w.coins)
 
@@ -85,5 +102,5 @@
         total += u32(bag)
     }
 
-    return total == 1
+    return total == 1 && w.keys == u8(w.opened_by == r.NO_SEAT)
 }
```

## Connect Up and expose the result

Add a method to issue the same unlock action from a hardware press or the checker. Emit the door's display signal inside `starter_board` so the opener uses the group's selected World. The label and the checker count players from 1, as people do, so the signal and the `opener` probe pass `r.seat_number(world.opened_by)`: 0 while the door is locked, otherwise the opener's seat plus one. The three additional probe cases are how the checker reads accepted key ownership and actual starts in the sound pool. Those checks can observe the authority even while the player sees a provisional result.

Give Up its own Input Map action. In **Project > Project Settings > Input Map**, add an `unlock` action with the Up arrow, the D-pad's up button and the left stick pushed up, as the starter's `move_left` and `move_right` actions have for their directions. The editor saves it in `project.godot`:

**Edits to `project.godot`**

```diff
--- a/project.godot
+++ b/project.godot
@@ -31,6 +31,13 @@
 , Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":4194310,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)
 ]
 }
+unlock={
+"deadzone": 0.5,
+"events": [Object(InputEventKey,"resource_local_to_scene":false,"resource_name":"","device":-1,"window_id":0,"alt_pressed":false,"shift_pressed":false,"ctrl_pressed":false,"meta_pressed":false,"pressed":false,"keycode":0,"physical_keycode":4194320,"key_label":0,"unicode":0,"location":0,"echo":false,"script":null)
+, Object(InputEventJoypadButton,"resource_local_to_scene":false,"resource_name":"","device":-1,"button_index":11,"pressure":0.0,"pressed":false,"script":null)
+, Object(InputEventJoypadMotion,"resource_local_to_scene":false,"resource_name":"","device":-1,"axis":1,"axis_value":-1.0,"script":null)
+]
+}
 
 [rendering]
 renderer/rendering_method="gl_compatibility"
```

**Edits to `scripts/starter.odin`**

```diff
--- a/scripts/starter.odin
+++ b/scripts/starter.odin
@@ -18,6 +18,7 @@
     owner:            gd.Node2d,
     player_presented: gd.Signal3(int, f32, bool) `gd:"args=index,x,connected"`,
     board_presented:  gd.Signal4(int, u8, u8, bool) `gd:"args=player,first_bag,second_bag,coin_visible"`,
+    door_presented:   gd.Signal1(int) `gd:"args=opener"`,
     status_reported:  gd.Signal1(string) `gd:"args=message"`,
     pickup_flash:     gd.Packed_Scene `gd:"export"`,
     pickup_sound:     gd.Audio_Stream `gd:"export"`,
@@ -109,6 +110,8 @@
         control.move = inputgd.sample_axis("move_left", "move_right")
     }
 
+    if gd.is_action_just_pressed("unlock") {replay_starter_unlock(self)}
+
     if gd.is_action_just_pressed("take") {
         replay_starter_take(self)
     }
@@ -146,6 +149,7 @@
 // The status line names the local player as people count, from 1 (0 while
 // watching).
 starter_board :: proc(self: ^ReplayStarter, seat: r.Seat, world: game.World) {
+    replay_starter_emit_door_presented(self, r.seat_number(world.opened_by))
     replay_starter_emit_board_presented(self, r.seat_number(seat), world.bags[0], world.bags[1], world.coins != 0)
 }
 
@@ -170,6 +174,11 @@
     if self.ready {
         rgd.session_issue(&self.session, game.Action{take = true})
     }
+}
+
+@(gd_method)
+replay_starter_unlock :: proc(self: ^ReplayStarter) {
+    if self.ready {rgd.session_issue(&self.session, game.Action{unlock = true})}
 }
 
 // Observations for automated checks. "seat" counts players from 1, as the
@@ -191,6 +200,9 @@
     switch key {
     case "seat":
         return gd.Int(r.seat_number(seat))
+    case "keys": return gd.Int(frame.state.keys)
+    case "opener": return gd.Int(r.seat_number(frame.state.opened_by))
+    case "sounds": return gd.Int(self.effects.sound.pool.played)
     case "coin":
         return gd.Int(frame.state.coins)
     case "bag1":
```

## Keep the shared sound and specialize the flash

The starter's confirmed sound accepts gameplay occurrences, so it already covers a successful unlock. Its visual projector also accepts gameplay occurrences. Filter door events out of the coin flash so a door opening will not flash the coin. For a separate door sound, give its audio route a predicate that accepts door events and restrict the original sound route to coin events. Each matching route has its own consumption ledger.

**Edits to `scripts/effects.odin`**

```diff
--- a/scripts/effects.odin
+++ b/scripts/effects.odin
@@ -27,7 +27,7 @@
 
     binding := scene.Effect_Binding(game.Net_Event, r.Seat, gd.Node2d) {
         project = proc(event: game.Net_Event) -> (v.Entity_View(r.Seat), bool) {
-            if event.kind != .Gameplay {
+            if event.kind != .Gameplay || event.value.door {
                 return {}, false
             }
 
```

## Show who opened the door

Connect the new signal on the presentation node. The label shows a prompt while `opener == 0`, then shows the opening player's number from the selected World. The label never spends the key. This lets a correction repaint the winner using the same code as the initial prediction.

**Edits to `presentation.gd`**

```diff
--- a/presentation.gd
+++ b/presentation.gd
@@ -12,6 +12,7 @@
 		return
 	session.player_presented.connect(present_player)
 	session.board_presented.connect(present_board)
+	session.door_presented.connect(present_door)
 	session.status_reported.connect(show_status)
 
 func present_player(index: int, x: float, connected: bool) -> void:
@@ -24,5 +25,9 @@
 	var who := "watching" if player == 0 else "player %d" % player
 	status.text = "REPLAY STARTER · %s · bags %d / %d\nArrows move · Space takes the coin near the center" % [who, first_bag, second_bag]
 
+func present_door(opener: int) -> void:
+	var door: Label = get_node("../Door")
+	door.text = "Locked door · Up to unlock" if opener == 0 else "Opened by player %d" % opener
+
 func show_status(message: String) -> void:
 	status.text = message
```

**Edits to `main.tscn`**

```diff
--- a/main.tscn
+++ b/main.tscn
@@ -31,6 +31,11 @@
 color=Color(1,0.5,0.25,1)
 
 
+[node name="Door" type="Label" parent="."]
+offset_left = 244.0
+offset_top = 215.0
+text = "Locked door · Up to unlock"
+
 [node name="Effects" type="Node2D" parent="."]
 position = Vector2(320,180)
 
```

## Check contention and correction

Rebuild from the game directory with **Project → Tools → Build Odin Scripts**, or use the installed helper:

```sh
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh "$PWD"
```

For a checkout-based starter, use the checkout's `bash build/build_scripts.sh /absolute/path/to/game` from its development shell instead. After the build reports success, run the game. Approach the center with the arrow keys and press Up. The label should change to the opener and one sound should play. A second press should leave the same label and stay silent. Space should still collect the coin independently. To try it with two players, start a host and a joining player from the editor with the Launch Arguments `-- --role=host` and `-- --role=join`, as in [Run two roles](godot.md#run-two-roles). Unlock from either window; both labels should name the same opener.

Run the starter's supplied checker from the game directory, with Python and Godot available:

```sh
python3 dev/check_door.py --godot "$GODOT"
```

It launches a host, a joining player and a spectator (the `host`, `join` and `watch` roles), attempts an unlock from outside reach, then sends competing and repeated requests near the door. The log directory is printed first. A successful run ends with `REPLAY_LOCKED_DOOR_OK opener=1` or `opener=2`. Each peer must report the same accepted opener, a spent key, a single playback start and audible samples.

If a distant player can open the door, check the model's seat membership and distance predicates. If both screens eventually agree but a sound plays twice, inspect the event key, the route filter and the confirmation policy. If the accepted opener is correct while the label sticks to the losing player, make sure the label is refreshed from `starter_board` after correction. Caching the first local press in the label disconnects it from World history.
