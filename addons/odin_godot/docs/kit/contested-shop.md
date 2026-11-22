# Implement a contested purchase with Kit

Convert the [playable solo shop](../multiplayer/solo-shop.md) into a two-buyer co-op game. Either player can press the same button. The host awards the last torch, the winning buyer pays once, and both peers hear the sale. Start with the working solo project and the SDK version that supplies `@(gd_interaction)`. All paths on this page are relative to the game directory.

| Game state | Who writes it | What the player sees |
| --- | --- | --- |
| Stock and both bags | The host writes reliable replicated fields on one `Stand` entity | The previous complete shop until accepted state arrives |
| Target revision | Kit advances the host's replicated `u32` after an accepted buy | A click issued against the previous stock cannot buy a second torch |
| Sound | Each peer reacts to the displayed stock decreasing | One sound for the accepted purchase |

## 1. Give the shop a network identity

Create `scripts/stand.odin`. The `net_id` field identifies the spawned stand in the session. A seat identifies a buyer. Seat 1 indexes bag 0 and seat 2 indexes bag 1. The generated command wrapper serializes the request. The authority supplies the issuing `by` value and validates access. The game bounds the index and calls the original purchase rule.

**File `scripts/stand.odin`**

```odin
//gd:extends Node2D
//gd:class Stand
package shop_game

import gd "godot:godot"
import knet "godot:kit/net"
import shop "../shared/shop"

Stand :: struct {
    owner:    gd.Node2d,
    net_id:   knet.Net_Id,
    revision: u32 `gd:"replicate"`,
    stock:    shop.Stock `gd:"replicate"`,
    bags:     [2]shop.Bag `gd:"replicate"`,
}

@(gd_command = knet.ACTION_ANY_SEAT, gd_interaction = "revision=revision,advance")
stand_buy :: proc(self: ^Stand, game: ^ShopGame, by: knet.Player_Id) -> bool {
    if by < 1 || by > len(self.bags) {
        return false
    }

    return shop.buy(&self.stock, &self.bags[int(by) - 1])
}

@(gd_half)
stand_stock_edge :: proc(game: ^ShopGame, self: ^Stand, old, current: shop.Stock) {
    if current.remaining < old.remaining {
        gd.audio_stream_player_play(game.sound, 0)
        game.plays += 1
    }
}

@(gd_half)
stand_born :: proc(game: ^ShopGame, self: ^Stand, id: knet.Net_Id, owner: knet.Player_Id) {
    game.stand = self
}

@(gd_half)
stand_freed :: proc(game: ^ShopGame, self: ^Stand, id: knet.Net_Id) {
    game.stand = nil
}
```

`gd_interaction = "revision=revision,advance"` samples the target revision at issue time. A mismatched revision causes the authority to reject the command before calling `stand_buy`. For a valid revision, returning `true` advances it once. A rejected purchase leaves it available for another valid attempt. Both bags and stock share the reliable state update. The `stand_stock_edge` callback plays the sound only when the received or locally accepted quantity goes down. The initial baseline gives a newly joined client the current stock.

Create the scene the factory will instantiate for this entity.

**File `stand.tscn`**

```ini
[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://scripts/stand.odin" id="script"]
[node name="Stand" type="Node2D"]
script = ExtResource("script")
```

## 2. Attach the session and spawn one stand

Replace `scripts/shop_game.odin` with the file below. The root owns the session, communications, and `Boot`, which connects the session to Godot. Declaring `stand_scene` with `entity=Stand:1` gives that scene a stable type ID and generates `stand_spawn`, its command wrappers, and the game's attach and frame procedures. The numeric type ID belongs to the stand *type*. The spawned stand gets its own runtime `net_id`.

**File `scripts/shop_game.odin`**

