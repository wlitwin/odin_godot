---
sidebar: false
prev: false
next: false
---

# Site map

Browse all the documentation by topic. Every section is expanded so you can scan
the whole map or use your browser's Find command to locate a subject.

## Start here

| Page | Topics |
| --- | --- |
| [Documentation home](index.md) | The SDK's five layers and where to begin |
| [Learning paths](learn/index.md) | Tutorials in order, from a first script to multiplayer and physics |
| [Choosing Kit or Replay](multiplayer/index.md) | State ownership, prediction, authority, and framework tradeoffs |
| [Qualify a small multiplayer game](multiplayer/shipping-trial.md) | Measure shipping budgets and run independent co-op, competitive, and developer trials |
| [Example projects](examples/index.md) | Small examples, complete games, and engine interop |
| [API reference](api/index.md) | Search public types, functions, aliases, constants, and variables |
| [API package index](api/generated/index.md) | Every generated package reference, grouped by SDK layer |

## Odin and Godot

| Page | Topics |
| --- | --- |
| [Scripting overview](scripting/index.md) | Script state, engine nodes, compilation, and the bridge |
| [Your first Odin scene](scripting/first-scene.md) | An empty project, a visible moving square, and an Inspector property |
| [Getting started](getting-started.md) | Nix, compiler setup, extension manifests, and project wiring |
| [Authoring reference](authoring-guide.md) | Lifecycle callbacks, exports, signals, methods, resources, autoloads, RPCs, and engine helpers |
| [Development workflow](workflow.md) | Building, reload on save, editor settings, completion, and validation |
| [Debugging](debugging.md) | Logging, native breakpoints, IDE setup, and crash backtraces |
| [Script modules](modules.md) | Subpackages, shared types, independent libraries, and module reload |
| [Exporting](exporting.md) | Desktop and browser builds, WebAssembly, export presets, and serving headers |
| [Distribution](distribution.md) | Installing the addon, compiler compatibility, cross-compilation, and platform support |

## How-to guides

