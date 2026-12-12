# How-to guides

Each page here does one thing you need in a multiplayer game and shows all of
the code for it: the new files in full, the lines that change, the scene
nodes, what runs on which machine, and the mistakes that are easy to make.
Every page starts from the same small project, so "add this" always means
adding it to something you have in front of you.

The code on these pages is checked. Each page has a working project in the
repository that is built and played by two windows in the test suite, and
the suite refuses a page whose listings differ from that project.

## Kit

Start with [the Kit core project](kit/core.md): one square per player, moved
with the arrow keys. Every Kit page below adds to it.

### Complete examples

Whole small games with every file in full and the explanation in the
comments, for seeing how the pieces fit together.

| Game | What is in it |
| --- | --- |
| [A shooting duel](kit/duel.md) | Movement, bullets, hits, health, respawn, kills on a scoreboard |
| [One ball, many hands](kit/ball.md) | A ball two players ask for at the same moment, carrying, taking it away, points |

### Start and end a session

| I want to… | Page |
| --- | --- |
| Start the game as host, guest, alone, watcher or server | [Roles and launch settings](kit/roles.md) |
| Put the game in a browser tab | [Play in a browser](kit/web.md) |
| Let friends join from the Steam overlay | [Play through Steam](kit/steam.md) |
| Gather players in a lobby and start when all are ready | [Wait in a lobby until everyone is ready](kit/lobby.md) |
| Greet players, announce joins and leaves, give chat a key | [Chat and announcements](kit/chat.md) |
| Handle a player who closes the game and comes back | [Players who leave and come back](kit/leaving.md) |
| Handle the host closing the game | [When the host leaves](kit/host-leaves.md) |
| Let another player take over as host so the game carries on | [Keep the game going when the host leaves](kit/migration.md) |
| Stop for today and carry on another day | [Save the game and load it later](kit/save.md) |
| Cap the number of players, close the room, remove someone | [Limit, lock and remove players](kit/moderation.md) |
| See how the game behaves on a slow or lossy connection | [Test under bad network conditions](kit/network-conditions.md) |
| Check the game automatically with two copies of it | [Test your game with two windows](kit/testing.md) |

### Put things in the world

| I want to… | Page |
| --- | --- |
| Put objects in the world that players collect | [Pickups](kit/pickups.md) |
| Add an enemy or animal that the game controls | [A creature the host controls](kit/npc.md) |
| Run rounds, a countdown, a match phase | [Rounds and a shared clock](kit/rounds.md) |
| Show each player's name | [Player names](kit/names.md) |
| Keep score and show a scoreboard | [Scoreboard](kit/scoreboard.md) |
| Split players into teams with their own colours and starting sides | [Put players on teams](kit/teams.md) |
| Keep each player's view on their own character | [Follow your own player with the camera](kit/camera.md) |

### Let players act

| I want to… | Page |
| --- | --- |
| Let a player do something the host must approve: open, buy, switch, take | [Ask the host to do something](kit/commands.md) |
| Show the result of a key press at once, without waiting for the host | [Make an action feel instant](kit/predicted.md) |
| Give players health, hurt them, respawn them | [Health, damage and respawn](kit/health.md) |
| Give players a bag and containers to take items from | [Give players an inventory](kit/inventory.md) |
| Let a player carry something and pass it on | [Hand an object from player to player](kit/carry.md) |
| Play a sound or particles on everyone's screen | [An effect on every screen](kit/effects.md) |
| Shoot something that flies and hits | [Fire projectiles](kit/projectiles.md) |
| Shoot something that hits at once, and have it land where it was aimed | [Shoot with an instant hit](kit/hitscan.md) |
| Shoot in a game where the host moves every player | [Shoot in a simulation game](kit/sim-shoot.md) |
| Tell one player something that nobody else receives | [Send a message to one player](kit/messages.md) |

## Replay

Start with [the Replay core project](replay/core.md): two players on a line
and one coin, with the rules in a package of their own that never touches
Godot. Every Replay page below adds to it.

| I want to… | Page |
| --- | --- |
| See a whole small game: rules, script and view in full | [Complete example: coins for two](replay/coins.md) |
| Start the game as host, guest, alone, watcher or server, or on a bad connection | [Roles and launch settings](replay/roles.md) |
| Let the player pick Host or Join in a menu, and leave again | [A menu to host or join](replay/menu.md) |
| Let a player ask for something: give, buy, open | [Let a player ask for something](replay/second-request.md) |
| Make something happen after a delay: a respawn, a cooldown, a fuse | [Make something happen after a delay](replay/respawn.md) |
| Roll dice: random loot, a random place, a critical hit | [Use random numbers](replay/random.md) |
| Play a sound or a flash when something happens | [Show something when the game changes](replay/effects.md) |
| Create and remove things while the game runs | [Objects that come and go](replay/spawn.md) |
| Shoot something that flies and hits | [Shoot](replay/shoot.md) |
| Have one thing roll and bounce, with motion written in the rules | [A ball that rolls and bounces](replay/ball.md) |
| Have balls and crates collide, push each other and fall, with a physics engine | [The Replay physics core](replay/core-physics.md) |
| Decide what happens to a leaving player's things | [When a player leaves](replay/leaves.md) |
| Check a rule, a race between two players or a correction in milliseconds | [Test the rules without starting the game](replay/rules-test.md) |
| Add a request with a shared resource and an effect, step by step | [Add a shared-key door](../replay/locked-door.md) (tutorial) |

## Which mechanism for which job in Kit

The Kit pages above come down to a small set of choices.

| The thing | Use | Page that shows it |
| --- | --- | --- |
| A value the player controls every frame (position, aim) | an `owner` field | [the core](kit/core.md) |
| A value the host decides (health, score, a door) | a `replicate` field | [pickups](kit/pickups.md), [health](kit/health.md) |
| A reaction to a value changing | a `<field>_edge` hook, plus `<entity>_born` for late joiners | [pickups](kit/pickups.md) |
| A rule that runs all the time (touch, damage over time, timers) | the host step, `@(gd_step = "authority")` | [rounds](kit/rounds.md) |
| A request from a player (press a key to use something) | a command, `@(gd_command)` | [commands](kit/commands.md) |
| A moment to show, with nothing to remember | an event, `@(gd_event)` | [effects](kit/effects.md) |
| A thing that appears and disappears | an entity, with `<entity>_spawn` and `<entity>_despawn` | [pickups](kit/pickups.md) |
| A per-player number for the scoreboard | a session stat | [scoreboard](kit/scoreboard.md) |
| Who may move a thing | its owner, changed with `session_set_owner` | [carry](kit/carry.md) |
| Something for one player, with nothing to remember | a message, `@(gd_message)` | [messages](kit/messages.md) |
| A value each player sets for themselves (ready, a colour) | a player profile | [lobby](kit/lobby.md) |
| Something that moves on a known path (a bullet) | an entity with its start, velocity and time of firing, drawn from the shared clock | [projectiles](kit/projectiles.md) |

## When the host must not trust the players

The Kit core lets each player's window write its own position. That is right
for friends playing together and wrong for a competitive game. The next step,
where players send inputs and the host moves everyone, is
[the Kit simulation core](kit/core-sim.md), listed in full with what changes
and which pages carry over.

## Related

- Why multiplayer code is shaped this way:
  [multiplayer concepts](../multiplayer/concepts/index.md).
- Designing a feature before writing it:
  [feature walkthroughs](../multiplayer/recipes/index.md).
- Every type and procedure: [API reference](../api/index.md).