```odin
//gd:extends Node2D
//gd:class ShopGame
package shop_game

import gd "godot:godot"
import boot "godot:kit/boot"
import com "godot:kit/comms"
import knet "godot:kit/net"
import ses "godot:kit/session"

ShopGame :: struct {
    owner:       gd.Node2d,
    boot:        boot.Boot,
    ses:         ses.Session,
    comms:       com.Comms,
    stand_scene: ^gd.Resource `gd:"entity=Stand:1"`,
    stand:       ^Stand,
    sound:       gd.Audio_Stream_Player `gd:"onready=Sound"`,
    plays:       int,
}

shop_game_ready :: proc(self: ^ShopGame) {
    if !shop_game_net_attach(self, boot.Options{title = "Last Torch", env = "SHOP", msg_kind = 0}) {
        return
    }

    role := gd.env_string("SHOP_ROLE", "solo")
    port := int(gd.env_int("SHOP_PORT", 49512))

    if port < 1 || port > 65535 {
        gd.error("SHOP_PORT must be in 1..65535")
        return
    }

    switch role {
    case "solo":
        if !boot.boot_single(&self.boot, "Buyer", 1) {
            return
        }
    case "host":
        if !boot.boot_host(&self.boot, port, "Host", 2, 1) {
            return
        }
    case "client":
        _ = boot.boot_join(&self.boot, "127.0.0.1", port, 2, "Guest")
    case:
        return
    }

    gd.set_bool(cast(gd.Object)self.boot.ui.root, "visible", false)

    if self.ses.is_host {
        stand, id := stand_spawn(&self.boot)
        stand.stock = {
            remaining = 1,
            price     = 1,
        }
        stand.bags[0].gems = 1

        if role != "solo" {
            stand.bags[1].gems = 1
        }

        boot.boot_spawn_send(&self.boot, id)
        ses.session_start_replicating(&self.ses)
    }
}

shop_game_process :: proc(self: ^ShopGame, dt: f64) {
    if self.ses.ran {
        _ = shop_game_net_frame(self, dt, knet.now_s())
    }
}

@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if self.stand != nil {
        _ = stand_buy_cmd(&self.boot, self.stand)
    }
}

@(gd_method)
shop_game_read :: proc(self: ^ShopGame, field: string, buyer: gd.Int) -> gd.Int {
    if self.stand == nil {
        return field == "ready" ? 0 : -1
    }

    switch field {
    case "ready":
        return 1
    case "seat":
        return gd.Int(self.ses.me)
    case "stock":
        return gd.Int(self.stand.stock.remaining)
    case "sounds":
        return gd.Int(self.plays)
    }

    if buyer < 1 || buyer > 2 {
        return -1
    }

    bag := self.stand.bags[buyer - 1]

    switch field {
    case "gems":
        return gd.Int(bag.gems)
    case "torches":
        return gd.Int(bag.torches)
    }

    return -1
}
```

On startup the host fills the new entity's fields, publishes the initialized stand with `boot_spawn_send`, then starts replication. Clients join through the generated factory. `stand_born` receives the initialized stand and stores it where the button and HUD can find it. `stand_freed` clears that pointer on removal. Each frame the root pumps the generated network frame. These declarations also select standard Kit lifecycle cleanup.

The button now calls `stand_buy_cmd(&self.boot, self.stand)`. A client leaves its displayed wallet intact while the request travels. Kit's host runs the same authority decision for its own button. Keep wallet writes in `shop.buy`. Crediting the bag again from a confirmation callback would award the item twice.

## 3. Assign the factory scene

Replace `main.tscn` below. The two additions are the `PackedScene` resource and the `stand_scene` assignment on the root. In the editor this corresponds to assigning `stand.tscn` in the root's **Stand Scene** property. The authority spawns the instance at runtime. Keep the solo project's `project.godot`, `shared/shop/rule.odin`, `view.gd`, and `purchase.wav`.

**File `main.tscn`**

```ini
[gd_scene load_steps=5 format=3]

[ext_resource type="Script" path="res://scripts/shop_game.odin" id="game"]
[ext_resource type="Script" path="res://view.gd" id="view"]
[ext_resource type="AudioStream" path="res://purchase.wav" id="sfx"]

[ext_resource type="PackedScene" path="res://stand.tscn" id="stand"]

[node name="Shop" type="Node2D"]
script = ExtResource("game")
stand_scene = ExtResource("stand")

[node name="Sound" type="AudioStreamPlayer" parent="."]
stream = ExtResource("sfx")

[node name="Panel" type="VBoxContainer" parent="."]
offset_left = 30
offset_top = 30
script = ExtResource("view")

[node name="Stock" type="Label" parent="Panel"]
text = "Torch shop"

[node name="Bag" type="Label" parent="Panel"]

[node name="Buy" type="Button" parent="Panel"]
text = "Buy a torch · 1 gem"
```

## 4. Verify the remote buyer first

Build from the game directory. For an installed addon use the first command. For a checkout use the second with the `shop_sdk` variable from the [solo setup](../multiplayer/solo-shop.md).

```sh
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh "$PWD"
```

```sh
bash "$shop_sdk/build/build_scripts.sh" "$PWD"
```

After the build lists the compiled libraries, import the new stand scene and run a solo round. You should still be able to buy exactly one torch.

```sh
"$GODOT" --headless --editor --path . --import
SHOP_ROLE=solo "$GODOT" --path .
```

Close solo play. In two terminals with `GODOT` set and the same game directory as the working directory, start the host first, then the client.