| Page | Topics |
| --- | --- |
| [How-to guides](howto/index.md) | Task pages with complete, tested code, and which mechanism fits which job |
| [The Kit core project](howto/kit/core.md) | The full listing every Kit how-to page starts from, the generated names and the three kinds of field |
| [The Kit simulation core](howto/kit/core-sim.md) | The full listing of the project where the host moves every player: inputs, a tick procedure, prediction, and which how-to pages carry over |
| [Roles and launch settings](howto/kit/roles.md) | Host, join, solo, watch, serve; every launch setting and where it can be written |
| [Play in a browser](howto/kit/web.md) | A signaling server, the Signaling setting, the web export, and hosting and joining by room code |
| [Play through Steam](howto/kit/steam.md) | What a Steam lobby and overlay invite need from the game; notes without a tested project |
| [Chat and announcements](howto/kit/chat.md) | A chat key, typing without moving, join and leave lines from the host |
| [Players who leave and come back](howto/kit/leaving.md) | Kept seats, fading an absent player, removing and restoring their square |
| [When the host leaves](howto/kit/host-leaves.md) | Returning the other players to the lobby, and what ends a session |
| [Test under bad network conditions](howto/kit/network-conditions.md) | Latency, jitter, loss, burst and bandwidth settings, and what to look for |
| [Pickups](howto/kit/pickups.md) | A host-spawned entity, a host step, a replicated count and its change callback |
| [A creature the host controls](howto/kit/npc.md) | A host-owned entity whose movement every window shows smoothly |
| [Rounds and a shared clock](howto/kit/rounds.md) | One entity for the state of the match, counted in network ticks |
| [Player names](howto/kit/names.md) | Reading a player's record and where a name comes from |
| [Scoreboard](howto/kit/scoreboard.md) | Session stats and the stock scoreboard |
| [Put players on teams](howto/kit/teams.md) | A team field the host assigns, team spawn markers and colours |
| [Follow your own player with the camera](howto/kit/camera.md) | One camera per window, moved to that window's own square |
| [Keep the game going when the host leaves](howto/kit/migration.md) | The setting that turns the hand-over on, host-only state tagged for the copy, and the optional hooks |
| [Save the game and load it later](howto/kit/save.md) | Writing the whole game to a file, hosting it again from the lobby, and how returning players get their squares back |
| [Limit, lock and remove players](howto/kit/moderation.md) | A player limit, locking the room, kicking and banning, and what the other player is told |
| [Wait in a lobby until everyone is ready](howto/kit/lobby.md) | A player profile with a ready flag, lamps in the stock lobby, and a Start that checks |
| [Make an action feel instant](howto/kit/predicted.md) | A predicted command, what its rule may read, and what a refusal looks like |
| [Ask the host to do something](howto/kit/commands.md) | A command with a rule, who may ask, and hearing the answer |
| [Give players an inventory](howto/kit/inventory.md) | Item kinds, slots in a replicated field, and a chest emptied through a command |
| [Health, damage and respawn](howto/kit/health.md) | Host-counted damage, a respawn the owning window performs, and a teleport |
| [Hand an object from player to player](howto/kit/carry.md) | Changing an entity's owner on the host |
| [An effect on every screen](howto/kit/effects.md) | A one-time event announced by the host |
| [Send a message to one player](howto/kit/messages.md) | A typed message through the host to one player, and when a message is the wrong tool |
| [Test your game with two windows](howto/kit/testing.md) | A driver, a run script and the harness's checks, with the test run as written |
| [Fire projectiles](howto/kit/projectiles.md) | Bullets spawned by the host and drawn from a shared clock, with hits decided on the host |
| [Shoot with an instant hit](howto/kit/hitscan.md) | A beam the host tests against the squares as the shooter's window showed them |
| [Shoot in a simulation game](howto/kit/sim-shoot.md) | The fire key as input, the reload as simulated state, and the hit decided once on the server with a rewind |
| [Complete example: a shooting duel](howto/kit/duel.md) | A whole game in full: movement, bullets, health, respawn and kills |
| [Complete example: one ball, many hands](howto/kit/ball.md) | A whole game in full: a contested pickup, carrying, taking away and points |
| [The Replay core project](howto/replay/core.md) | Getting and running the starter, the split between rules and script, and the two files the Replay pages change |
| [Complete example: coins for two](howto/replay/coins.md) | A whole Replay game in full: rules, script and view, with a respawning coin, a hand-over and a winner |
| [Roles and launch settings (Replay)](howto/replay/roles.md) | The starter's roles, connection and link settings, and where each can be written |
| [A menu to host or join](howto/replay/menu.md) | Opening the session from a button instead of at launch, leaving, and where the full lobby lives |
| [Let a player ask for something](howto/replay/second-request.md) | A second kind of request, its rule and its invariant |
| [When a player leaves](howto/replay/leaves.md) | The joins and leaves sets in the step, and returning a leaving player's items |
| [Make something happen after a delay](howto/replay/respawn.md) | A timer kept in the World, counted in ticks, with its range and invariant |
| [Use random numbers](howto/replay/random.md) | A generator kept in the World, drawn in the rules, the same on every machine |
| [Show something when the game changes](howto/replay/effects.md) | A second kind of event reported by the rules and a sound route that plays it once |
| [Objects that come and go](howto/replay/spawn.md) | A pool in the World: adding, visiting and removing objects, and a view that follows it |
| [Shoot](howto/replay/shoot.md) | Bullets the rules move each tick, a reload time, and hits every machine agrees on |
| [A ball that rolls and bounces](howto/replay/ball.md) | Motion written in the rules with whole numbers, and when to use Box3D or engine physics instead |
| [The Replay physics core](howto/replay/core-physics.md) | A small Replay game with a Box3D world in full: bodies from a scene, rules that push them, and a script that shows them |
| [Test the rules without starting the game](howto/replay/rules-test.md) | Unit tests of the rules with a timeline, including a corrected input |

## Multiplayer concepts

