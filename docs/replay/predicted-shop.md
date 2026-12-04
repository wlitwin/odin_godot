# Implement a predicted purchase with Replay

Convert the [playable solo shop](../multiplayer/solo-shop.md) into a two-buyer game that can show a local purchase immediately. If two players both see the last torch, the host settles who bought it. Replay corrects the losing player's stock and wallet together. The sound plays after the sale is confirmed. Start with the working solo project and a matching SDK with `scene.Presentation` and `scene.present_values`.

## 1. Put the mutable purchase state in a World

Create `shared/sim/` in the game directory, then add the file below. A World is the complete value the simulation needs to resume a tick. Here it contains stock, both bags and which buyers can act. Godot nodes and audio players live on the presentation side. Keep `shared/shop/rule.odin` from the solo game.

**File `shared/sim/model.odin`**

```odin
package sim

import r "godot:replay"
import net "godot:replay/net"
import shop "../shop"

World :: struct {
    stock:     shop.Stock,
    bags:      [2]shop.Bag,
    connected: r.Seats,
    buyers:    u8,
}

initial :: proc(solo: bool) -> World {
    w := World {
        stock = {remaining = 1, price = 1},
        buyers = solo ? 1 : 2,
    }

    for i in 0 ..< int(w.buyers) {
        w.bags[i].gems = 1
    }

    return w
}

model :: proc() -> net.Model(World, u8, bool, r.Seat, 2) {
    return {step = step, action = purchase, action_valid = proc(a: bool) -> bool {
            return a
        }, control_valid = proc(c: u8) -> bool {
            return c == 0
        }, hold = proc(c: u8) -> u8 {
            return c
        }, state_valid = valid}
}

step :: proc(w: ^World, _: [2]u8, joins, leaves: r.Seats, _: ^r.Step(r.Seat)) {
    w.connected += joins
    w.connected -= leaves
}

// Event key of a sale. The buying seat is the event source, and one accepted
// request sells at most one torch.
SALE_KEY :: 1

purchase :: proc(w: ^World, seat: r.Seat, use: bool, ctx: ^r.Step(r.Seat)) -> bool {
    if !use || seat not_in w.connected {
        return false
    }

    if !shop.buy(&w.stock, &w.bags[seat]) {
        return false
    }

    r.emit(ctx, source = r.seat_source(seat), key = SALE_KEY, value = seat)
    return true
}

valid :: proc(w: World) -> bool {
    if w.buyers < 1 || w.buyers > 2 || w.stock.price != 1 || w.connected - r.seats_below(int(w.buyers)) != {} {
        return false
    }

    total := int(w.stock.remaining)

    for bag, i in w.bags {
        if int(bag.torches) + int(bag.gems) != int(i < int(w.buyers)) {
            return false
        }

        total += int(bag.torches)
    }

    return total == 1
}
```

Read the model's type arguments from left to right. The state is `World`, the tick control is a `u8`, the discrete action is a `bool`, the event payload is the buyer's `r.Seat`, and the model has two seats. The shop has no continuous movement, so zero is its only valid tick control. A click is a discrete action. Holding the last control between ticks can never buy another torch.

Seats count from 0: the first buyer is seat 0 and indexes `bags[0]`. The session passes `step` the seats that joined and left this tick as `r.Seats` sets, and `step` adds and removes them from `connected`. `purchase` receives the issuing seat, which the framework guarantees is one of the model's two seats, so it only checks that the request is valid and the seat is connected. A successful `shop.buy` changes stock and bag in the same World. Only then does `r.emit` record a sale occurrence. The `source` (`r.seat_source(seat)`, the buying seat's event source, which is never the 0 the framework reserves) and `key` (`SALE_KEY`) supplied to `emit` identify the occurrence within its simulation tick. They stay reproducible when the tick runs again.

`valid` describes the accounts you expect to restore or accept. Each active buyer's gems plus torches must total one. Stock plus **both** buyers' torches must also total one. If you change the price or add a second torch, update the starting funds, validation rules and content identity together.

## 2. Open the session, draw the shop and confirm the sound

Replace `scripts/shop_game.odin` with this complete file. The existing button still calls `buy()`, and the panel still reads the displayed stock and bag. Keep the original `main.tscn`, `view.gd`, `project.godot` and `purchase.wav`.

