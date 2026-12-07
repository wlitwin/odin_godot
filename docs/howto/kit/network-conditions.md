<!-- howto: notes -->
# Test under bad network conditions

Two windows on one machine have a perfect connection, and a perfect
connection hides most multiplayer mistakes. Every game built on
[the Kit core](core.md) can add delay, jitter and loss to a window with a
launch setting. No code changes.

## The settings

| Setting | Unit | Effect on the window it is given to |
| --- | --- | --- |
| `latency` | milliseconds | Everything it receives arrives this much later. |
| `jitter` | milliseconds | Each packet arrives up to this much later still, at random. |
| `loss` | percent, decimals allowed | That share of packets never arrives. |
| `burst` | packets | Losses come in runs of about this many, as on bad Wi-Fi. `1` means evenly spread. |
| `bandwidth` | bytes per second | A cap on what it can receive; more than that queues up and arrives late. |

A setting delays what that window **receives**. Give it to both windows to
delay both directions: 100 on each is a 200 ms round trip.

```sh
$GODOT --path . -- --role=host --latency=60 &
$GODOT --path . -- --role=join --latency=60 --jitter=20 --loss=2
```

The same settings as environment variables use the game's prefix
(`HELLO_LATENCY=60`), and a browser build reads them from the page address
(`?latency=60`). See [launch settings](roles.md#every-launch-setting).

## Conditions worth trying

| Like | Each window gets |
| --- | --- |
| Good home connections, same country | `--latency=20 --jitter=5` |
| Across a continent | `--latency=60 --jitter=10 --loss=0.5` |
| Bad Wi-Fi | `--latency=40 --jitter=30 --loss=3 --burst=4` |
| A phone connection | `--latency=120 --jitter=40 --loss=1` |
| A slow or congested line | `--latency=60 --bandwidth=16000` |

## What to look for

| Do this | It should look like this | If not |
| --- | --- | --- |
| Move your own square | It responds at once, whatever the latency. | Your own movement is waiting for the host. Own movement belongs in `owner` fields ([the core](core.md#three-kinds-of-field)). |
| Watch the other square | Smooth, a little behind. | Jumps mean the value is not an `owner` field, or it is written from two places. |
| Use a [command](commands.md) | The result shows after about one round trip. | A result that shows at once on the asking window and nowhere else was written locally; only the rule may change it. |
| Press a key twice quickly | Two requests, two answers. | Code that assumes the answer has arrived by the next frame breaks here. |
| Join late, with loss | The newcomer sees the current state: counts, health, lit lamps. | State that only arrives through a change callback is missing; also set it in `<entity>_born` ([pickups](pickups.md#pitfalls)). |
| Take the same pickup with two squares at once | Exactly one gets it. | The decision is being made on a client. Decide on the host. |

## In an automated test

Give each window the settings in its environment. The tests of these pages
run most recipes with 120 ms of latency on both windows:

```sh
HELLO_ROLE=host HELLO_LATENCY=120 $GODOT --headless --path . --script test/driver.gd &
HELLO_ROLE=join HELLO_LATENCY=120 HELLO_LOSS=2 $GODOT --headless --path . --script test/driver.gd
```

[Test with two headless windows](../../kit/testing.md) describes the harness.

## Pitfalls

- **Test above 100 ms.** Below that, many timing mistakes still look fine.
- **Delay alone is not enough.** Loss and jitter reorder and drop movement
  updates; test with both before calling a feature done.
- **The settings need `env`.** They are read only when the attach call was
  given a prefix, as in `kboot.Options{env = "HELLO"}`.
- **These are simulated conditions.** They do not replace one play session
  over a real connection between two homes.

## Related

- How the simulation works and its limits:
  [`kit/netgd`: link simulation](../../kit/netgd.md).
- The same settings in a Replay game:
  [`godot:launch`](../../libraries/launch.md#settings-with-one-meaning-in-both-frameworks).
- Reading the cost of your game on the wire:
  [bandwidth and relevance](../../multiplayer/concepts/bandwidth-and-relevance.md).