| Page | Topics |
| --- | --- |
| [Multiplayer learning path](multiplayer/concepts/index.md) | A reading order from a shared game model to deployment and recovery |
| [Authority and ownership](multiplayer/concepts/authority.md) | Input permission, authority, listen hosts, trust, and validation |
| [State and input](multiplayer/concepts/state-and-inputs.md) | Persistent state, tick controls, discrete actions, events, and ordering |
| [Ticks and clocks](multiplayer/concepts/clocks.md) | Simulation, packet arrival, prediction, confirmation, and display time |
| [Prediction and correction](multiplayer/concepts/prediction.md) | Guessed inputs, repair, history boundaries, and interaction dependencies |
| [Determinism](multiplayer/concepts/determinism.md) | Replayable dependencies, RNG, ordering, state boundaries, and physics targets |
| [Presentation and effects](multiplayer/concepts/presentation-and-effects.md) | Event identity, interpolation, speculative feedback, cancellation, and smoothing |
| [Connections and compatibility](multiplayer/concepts/connections-and-compatibility.md) | Reachability, transport, admission, identity, baselines, and compatible content |
| [Bandwidth and relevance](multiplayer/concepts/bandwidth-and-relevance.md) | Recipient cost, update rates, filtering, privacy, deltas, and baseline recovery |
| [Performance and scale](multiplayer/concepts/performance-and-scale.md) | Active work, interaction cost, correction CPU, history memory, and capacity |
| [Testing and debugging](multiplayer/concepts/testing-and-debugging.md) | Gameplay assertions, impaired networks, accepted histories, audits, and recordings |
| [Recovery and trust](multiplayer/concepts/recovery-and-trust.md) | Reconnect, persistence, checkpoint loss, succession, fencing, and external effects |

### Feature walkthroughs

| Page | Topics |
| --- | --- |
| [Feature map](multiplayer/recipes/index.md) | Choosing one behavior to implement inside a working Kit or Replay project |
| [Build a single-player shop](multiplayer/solo-shop.md) | Complete scene, purchase rule, UI, asset setup and native build |
| [Player movement](multiplayer/recipes/movement.md) | Input, authority, collision dependencies, prediction, and display |
| [Pickups and inventories](multiplayer/recipes/pickups-and-inventories.md) | Contested requests, item conservation, target mutations, and accepted consequences |
| [Weapons and damage](multiplayer/recipes/weapons-and-damage.md) | Shot identity, validation, historical aim, projectiles, and health |
| [Spawning and lifetime](multiplayer/recipes/spawning-and-lifetime.md) | Entity identity, generations, membership, despawn, and view cleanup |
| [Joining and reconnecting](multiplayer/recipes/joining-and-reconnecting.md) | Readiness, reservations, baselines, pending decisions, and host loss |
| [Scenes and rounds](multiplayer/recipes/scenes-and-rounds.md) | Simulation phases, content readiness, transition barriers, and stale actions |

## Kit multiplayer

### Tutorials and concepts

| Page | Topics |
| --- | --- |
| [Kit overview](kit/index.md) | Sessions, entities, replicated fields, commands, and package responsibilities |
| [Implement a contested purchase](kit/contested-shop.md) | Convert the working shop with typed commands, revision guards, receipts and reliable fields |
| [Two moving players](kit/quickstart.md) | Host and client setup, entity spawning, ownership, and interpolated movement |
| [Authority and prediction](kit/quickstart-sim.md) | Converting movement to fixed ticks, validated input, and client prediction |
| [Build a multiplayer game](kit/build-a-game-in-a-day.md) | A longer walkthrough of game setup and gameplay systems |
| [Timeline models](kit/timelines.md) | Reliable state, owner streams, prediction, and presentation timing |
| [Network profiles](kit/profiles.md) | Cooperative, listen-server, and dedicated-server configuration |
| [Glossary](kit/glossary.md) | Kit terminology and generated API names |

### Sessions and networking

| Page | Topics |
| --- | --- |
| [Game lifecycle](kit/boot.md) | Lobby, transport, session, generated frame loop, factories, and host succession |
| [Sessions](kit/session.md) | Player identity, admission, reconnect, roster, spawning, moderation, and interest |
| [Fields and commands](kit/net.md) | Field tags, wire codecs, deltas, ownership, command validation, and outcomes |
| [Fixed-tick simulation](kit/sim.md) | Input, prediction, reconciliation, simulation blocks, and lag compensation |
| [Godot transports](kit/netgd.md) | ENet, WebRTC, join codes, packet routing, and network fault simulation |
| [Steam transport](kit/steamgd.md) | GodotSteam, lobbies, and invites |
| [Saves](kit/save.md) | Session snapshots, persistence, and reconnect tokens |
| [Chat and pings](kit/comms.md) | Ordered messages, system notices, positional pings, and catch-up |
| [Large transfers](kit/xfer.md) | Bounded chunked payload delivery |
| [Multiplayer testing](kit/testing.md) | Multi-process game tests, scripted actions, probes, and network faults |

