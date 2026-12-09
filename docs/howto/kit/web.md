<!-- howto: notes of examples/hello_net -->
# Play in a browser

The same game runs in a browser tab. One player presses **Host** and gets a
short room code; a friend types the code and presses **Join**. The core needs
no code for this. This page lists what to set up and the commands.

Starts from [the Kit core](core.md).

## What is different in a browser

A browser tab cannot listen on a port, so players cannot dial each other by
address. They meet through a small server, the signaling server, which hands
the host a room code and introduces everyone who joins with it. After that
the players' browsers talk to each other directly.

| | Desktop build | Browser build |
| --- | --- | --- |
| **Host** | listens on a port | opens a room on the signaling server |
| **Join** | dials an address and port, or a join code | joins the room by its code |
| What carries the game | ENet | WebRTC |
| Launch settings | `--role=host`, `HELLO_ROLE=host` | the page address: `?role=host` |

Kit's default session flow picks the right column by itself. A game that
writes its own `on_host` and `on_join` calls `kboot.boot_host_web` and
`kboot.boot_join_web` in a browser build (`gd.IS_WEB`).

## 1. Run a signaling server

For trying it on one machine, the repository has a small one:

```sh
node tests/webrtc/signal_server.mjs 9080
```

It prints `signal: listening on ws://127.0.0.1:9080/rtc`. For players on
different networks the server must be reachable by all of them at a public
`wss://` address; what it has to speak is described under
[WebRTC in the authoring guide](../../authoring-guide.md#webrtc--web-co-op-gdwebrtc_host--gdwebrtc_join).

## 2. Tell the game where it is

Select the root node of `hello.tscn` and set **Signaling** in the **Session**
group to the server's address, for example `ws://127.0.0.1:9080/rtc`. The
lobby then shows a field for the room code.

The page address can set it too, which is handy for testing:
`index.html?signaling=ws://127.0.0.1:9080/rtc`.

## 3. Export for the web and serve it

Add a **Web** preset in **Project > Export** with **Extensions Support** on,
then:

```sh
$GODOT --headless --path . --export-release "Web" out/index.html
bash addons/odin_godot/build/serve.sh out
```

The export builds the game's scripts for the browser, which needs the Odin
compiler and Emscripten; [browser export](../../exporting.md#browser-export)
has the toolchain, the two HTTP headers a host must send, and the setting for
itch.io. In a checkout of the framework the serve script is
`tests/web/serve.sh`.

## 4. Host and join

Open `http://localhost:8099/index.html` in two tabs.

1. Press **Host** in the first. A moment later the chat box shows the room
   code. (This game starts as soon as it is hosted; a game that waits in its
   lobby for **Start** shows the code on the lobby's status line.)
2. Type the code into the second tab's code field and press **Join**.

Both tabs show both squares, and each answers its own tab's arrow keys.

The same from the address bar, without pressing anything:

```sh
http://localhost:8099/index.html?role=host
http://localhost:8099/index.html?role=join&code=ABCD
```

## What the lobby says when it cannot

| Status line | Cause |
| --- | --- |
| `A browser game needs a signaling server: set Signaling in the Session group` | **Host** or **Join** with no signaling address. |
| `Type the host's room code to join` | **Join** with an empty code field. |
| `Could not reach the signaling server` | The address is wrong or the server is down. |

## Pitfalls

- **Desktop and browser players do not meet.** With the default flow a
  desktop build hosts over ENet and a browser build over WebRTC. Export every
  player's build for the same platform.
- **A room needs the server only to get started.** Once two browsers are
  connected, the game's traffic goes between them. The server has to be up
  when somebody hosts or joins.
- **Launch settings come from the page address.** There is no command line
  and no environment in a tab: `?role=`, `?signaling=`, `?code=` and `?name=`
  replace `--role` and the rest.
- **`serve` and `watch` are desktop roles.** A browser build of the default
  flow hosts and joins; a dedicated server and spectating use ENet.
- **Test it in real browsers before you ship.** A web build can fail in ways
  the desktop build does not: test in the browsers your players use.

## Related

- The export itself, its toolchain and its caveats:
  [exporting](../../exporting.md#browser-export).
- Room codes, retries and the calls behind the default flow:
  [`kit/boot`: web room codes](../../kit/boot.md#web-room-codes-and-connection-retries).
- [Start as host, guest, alone or server](roles.md) for the launch settings.
