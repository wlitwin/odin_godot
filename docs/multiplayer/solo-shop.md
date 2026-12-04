# Build a single-player shop

Create a desktop Godot project with one torch for sale. Clicking **Buy a torch** spends one gem, puts the torch in the buyer's bag, and plays a sound. You can then take the same working game through either [the Kit conversion](../kit/contested-shop.md) or [the Replay conversion](../replay/predicted-shop.md). Each path gives the complete files you need.

Use Godot 4.7.1, the Odin compiler for your SDK build, and a working native linker. The commands below use Bash. Set `GODOT` to the full path of the Godot executable. If you need to set up the toolchain, follow [Getting started](../getting-started.md).

## 1. Create the project directory

Choose the setup that matches how you use the SDK.

**Installed addon.** Start in the parent directory where you want the game. Replace the SDK path below with the location of the unpacked addon. Its `odin_godot.gdextension` file should end up at `last-torch/addons/odin_godot/odin_godot.gdextension`.

```sh
mkdir -p last-torch/addons
cp -R /path/to/unpacked/addons/odin_godot last-torch/addons/
cd last-torch
mkdir -p scripts shared/shop
cp addons/odin_godot/template/replay/effects/pickup.wav purchase.wav
```

**Source checkout.** From the SDK repository root, run the following. Keep this shell open for the build steps. The extension manifest here loads the core that the checkout build places in the game's own `bin` directory.

```sh
nix develop
shop_sdk="$PWD"
mkdir ../last-torch
cd ../last-torch
mkdir -p scripts shared/shop
cp "$shop_sdk/examples/survivors/odin_godot.gdextension" .
cp "$shop_sdk/build/template/replay/effects/pickup.wav" purchase.wav
```

If the addon came from a read-only Nix store output, run `chmod -R u+w addons/odin_godot` on the copy inside the new game. Godot writes import sidecars beside the local assets.

Both setups should now have `purchase.wav`, `scripts/` and `shared/shop/` in the game directory. Add the five text files below, using the paths given above each block.

## 2. Write the purchase rule

The shop has a stock count and a price. Each buyer has a gem count and a torch count. Validate every condition before changing either object. A second click after the sale then returns `false` with the first purchase intact. The upper bound protects the eight-bit torch counter if you reuse this rule with a larger stock.

**File `shared/shop/rule.odin`**

```odin
package shop

Stock :: struct {
    remaining, price: u8,
}

Bag :: struct {
    gems, torches: u8,
}

buy :: proc(stock: ^Stock, bag: ^Bag) -> bool {
    if stock.remaining == 0 || bag.gems < stock.price || bag.torches == max(u8) {
        return false
    }

    stock.remaining -= 1
    bag.gems -= stock.price
    bag.torches += 1
    return true
}
```

## 3. Connect the rule to a Godot node

The script on the root node owns the shop and the solo bag. Godot calls `shop_game_ready` once the node is ready. The `onready=Sound` tag resolves the child named `Sound` relative to that node. `@(gd_method)` exposes `buy()` and `read(...)` to the GDScript view. Keep the simulation rule in `shared/shop/` so both multiplayer implementations can call it with different buyers.

**File `scripts/shop_game.odin`**

```odin
//gd:extends Node2D
//gd:class ShopGame
package shop_game

import gd "godot:godot"
import shop "../shared/shop"

ShopGame :: struct {
    owner: gd.Node2d,
    stock: shop.Stock,
    bag:   shop.Bag,
    sound: gd.Audio_Stream_Player `gd:"onready=Sound"`,
    plays: int,
}

shop_game_ready :: proc(self: ^ShopGame) {
    self.stock = {
        remaining = 1,
        price     = 1,
    }
    self.bag = {
        gems = 1,
    }
}

@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if shop.buy(&self.stock, &self.bag) {
        gd.audio_stream_player_play(self.sound, 0)
        self.plays += 1
    }
}

// Read-only observations for the shared HUD and acceptance driver.
@(gd_method)
shop_game_read :: proc(self: ^ShopGame, field: string, buyer: gd.Int) -> gd.Int {
    switch field {
    case "ready", "seat":
        return 1
    case "stock":
        return gd.Int(self.stock.remaining)
    case "sounds":
        return gd.Int(self.plays)
    case "gems":
        return buyer == 1 ? gd.Int(self.bag.gems) : 0
    case "torches":
        return buyer == 1 ? gd.Int(self.bag.torches) : 0
    }

    return -1
}
```

## 4. Build the screen

The button calls the root's `buy()` method. During each rendered frame, the panel asks the root for the local seat and displays that buyer's bag. The view numbers buyers from 1, as people count, so a solo game shows buyer 1. Retaining this small interface lets you change state ownership later while keeping the button and display code.

**File `view.gd`**