### Gameplay libraries

| Page | Topics |
| --- | --- |
| [Embedded components](kit/play.md) | Weapons, health, abilities, channels, telegraphs, and cooperative physics bodies |
| [Items and inventory](kit/items.md) | Item definitions, stacks, slots, and grid packing |
| [Combat](kit/combat.md) | Damage, health, abilities, effects, and projectile validation |
| [Interactions](kit/interact.md) | Range, facing, and target selection |
| [AI](kit/ai.md) | Perception, steering, patrols, and wave directors |
| [Navigation](kit/nav.md) | Godot navigation servers and movement helpers |
| [HUD](kit/hud.md) | Interaction prompt, inventory, hp, ability, and network-health widgets |
| [Effects](kit/fx.md) | 2D bursts, flashes, floating text, screen shake, and tracers |

### Physics adapters

| Page | Topics |
| --- | --- |
| [Complete physics state](kit/box3d.md) | Kit world participants, Side state, checkpoints, effects, and correction |
| [Physics networking](kit/box3d-networking.md) | Accepted inputs, complete-state transport, recovery, and settled frontiers |

## Replay multiplayer

| Page | Topics |
| --- | --- |
| [Replay overview](replay/index.md) | World, frames, occurrences, runners, and runtime owners |
| [Implement a predicted purchase](replay/predicted-shop.md) | Convert the shop with a restorable World, coherent HUD and confirmed sound |
| [Correct an inventory transfer](replay/quickstart.md) | Local history, input revision, entity lifetime, and replay |
| [Add a shared-key door](replay/locked-door.md) | Extend a starter with a second action, validation, predicted ownership and confirmed audio |
| [Connect a Godot session](replay/godot.md) | Value-only starter setup, solo play, host, client, and observer |
| [World and history](replay/architecture.md) | Restorable values, transactions, pools, handles, RNG, and confirmation |
| [Networking](replay/networking.md) | Authority, controls, actions, transports, prediction scope, and correction |
| [Presentation](replay/presentation.md) | Copied frames, interpolation, and effect Begin, Update, Confirm, and Cancel changes |
| [Owner streams](replay/owner-streams.md) | Trusted engine physics observations, handoff, and interaction context |
| [Recovery](replay/recovery.md) | Party, Room, checkpoints, persistence, authority fencing, and host migration |
| [Physics networking](replay/box3d-networking.md) | Complete Box3D checkpoints, codecs, accepted history, and recovery |
| [Support and compatibility](replay/support.md) | Runtime modes, platforms, bounds, native dependencies, and versioning |

## Box3D

| Page | Topics |
| --- | --- |
| [Box3D overview](box3d/index.md) | Offline physics and separate Kit and Replay adapters |
| [Offline starter](box3d/quickstart.md) | Authored physics, automatic visual binding, reset and cleanup |
| [Procedural tower](box3d/procedural.md) | Explicit spawning, density and a browser build |
| [Physics ownership](box3d/ownership.md) | Authored content, the live solver, complete checkpoints, presentation, and cleanup |
| [Author a world](box3d/authoring.md) | Bodies, sensors, shapes, stable keys, extraction, and construction |
| [Editor tools and baking](box3d/editor.md) | Mesh collision, winding, cleanup, artifacts, and debug drawing |
| [Characters, queries, and joints](box3d/motion.md) | Character movement, collision queries, joint families, and restorable motion state |
| [Kit and Replay integration](box3d/multiplayer.md) | Authored samples, host/client setup, adapters, and teardown |
| [Build and export](box3d/building.md) | Backend builds, native library selection, deployment, reload, and export |
| [Configure capacities](box3d/capacities.md) | Body, shape, joint, asset, memory, and transfer capacities shared by all layers |
| [Configure timing](box3d/timing.md) | History, prediction/repair windows, simulation Hz, substeps, matching setup, and caller constraints |
| [API map and limits](box3d/reference.md) | Packages, lifecycle calls, schemas, geometry constraints, and identities |
| [Support](box3d/support.md) | Platforms, determinism, complete-state bounds, memory, and deployment limits |
| [Authoring topics](box3d-authoring.md) | A compact index of Box3D authoring guides |

