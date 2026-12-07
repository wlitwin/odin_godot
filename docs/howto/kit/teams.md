<!-- howto: base=examples/hello_net -->
# Put players on teams

Each new player joins the smaller team, starts on that team's side and wears
its colour. Every window agrees on who is on which team because the host
decides once and the team is part of the square.

Starts from [the Kit core](core.md).

## 1. The team is a field on the player

**In `scripts/actors/player.odin`**

```odin
Player :: struct {
    owner:  gd.Node2d,
    skin:   gd.Polygon2d `gd:"onready=Skin"`,
    net_id: knet.Net_Id,
    x, y:   f32 `gd:"owner,wire=f16,position"`,
    pid:    u8 `gd:"replicate"`, // the seat this square belongs to (its color)
    team:   u8 `gd:"replicate"`, // 0 or 1; the host assigns it when the square is created
}
```

## 2. The host picks the team when it creates the square

`player_seated` runs on the host for each new square, before the square is
sent to anyone. It is the place for every decision about a new player.

**In `scripts/hello.odin`**

```odin
player_seated :: proc(game: ^HelloNet, self: ^actors.Player, seat: knet.Player_Id) {
    self.pid = u8(seat)
    // Join the team that has fewer squares; team 0 on a tie.
    members: [2]int

    for row in player_all(&game.boot) {
        if row.entity != self {
            members[row.entity.team % 2] += 1
        }
    }

    self.team = members[1] < members[0] ? 1 : 0

    // Start on the team's side. The seat picks which of the team's markers.
    if at, ok := kboot.boot_spawn_point(&game.boot, game.team_spawns[self.team], seat); ok {
        self.x, self.y = at.x, at.y
    }
}
```

Each team has its own group of spawn markers. An array field takes its nodes
by number: `TeamSpawns%d` finds `TeamSpawns0` and `TeamSpawns1`.

**In `scripts/hello.odin`**

```odin
    spawns:        gd.Node2d `gd:"onready=Spawns,spawn_points"`,
    // Where each team starts: the nodes TeamSpawns0 and TeamSpawns1 in
    // hello.tscn, each holding that team's Marker2D nodes.
    team_spawns:   [2]gd.Node2d `gd:"onready=TeamSpawns%d"`,
}
```

**In `hello.tscn`**

```ini
[node name="TeamSpawns0" type="Node2D" parent="."]

[node name="Red1" type="Marker2D" parent="TeamSpawns0"]
position = Vector2(100, 120)

[node name="Red2" type="Marker2D" parent="TeamSpawns0"]
position = Vector2(100, 240)

[node name="TeamSpawns1" type="Node2D" parent="."]

[node name="Blue1" type="Marker2D" parent="TeamSpawns1"]
position = Vector2(540, 120)

[node name="Blue2" type="Marker2D" parent="TeamSpawns1"]
position = Vector2(540, 240)
```

## 3. Show it, and use it in rules

**In `scripts/hello.odin`**

```odin
player_born :: proc(game: ^HelloNet, self: ^actors.Player, id: knet.Net_Id, owner: knet.Player_Id) {
    team_colors := [2]gd.Color{{0.9, 0.3, 0.25, 1}, {0.3, 0.5, 0.95, 1}}
    gd.polygon2d_set_color(self.skin, team_colors[self.team % 2])
}
```

**In `scripts/hello.odin`**

```odin
// Whether two squares are on the same team, for rules such as "no damage to
// a team mate".
same_team :: proc(a, b: ^actors.Player) -> bool {
    return a.team == b.team
}
```

## Where team values belong

| Value | Where |
| --- | --- |
| Which team a player is on | a `replicate` field on the player's entity (this page) |
| A team's score, the round, whose turn it is | the match entity ([rounds](rounds.md)), for example `score: [2]u16` |
| A team a player picked in the lobby, before the game starts | a [player profile](../../kit/session.md#typed-player-profiles), read in `player_seated` |

## Check it

Build and [run two windows](core.md#run-two-windows). The host's square is
red and starts on the left; the guest's is blue and starts on the right. A
third window joins the red team, a fourth the blue.

## Pitfalls

- **Decide on the host, once.** A team computed on each window from the
  player number looks the same until a player leaves and the numbers no longer
  alternate. A field cannot disagree.
- **`player_all` already contains the new square.** Inside `player_seated`
  the square being created is in the list; skip it when counting.
- **A player who comes back keeps their team.** Their square was kept
  ([players who leave](leaving.md)), and `player_seated` does not run again.
- **Check the team in host rules.** For "no damage to a team mate", test
  `same_team` where the host applies the damage, not where a client aims.

## Related

- The other hook for a new player, `<entity>_variant`, picks a different scene
  per team: [the avatar](../../kit/boot.md#the-avatar).
- Spawn points and their rules: [spawn points](../../kit/boot.md#spawn-points).
