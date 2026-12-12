<!-- howto: base=build/template/replay -->
# A menu to host or join

The game starts with a small menu: **Host**, an address field and **Join**. A
button opens the game, and **Leave** closes it and brings the menu back.
Starting with `--role=host` still skips the menu.

Starts from [the Replay core](core.md). The rules do not change.

## The idea

The starter opens its session as soon as the scene is ready, in the role its
launch settings or its Session group name. A menu means opening the session
later, when a button says how. So the ready procedure is cut in two: one half
checks the scene and decides whether to wait, the other opens the session.

## 1. Wait when no role is given

Select the root node of `main.tscn` and set **Role** in the **Session** group
to **Lobby**. The starter has it on Solo, which is why it plays alone when
started with no settings.

**In `scripts/starter.odin`**

```odin
    status_reported:  gd.Signal1(string) `gd:"args=message"`,
    // Whether the menu should show: true while no game is open.
    menu_presented:   gd.Signal1(bool) `gd:"args=showing"`,
```

**In `scripts/starter.odin`**

```odin
replay_starter_ready :: proc(self: ^ReplayStarter) {
    if self.coin == nil {
        replay_starter_emit_status_reported(self, "Cannot start: Coin needs the PickupView script.")
        gd.print("REPLAY_STARTER_ERROR Coin needs the PickupView script.")
        return
    }

    // With a role (a launch setting, or the Session group's Role) the game
    // opens at once, as before. With none, Role is Lobby: show the menu and
    // wait for a button.
    role, problem := rgd.settings_role(&self.settings, "REPLAY_STARTER")

    if problem == "" && role == .Lobby {
        replay_starter_emit_status_reported(self, "Host a game, or join one.")
        replay_starter_emit_menu_presented(self, true)
        return
    }

    starter_open(self, rgd.SESSION_OPTIONS)
}
```

## 2. Open when asked

This is the rest of the old ready procedure. It gains a parameter, which it
hands to `rgd.settings_options`, and it hides the menu once the session is
open.

**In `scripts/starter.odin`**

```odin
// Open the session. `wanted` carries what the menu chose, a role and perhaps
// an address; a launch setting of the same name still wins over it.
starter_open :: proc(self: ^ReplayStarter, wanted: rgd.Session_Options) {
    rules, level, report := starter_content(self.coin)

    if report.error != .None {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", rgd.report_message(&report)))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s: %s", rgd.report_path(&report), rgd.report_message(&report)))
        return
    }

    // The role, port and address: the REPLAY_STARTER_ROLE, _PORT and _ADDRESS
    // environment variables, else `-- --role=host` and the like on the command
    // line, else on web the page URL query (`?role=host`), else the Session
    // group in the Inspector.
    options, problem := rgd.settings_options(&self.settings, "REPLAY_STARTER", wanted)

    if problem != "" {
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s.", problem))
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %s", problem))
        return
    }

    // The link settings: REPLAY_STARTER_LATENCY and _JITTER in milliseconds,
    // _LOSS and _DUPLICATE in percent, or `--latency=60` and the like. They
    // make this window's connection worse, to try the game on a bad one.
    options = rgd.settings_link(options, "REPLAY_STARTER")

    options.network.content = game.content(game.initial(level, rules))

    if error := rgd.session_open(
        &self.session,
        r.Frame(game.World){state = game.initial(level, rules)},
        game.model(),
        options,
    ); error != .None {
        detail := rgd.session_setup_message(&self.session)
        gd.print(fmt.tprintf("REPLAY_STARTER_ERROR %v: %s", error, detail))
        replay_starter_emit_status_reported(self, fmt.tprintf("Cannot start: %s", detail))
        return
    }

    if !effects_open(
        &self.effects,
        self.effect_anchor,
        self.pickup_flash,
        self.pickup_sound,
        self.flash_seconds,
        options.network.epoch,
    ) {
        replay_starter_emit_status_reported(
            self,
            "Cannot start pickup effects. Check Pickup Flash and Pickup Sound in the Inspector.",
        )
        gd.error("REPLAY_STARTER_ERROR pickup effects could not initialize")
        rgd.session_close(&self.session)
        return
    }

    self.ready = true
    replay_starter_emit_menu_presented(self, false)
}
```

At the end of the file, the three things a button can ask for:

**In `scripts/starter.odin`**

```odin
// The menu's Host button.
@(gd_method)
replay_starter_host :: proc(self: ^ReplayStarter) {
    if self.ready {
        return
    }

    wanted := rgd.SESSION_OPTIONS
    wanted.role = .Host
    starter_open(self, wanted)
}
```

**In `scripts/starter.odin`**

```odin
// The menu's Join button, with the address typed beside it.
@(gd_method)
replay_starter_join :: proc(self: ^ReplayStarter, address: string) {
    if self.ready {
        return
    }

    wanted := rgd.SESSION_OPTIONS
    wanted.role = .Client

    if address != "" {
        wanted.address = address
    }

    starter_open(self, wanted)
}
```