### Physics concepts

| Page | Topics |
| --- | --- |
| [Physics reading path](box3d/concepts/index.md) | How the conceptual guides relate to the offline and multiplayer tutorials |
| [Bodies and motion](box3d/concepts/bodies-shapes-and-motion.md) | Body types, shapes, mass, impulses, prescribed motion, and Godot views |
| [Collision and queries](box3d/concepts/collision-and-queries.md) | Category and mask filtering, sensors, motion queries, and result capacity |
| [Simulation and rollback](box3d/concepts/simulation-and-rollback.md) | Fixed stepping, complete solver history, correction, and display state |
| [Authoring and identity](box3d/concepts/authoring-and-world-identity.md) | Editor definitions, baking, catalogs, durable IDs, content, and native keys |
| [Joints and characters](box3d/concepts/joints-and-characters.md) | Constraint choices, prescribed character motion, contacts, and stored mover state |

## Libraries

| Page | Topics |
| --- | --- |
| [Library map](libraries/index.md) | Standalone helpers, gameplay packages, Replay tools, and their dependencies |
| [Typed events](events.md) | Publish/subscribe callbacks, engine signals, ownership, and reload |
| [Timed sequences](libraries/flow.md) | Waits, callbacks, parallel work, predicates, reset, and cleanup |
| [Godot Tween steps](libraries/flowgd.md) | Engine animation inside a flow sequence, cancellation, and signal waits |
| [Lobby, chat and scoreboard](libraries/ui.md) | The stock lobby, chat box and scoreboard both frameworks share, their views, authored scenes, and keys |
| [Launch roles and settings](libraries/launch.md) | The five launch roles, launch-setting lookup, and the Session group rows in Kit and Replay |
| [Choose gameplay helpers](libraries/gameplay.md) | Kit components, Replay values, pure algorithms, and engine adapters |
| [Gameplay composition](recipes.md) | Component state, tick ownership, cross-entity changes, and related guides |

## From GDScript to Odin

| Page | Topics |
| --- | --- |
| [Onboarding series](onboarding/index.md) | The complete series for Godot developers learning this SDK |
| [Compiled scripts](onboarding/01-what-if-your-scripts-were-compiled.md) | Ahead-of-time compilation and the Godot development loop |
| [Script state and objects](onboarding/02-thinking-in-structs.md) | Structs, procedures, composition, and Godot object handles |
| [Replicated state](onboarding/03-state-not-messages.md) | Field ownership and synchronization |
| [Commands](onboarding/04-verbs-not-rpcs.md) | Validated interactions, prediction, and authoritative consequences |
| [Presentation timing](onboarding/05-the-two-timelines.md) | Local response and remote interpolation |
| [Sessions and shipping](onboarding/06-the-shape-of-a-shippable-game.md) | Game structure, session lifecycle, and release considerations |
| [Competitive simulation](onboarding/07-the-competitive-turn.md) | Server authority, fixed ticks, prediction, and lag compensation |

## Contributing

| Page | Topics |
| --- | --- |
| [Contributor overview](contributing/index.md) | Source layout, focused checks, and documentation development |
| [Testing components](contributing/testing.md) | Small core, independent component commands, and broader acceptance checks |
| [CI review](contributing/ci-review.md) | Real usage defects, brittle fixtures, evidence, and test boundaries |
| [SDK architecture](contributing/architecture.md) | Build, load, reload, desktop export, and browser composition |
| [Core and scripts boundary](contributing/native-boundary.md) | ABI compatibility, callbacks, allocation ownership, and lifetimes |
| [Kit conventions](kit/conventions.md) | Contributor rules for Kit APIs and implementation |
| [Writing documentation](contributing/writing-docs.md) | Audience, page types, prose, examples, and link conventions |
| [Documentation maintenance](contributing/documentation.md) | Local preview, validation, adding pages, publishing, and redirects |
| [Publishing the addon](publishing.md) | Release-branch and Godot Asset Library procedure |
