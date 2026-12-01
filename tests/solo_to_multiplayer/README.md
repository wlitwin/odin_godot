# Convert the last-torch shop from solo to multiplayer

Start with an ordinary playable Godot/Odin shop. A single buyer has one gem.
The shop has one torch at a price of one gem. A successful click buys it and
plays a sound. The stock, bag and purchase rule are in ordinary Odin. Run the
solo version before changing it.

For the conversion, give two buyers one gem each and keep one shared torch.
The buyer who gets it pays exactly once. Show a coherent stock and bag on
each screen, provide feedback on a contested purchase, and play one sound
per peer for a successful sale. Preserve solo play. Choose which feedback
appears immediately and which waits for acceptance.

## Participate

Work inside `nix develop` from the repository. Pick a fresh workspace outside
the repository and an anonymous participant ID. Use the same ID in both arms.
Half the group should use Replay first. The other half starts with Kit.
Do each conversion from its own copy. The second arm starts from the original
solo project. Keep the reference solutions closed during an independent trial.

```sh
trial=tests/solo_to_multiplayer/trial.py
python3 "$trial" start kit /tmp/buyer-kit --participant buyer-a
python3 "$trial" check /tmp/buyer-kit
"$GODOT" --path /tmp/buyer-kit
python3 "$trial" begin /tmp/buyer-kit
```

Click **Buy a torch** in the solo game. Close the window and run `begin`
before changing code. Install and solo verification time are recorded separately
from conversion time. For a packaged SDK, append `--sdk /path/to/addons/odin_godot`
to each `start` command. Both arms should use the same SDK.

Build your conversion with the ordinary framework APIs. Keep the `buy()`
entry point used by the button. The shared HUD and independent checker use
`read(field,buyer)`. Return a ready flag and local seat for `ready` and `seat`,
displayed stock for `stock`, and the displayed `gems` and `torches` of buyer
1 or 2. `sounds` counts actual playback starts. The checker also observes
nonzero PCM from each real audio mixer. Read the same values the player sees.

Use `SHOP_ROLE=solo|host|join`, `SHOP_PORT` and `127.0.0.1` to launch the
three configurations. The checker places the joining player behind its own raw UDP proxy, adding 100 ms
in each direction below ENet. It verifies forwarded packets and observed delay
from the proxy's receipt. The game only needs the assigned port. The host is buyer
1 and the joining player is buyer 2. A solo round has only buyer 1.

```sh
python3 "$trial" check /tmp/buyer-kit
python3 "$trial" report /tmp/buyer-kit
```

For interactive play use the `host` and `join` roles in separate windows:

```sh
SHOP_ROLE=host SHOP_PORT=49512 "$GODOT" --path /tmp/buyer-kit
SHOP_ROLE=join SHOP_PORT=49512 "$GODOT" --path /tmp/buyer-kit
```

Record active minutes, maintainer help, concepts you had to learn, which rules
you rewrote and what happened to the losing buyer in `.trial/observations.json`.
Leave an unmeasured observation as `null`. Repeat the commands in a fresh
Replay workspace, then compare both arms.

```sh
python3 "$trial" compare /tmp/buyer-kit /tmp/buyer-replay --out /tmp/buyer-a.json
```

## Interpret the result

Each check starts new Godot processes. After conversion the check runs solo,
a remote-only sale and a race. In the race the client submits twice and the
host also buys after observing submission. Both retry after settlement. The
checker records each player's visible winner history and samples conservation
each game frame. It requires one torch, one debit, one audible sale per peer
and agreement after the network settles. It retains a failed build, timeout
or failed role in its own check directory. Missing peer observations on a
failed run mean unknown coverage.

The comparison includes all changed authored project files under the project,
including the scene and adapter setup. Generated bindings, build
caches, trial instrumentation and the installed SDK are excluded. The inventory
compares source lines and the exact bytes of the original rule. A human still
needs to record gameplay rewrites elsewhere and any external tools or code.
Binary assets contribute a file change and a digest, with no text-line count. The elapsed-to-pass clock includes breaks and checking time. Record active
development time separately. A current pass requires matching tested sources.

## Run both reference conversions

```sh
AUTHORING_TRIAL_OUT=/absolute/fresh/directory nix develop --command bash tests/solo_to_multiplayer/run.sh
```

To repeat with the installed addon, set `AUTHORING_TRIAL_SDK` to its directory.
The trial copies it into the workspace so Godot can import assets locally.

This applies the reference overlays only after each solo baseline passes.
The resulting scorecard is explicitly labeled automated. Human observations
remain uncollected. The Kit reference uses a revision-guarded purchase and a
replicated stock edge. The Replay reference uses the same purchase rule from a
replayable action, draws the entire shop from one frame, and binds confirmed
sale occurrences to audio.

In the [recorded macOS reference run](reference-results.json), Kit changed four
authored project files and Replay changed two. Both kept the entire purchase
rule unchanged. Both passed the remote-only and contested sales with no observed
partial balance frames or duplicate playback starts. The Kit client observed
the host win. The Replay client first saw itself win, then saw the accepted
host purchase. Measured median raw-link delay was about 100–102 ms per
direction. These counts apply to this solo shop, which already kept its
purchase rule separate from its Godot view. The scorecard's human fields are
empty.