```gdscript
extends VBoxContainer

@onready var game = get_parent()

func _ready() -> void:
	$Buy.pressed.connect(func(): game.buy())

func _process(_dt: float) -> void:
	if not game.has_method("read") or game.read("ready", 0) != 1:
		$Stock.text = "Opening shop…"
		$Buy.disabled = true
		return
	var seat: int = game.read("seat", 0)
	var stock: int = game.read("stock", 0)
	$Stock.text = "Torches for sale: %d" % stock
	$Bag.text = "Your bag: %d gems · %d torches" % [game.read("gems", seat), game.read("torches", seat)]
	$Buy.disabled = stock == 0
```

The main scene wires the script, button and sound together. The names `Sound`, `Stock`, `Bag` and `Buy` must match the paths used in the scripts. Enter the scene text directly in the file or use it to reproduce the hierarchy in Godot.

**File `main.tscn`**

```ini
[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://scripts/shop_game.odin" id="game"]
[ext_resource type="Script" path="res://view.gd" id="view"]
[ext_resource type="AudioStream" path="res://purchase.wav" id="sfx"]

[node name="Shop" type="Node2D"]
script = ExtResource("game")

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

Tell Godot to open that scene on Play.

**File `project.godot`**

```ini
config_version=5
[application]
config/name="Last Torch"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.7", "GL Compatibility")
[display]
window/size/viewport_width=520
window/size/viewport_height=240
[rendering]
renderer/rendering_method="gl_compatibility"
```

If you want to try both framework conversions, save a copy of this project now. Use a separate game directory for each conversion.

## 5. Build and buy the torch

Run one of the following build commands from the game directory. The installed addon uses its prebuilt core. The checkout helper builds the core and scripts together.

```sh
# Installed addon
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh "$PWD"
```

```sh
# Source checkout, in the same nix develop shell
bash "$shop_sdk/build/build_scripts.sh" "$PWD"
```

A successful build lists the scripts library under `bin/`. You can also open `project.godot`, choose **Project → Tools → Build Odin Scripts**, wait for import and press **F5**. If the editor cannot find the compiler, set `odin_godot/odin_bin` to the absolute Odin executable path. From a terminal, import the scene and audio assets, then start the game.

```sh
"$GODOT" --headless --editor --path . --import
"$GODOT" --path .
```

You should see **Torches for sale: 1** and **Your bag: 1 gems · 0 torches**. Click **Buy a torch · 1 gem**. Stock becomes 0, your bag shows 0 gems and 1 torch, the button becomes disabled, and you hear one sound. Close the game before replacing scripts for a conversion.

| If you see this | Check this |
| --- | --- |
| Godot cannot load the Odin script | Check the build exit status and the first error in Godot Output. Verify the extension manifest and native core belong to the same SDK as the compiled scripts. |
| The shop stays on **Opening shop…** in solo | Confirm the root uses `scripts/shop_game.odin`, both methods have `@(gd_method)`, and you rebuilt after saving. |
| The bag changes but the sale is silent | Check that `purchase.wav` imported, that the root has an `AudioStreamPlayer` named `Sound`, and that its Stream property points at the WAV. |

## Choose a multiplayer implementation

For a co-op purchase that waits for the host's decision, continue with [Kit's authority-checked shop](../kit/contested-shop.md). For a client that shows the purchase immediately and can correct the winning buyer, continue with [Replay's predicted shop](../replay/predicted-shop.md). Both keep `shop.buy` and the same visible stock and bag.

## Check a conversion under latency

You can play either conversion by launching two processes as described on its page. The repository also includes a checker that exercises a remote-only purchase and two buyers competing for the last torch. To use it, **start the project through the checker** so it can record the solo baseline. The following example is for Kit. Use `replay` and a different fresh project path for the Replay arm.

```sh
# Inside the SDK checkout in nix develop
trial=tests/solo_to_multiplayer/trial.py
python3 "$trial" start kit ../kit-shop-trial --participant learner-a
python3 "$trial" check ../kit-shop-trial
python3 "$trial" begin ../kit-shop-trial
# Apply the Kit chapter's files in ../kit-shop-trial, then run:
python3 "$trial" check ../kit-shop-trial
python3 "$trial" report ../kit-shop-trial
```

`start` supplies the solo project from this page. The first `check` builds it and buys a torch. `begin` starts the conversion clock on the checked baseline. The second `check` also runs host and client behind a proxy with 100 ms delay in each direction. It checks stock and both bags on every sampled frame, retries after settlement, and observes sound actually reaching both audio mixers.

`report` prints the path to `.trial/result.json`. In a two-player case the host and client should have the same final balances, `partial_frames` equal to 0, and one sound start each. On failure the checker prints the check directory. Look in `build.log` for compiler/import failures and in the case's `host.log` and `client.log` for the first divergent observation or timeout. Each attempt keeps its own directory.

For an independent authoring study, give participants the [trial brief](https://github.com/wlitwin/odin_godot/blob/main/tests/solo_to_multiplayer/README.md) before they read the worked conversions. For ordinary learning, follow either worked conversion directly.