```sh
# Host terminal
SHOP_ROLE=host SHOP_PORT=49512 "$GODOT" --path .
```

```sh
# Client terminal
SHOP_ROLE=client SHOP_PORT=49512 "$GODOT" --path .
```

Wait for both windows to show stock 1. Click **Buy** in the **client** window only. Both screens should show stock 0. The client should see 0 gems and 1 torch. The host should see its own 1 gem and 0 torches. Both should hear the sale. Starting with a remote purchase catches a common wiring error where the host's own click works but the client's command never reaches the authority.

Restart both processes and click in both windows. Either buyer can win. Verify one debit, one torch and one sound per peer. For a repeatable race with retries and injected delay, use [Check a conversion under latency](../multiplayer/solo-shop.md#check-a-conversion-under-latency).

<a id="give-a-waiting-buyer-feedback"></a>

## 5. Give a waiting buyer feedback

Use the generated `stand_buy_pending(&self.boot, self.stand)` to drive a **Buying…** label or disable repeat input while a request is outstanding. For a dialog that needs the specific verdict, replace the call to `stand_buy_cmd` with `stand_buy_request` and keep its `ses.Action_Receipt`. Both calls issue a purchase. Calling both for the same click submits two requests.

Poll the receipt once per frame while the dialog is waiting. On `.Accepted`, close the dialog and draw the bag from replicated state. On `.Rejected`, display the returned reason and allow a new click against the current stock. On `.Unavailable`, the UI has lost its ability to learn that request's outcome. Re-read the shop before offering another purchase. [Capture, retry and receipt examples](net.md#authority-decisions)

To implement a purchase-status label in the shop above, add this node at the end of `main.tscn`. It is a sibling of the Buy button under `Panel`.

```ini
[node name="Notice" type="Label" parent="Panel"]
```

Add these fields **after the existing `owner: gd.Node2d` field** in `ShopGame`. The script generator identifies the struct by its first field. The existing file already imports `gd`, `knet`, and `ses`.

```odin
notice:   gd.Label `gd:"onready=Panel/Notice"`,
receipt:  ses.Action_Receipt,
watching: bool,
```

Replace the button handler and frame procedure below. Keep the `@(gd_method)` on the handler so the original GDScript button still works. The frame procedure pumps Kit before reading the verdict. A successful receipt and the inventory delta can arrive at different times, so the text reports acceptance and the existing `read` method continues to supply the displayed amounts.

```odin
@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if self.stand == nil || self.watching {return}
    self.receipt = stand_buy_request(&self.boot, self.stand)
    self.watching = true
    gd.set_text(cast(gd.Object)self.notice, "Buying…")
}

shop_game_process :: proc(self: ^ShopGame, dt: f64) {
    if !self.ses.ran {return}
    _ = shop_game_net_frame(self, dt, knet.now_s())
    if !self.watching {return}

    verdict, ready := ses.session_action_poll(&self.ses, self.receipt)
    if !ready {return}
    self.watching = false
    switch verdict.state {
    case .Accepted:    gd.set_text(cast(gd.Object)self.notice, "Purchase accepted")
    case .Rejected:    gd.set_text(cast(gd.Object)self.notice, "Purchase declined")
    case .Unavailable: gd.set_text(cast(gd.Object)self.notice, "Check your bag before trying again")
    case .Pending:     // An outstanding receipt returned ready=false above.
    }
}
```

A terminal poll releases its watched slot. If a temporary dialog closes while waiting, call `ses.session_action_forget(&self.ses, self.receipt)` and clear `watching`. Forgetting observation releases the slot. The authority can still execute the request. Rebuild, start both windows and race the last item. The winner's notice should say **Purchase accepted**. A buyer whose competing request was submitted and lost should see **Purchase declined**. A buyer who first sees the empty shop has a disabled button.

| Symptom | What to inspect |
| --- | --- |
| The generated command or spawn procedure is unknown | Compile the scripts after adding the declaration. Check `//gd:class Stand`, the field's `entity=Stand:1` tag and assignment of the scene on the root. An SDK that predates `gd_interaction` needs the matching compiler helpers and script generator. |
| Both windows succeed when started separately, but never see each other | Check `SHOP_ROLE` in each terminal. The default is solo. Both processes need the same port and compatible builds. This example joins loopback on the same machine. |
| A remote request seems to succeed immediately but the wallet stays unchanged | The non-predicting client submitted an in-flight request. Check the receipt and whether the authority's stock rule returned true. Display the authoritative bag when its delta arrives. |
| An older request spends money on a different item after a restock | Advance a guarded revision when the meaning of that selection changes. For a held confirmation dialog, capture when displaying the offer and submit that same observation after confirmation. |
