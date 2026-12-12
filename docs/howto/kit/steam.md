<!-- howto: notes -->
# Play through Steam

The host creates a Steam lobby and invites friends from the overlay; a friend
presses **Join Game** and is in. Nobody types an address or a code. The rest
of the game does not change: the same session, entities, commands and chat.

This page has no tested project. Connecting through Steam needs a running
Steam client and two accounts, which the test suite does not have, so the
code lives in one place: the worked example in
[`kit/steamgd`](../../kit/steamgd.md#worked-example-cavecrawl), taken from
`examples/cavecrawl`. What follows is the list of what you need and what
your game has to do.

## What you need

| Thing | Why |
| --- | --- |
| The GodotSteam **MultiplayerPeer** GDExtension in the project | It provides the `Steam` singleton and `SteamMultiplayerPeer`. The plain GodotSteam build has only the first. |
| An app id | `steam_appid.txt` beside the game with `480` (Spacewar, Valve's test app) while testing, your own app id when you ship. |
| Two Steam accounts that are friends, both logged in | To try an invite. |

The game still builds and runs without GodotSteam installed:
`steamgd.available()` is false then, and the game shows its ordinary lobby.

## What the game has to do

Kit's default session flow hosts over ENet on a desktop and over WebRTC in a
browser. For Steam the game writes its own **Host** handler and three
handlers for Steam's lobby signals.

| When | The game calls |
| --- | --- |
| At start | `steamgd.available()`, then `steamgd.init(app_id)`, then `steamgd.listen(&subscription, node, "on_lobby_created", "on_lobby_joined", "on_join_requested")` |
| **Host** is pressed | `steamgd.create_lobby(max_members)`. Hosting continues when Steam answers. |
| `on_lobby_created` reports success | `kboot.boot_open_host(&self.boot, &steamgd.TRANSPORT, {}, name)`, then `steamgd.invite_overlay(lobby_id)` |
| A friend pressed **Join Game** (`on_join_requested`) | `steamgd.join_lobby(lobby_id)` |
| `on_lobby_joined`, for a lobby somebody else owns | `kboot.boot_open_join(&self.boot, &steamgd.TRANSPORT, steamgd.endpoint_of(lobby_id), name, token)` |
| Back to the menu, or quitting | `steamgd.leave_lobby(lobby_id)`, and `steamgd.unlisten(&subscription)` when the game node goes |

`boot_open_host` and `boot_open_join` are the calls every transport goes
through, so the lobby, the roster, the chat and reconnect identities behave
as they do over ENet.

## Pitfalls

- **The host also gets `on_lobby_joined`.** A host joins the lobby it
  creates. Compare `steamgd.lobby_owner(lobby_id)` with
  `steamgd.my_steam_id()` and do nothing for your own lobby, or the host
  tries to connect to itself.
- **Leaving the game does not leave the lobby.** Replacing the connection
  drops it, but friends still see you in the lobby until you call
  `steamgd.leave_lobby`.
- **No hand-over to a new host.** [Host migration](migration.md) is not
  available through Steam: Kit has no verified way to tell the others where
  the new host is. When the host leaves, the game ends for everyone.
- **The automated tests do not cover it.** Try it with two accounts before
  you rely on it, and again after updating GodotSteam: Kit calls GodotSteam
  by name, and a renamed method fails at run time, not at build time.
- **Steam must be running.** `steamgd.init` returns false when it is not, or
  when there is no app id. Fall back to the ordinary lobby.

## Related

- Every call, the signal handlers' parameters and the full example:
  [`kit/steamgd`](../../kit/steamgd.md).
- The two calls a transport goes through:
  [`kit/boot`: starting connections](../../kit/boot.md#starting-connections).
- The same game without Steam: [roles and launch settings](roles.md), and
  [play in a browser](web.md).