**In `scripts/starter.odin`**

```odin
// Close the game that is open and show the menu again.
@(gd_method)
replay_starter_leave :: proc(self: ^ReplayStarter) {
    if !self.ready {
        return
    }

    replay_starter_finalize(self)
    replay_starter_emit_status_reported(self, "Host a game, or join one.")
    replay_starter_emit_menu_presented(self, true)
}
```

`replay_starter_finalize` is the starter's own cleanup: it closes the session
and the effects, so the next press of a button starts from nothing.

## 3. The menu

The view builds the controls the first time the game says whether the menu
should show.

**Replace `presentation.gd`**

```gdscript
extends Node

@export var status: Label
@export var coin: Node2D
@export var first_player: Node2D
@export var second_player: Node2D

# The menu and the Leave button, made the first time the game reports whether
# the menu should show.
var menu: VBoxContainer = null
var leave: Button = null

func _ready() -> void:
	var session = get_parent()
	if not session.has_signal(&"player_presented"):
		status.text = "Build the Odin scripts to play."
		return
	session.player_presented.connect(present_player)
	session.board_presented.connect(present_board)
	session.status_reported.connect(show_status)
	session.menu_presented.connect(present_menu)

func present_player(index: int, x: float, connected: bool) -> void:
	var player := first_player if index == 0 else second_player
	player.position.x = x
	player.visible = connected

func present_board(player: int, first_bag: int, second_bag: int, coin_visible: bool) -> void:
	coin.visible = coin_visible
	var who := "watching" if player == 0 else "player %d" % player
	status.text = "REPLAY STARTER · %s · bags %d / %d\nArrows move · Space takes the coin near the center" % [who, first_bag, second_bag]

func show_status(message: String) -> void:
	status.text = message

func present_menu(showing: bool) -> void:
	var session := get_parent()
	if menu == null:
		menu = VBoxContainer.new()
		menu.name = "Menu"
		menu.position = Vector2(240, 90)
		var host := Button.new()
		host.name = "Host"
		host.text = "Host"
		host.pressed.connect(func() -> void: session.host())
		var address := LineEdit.new()
		address.name = "Address"
		address.text = "127.0.0.1"
		var join := Button.new()
		join.name = "Join"
		join.text = "Join"
		join.pressed.connect(func() -> void: session.join(address.text))
		menu.add_child(host)
		menu.add_child(address)
		menu.add_child(join)
		session.add_child(menu)
		leave = Button.new()
		leave.name = "Leave"
		leave.text = "Leave"
		leave.position = Vector2(560, 20)
		leave.pressed.connect(func() -> void: session.leave())
		session.add_child(leave)
	menu.visible = showing
	leave.visible = not showing
	if showing:
		first_player.visible = false
		second_player.visible = false
```

## While a join is on its way

The starter already says what is going on: until there is a game to show, its
status label carries `rgd.session_wait_message`, which reads `Connecting…`,
then the host's reason when it refuses (`The game is full.`), or that the
connection ended. **Leave** works in each of those states.

## A full lobby

For names, a roster with a **Start** button, chat, a scoreboard, invitations
and saved games, Replay has a session shell, `godot:replay/godot/shell`. It
owns the shared lobby, chat and scoreboard widgets (the ones Kit games use),
keeps each player's name and identity between runs, and hands the game a
`Launch` to open when a player has chosen.

It asks more of the game than this page does: lobby, chat and scoreboard
scenes laid out the way the shell expects, and about ten short handlers.
`replay/godot/shell/README.md` lists both. `examples/replay_quickdraw` is the
smallest game that uses it: `scripts/quickdraw.odin` opens the shell and the
runs, `scripts/ui.odin` has the handlers.

## Check it

Rebuild, then start two windows with no settings:

```sh
$GODOT --path . &
$GODOT --path .
```

Press **Host** in one and **Join** in the other: both show both players.
Press **Leave** in the second: its menu is back, and its player disappears
from the first. Start a window with `-- --role=host`: no menu.

## Pitfalls

- **Role must be Lobby.** With any other Role in the Session group the game
  opens at once and the menu never shows.
- **A launch setting still wins.** `--role=join --address=...` joins at once,
  which is what a test or a shortcut wants.
- **Leaving gives up the seat.** A player who leaves and joins the same host
  again is a new player to it: the seat they had stays reserved, and with
  two seats the host answers `The game is full.` Coming back to a seat needs
  an identity that lasts between runs, which the session shell keeps.
- **Close before opening again.** `starter_open` must not run while a
  session is open; the three button procedures check `self.ready` first.
- **The host's game ends when the host leaves.** The others see that the
  connection ended and can go back to the menu.

## Related

- Starting in a role without a menu, and every launch setting:
  [roles](roles.md).
- A seat that was left, and what the rules do about it:
  [when a player leaves](leaves.md).
- Parties, rooms and coming back to a seat:
  [recovery](../../replay/recovery.md).