**File `scripts/shop_game.odin`**

```odin
//gd:extends Node2D
//gd:class ShopGame
package shop_game

import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"
import rgd "godot:replay/godot"
import scene "godot:replay/godot/scene"
import sim "../shared/sim"

ShopGame :: struct {
    owner:        gd.Node2d,
    sound:        gd.Audio_Stream_Player `gd:"onready=Sound"`,
    session:      rgd.Session(sim.World, u8, bool, r.Seat, 2),
    sale:         scene.Audio_Route(net.Net_Event(r.Seat)),
    presentation: scene.Presentation(net.Net_Event(r.Seat), 1),
    drawn:        sim.World,
    seat:         r.Seat,
    ready:        bool,
}

shop_game_ready :: proc(self: ^ShopGame) {
    role := gd.launch_param("SHOP_ROLE", "role", "solo")
    options := rgd.SESSION_OPTIONS

    switch role {
    case "solo":
        options.role = .Solo
    case "host":
        options.role = .Host
    case "join":
        options.role = .Client
    case:
        return
    }

    port := gd.launch_int("SHOP_PORT", "port", 49512)

    if port < 1 || port > 65535 {
        gd.error("Invalid shop port")
        return
    }

    options.port = u16(port)
    options.network.content = 0x53484f505f303031

    if rgd.session_open(
           &self.session,
           r.Frame(sim.World){state = sim.initial(role == "solo")},
           sim.model(),
           options,
       ) !=
       .None {
        return
    }

    sound := gd.audio_stream_player_get_stream(self.sound)
    defer gd.release_ref(sound)

    if !scene.audio_route_bind(
        &self.sale,
        self.owner,
        options.network.epoch,
        {stream = sound, pitch = 1},
        proc(e: net.Net_Event(r.Seat)) -> bool {
            return e.kind == .Gameplay
        },
        .Confirmed,
    ) {
        rgd.session_close(&self.session)
        return
    }

    self.presentation = {
        epoch  = options.network.epoch,
        routes = {scene.presentation_route(&self.sale)},
    }
}

shop_game_process :: proc(self: ^ShopGame, dt: f64) {
    if !self.session.ready {
        return
    }

    if rgd.session_frame(&self.session, dt, 0) != .None ||
       !scene.presentation_frame(&self.presentation, &self.session, dt) {
        gd.error("Shop frame failed")
        return
    }

    self.ready = scene.present_values(
        &self.session,
        .Predicted,
        self,
        proc(g: ^ShopGame, seat: r.Seat, world: sim.World) {
            g.drawn, g.seat = world, seat
        },
    )
}

shop_game_finalize :: proc(self: ^ShopGame) {
    scene.audio_route_destroy(&self.sale)
    rgd.session_close(&self.session)
}

@(gd_method)
shop_game_buy :: proc(self: ^ShopGame) {
    if self.ready {
        rgd.session_issue(&self.session, true)
    }
}

@(gd_method)
shop_game_read :: proc(self: ^ShopGame, field: string, buyer: gd.Int) -> gd.Int {
    switch field {
    case "ready":
        return gd.Int(self.ready)
    case "seat":
        return gd.Int(r.seat_number(self.seat))
    case "stock":
        return gd.Int(self.drawn.stock.remaining)
    case "sounds":
        return gd.Int(self.sale.pool.played)
    }

    // The view counts buyers from 1, as people do: buyer 1 is seat 0.
    if buyer < 1 || buyer > 2 {
        return -1
    }

    bag := self.drawn.bags[buyer - 1]

    switch field {
    case "gems":
        return gd.Int(bag.gems)
    case "torches":
        return gd.Int(bag.torches)
    }

    return -1
}
```

`session_open` binds the initial frame, the model, and the selected role. The content value identifies this version of the shop rules to other peers. Use the same value on compatible peers and a new identity when their rules diverge. For a startup failure, read `rgd.session_setup_message(&self.session)` immediately after the error and send it to your game's status UI.

For example, put the following inside the failed `session_open` branch above, before its `return`:

```odin
gd.print(rgd.session_setup_message(&self.session))
```

The frame loop and the input handler have four responsibilities.

1. `session_issue` submits a click. Its return values identify submission and local errors. The authority still has to decide which purchase is accepted.
2. `session_frame` receives network traffic and advances the simulation. The root supplies zero as the tick control.
3. `scene.presentation_frame` drains the delivered event changes into the registered sound route. The route accepts only gameplay events and waits for confirmation. In this model a sale is the only gameplay event. A second event type would need a more selective predicate.
4. `scene.present_values` copies one World from the chosen clock and passes it to the draw callback. The HUD gets stock, gems and torches from that same value. That keeps the display coherent even for a buyer whose predicted purchase later loses. The callback also receives the local seat. The view counts buyers from 1, as people do, so `shop_game_read` reports `r.seat_number(seat)` and reads buyer 1 from `bags[0]`.

The fixed sound route retains its stream and owns its playback pool. The temporary reference returned by the Godot getter is released after setup. Keep the route and its presenter in stable script fields until `finalize`. Destroy the route and close the session there.

## 3. Run a solo sale and a contested sale

Build from the game directory using the command for your setup.

```sh
# Installed addon
SKIP_CORE=1 bash addons/odin_godot/build/build_scripts.sh "$PWD"
```

```sh
# Source checkout
bash "$shop_sdk/build/build_scripts.sh" "$PWD"
```

After the build lists the compiled libraries, import and run a solo round. Stock and your gem should each go from one to zero, your bag should gain one torch, and the sound should play once.

```sh
"$GODOT" --headless --editor --path . --import
"$GODOT" --path .
```

Close the solo process. `shop_game_ready` reads the role and port with `gd.launch_param` and `gd.launch_int`, so each setting can come from a command-line argument as well as an environment variable. To start both buyers from the editor, choose **Debug > Customize Run Instances...**, check **Enable Multiple Instances**, set the instance count beside it to `2`, and set the two rows' **Launch Arguments** to `-- --role=host` and `-- --role=join`. Then press **Run Project**. The leading `--` passes the rest of the line to the game. [Run two roles](godot.md#run-two-roles) describes the dialog in more detail.

Alternatively, start the two commands in separate terminals, both in this game directory.

```sh
# Host terminal
"$GODOT" --path . -- --role=host --port=49512
```

```sh
# Joining terminal
"$GODOT" --path . -- --role=join --port=49512
```

`SHOP_ROLE` and `SHOP_PORT` set the same values from the environment and take precedence over the arguments. The roles are `solo`, `host` and `join`; the default role is `solo` and the default port is `49512`.

First let only the joining player buy. The host should see its original gem and no torch. The joining player should see one torch and no gem. Both should see an empty shop. Restart both processes and race for the torch. A player who predicts success can see their own wallet debited. If the other buyer wins, correction restores the losing player's gem and removes their torch. Each screen hears one confirmed sale. [Repeat the race with 100 ms one-way delay](../multiplayer/solo-shop.md#check-a-conversion-under-latency).

## 4. Choose feedback for another mechanic

Change the clock argument on `present_values` from `.Predicted` to `.Observed`, rebuild both peers, and repeat the race. The client now draws the observed shop and waits to display the transfer. The purchase rule and the sound policy can stay exactly as written. Choose this policy for a trade confirmation screen. Choose prediction when an immediate display of a provisional result helps the player.

For an interruptible muzzle flash or pickup spark, register a visual route that follows the event journal alongside the confirmed sound. A cancellation can retract a visual. A sound that has reached a player's speakers has already been heard. [Bind a reversible visual and a confirmed sound](presentation.md#add-a-pickup-flash-and-sound).

| Symptom | What to inspect |
| --- | --- |
| The client stays on **Opening shop…** | Check that both builds use the same port, content ID and compatible model. The view becomes ready when the session supplies a frame. The host must be running before this example's client joins. |
| The coin or item disappears one frame before the bag changes | Check which frame each UI field reads. Bind the entire trade display through the same `present_values` callback and use its copied World for every label. |
| The sale sound plays twice | Check for a direct `play` in the button or model as well as the audio route. Emit once per successful purchase and let the confirmed route own playback. |
| The sale arrives but the route never plays | Check the stream, a matching event predicate, the configured voice type, the return from `audio_route_bind`, and that `presentation_frame` runs after each successful session frame. A separate event reader may already have drained the changes. |
| The next session frame reports an error while effects are pending | Consume the previous frame's delivered changes before advancing again. Use one presenter for the session and register all its consumers there. |
