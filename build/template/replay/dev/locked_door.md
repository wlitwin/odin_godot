# Add a shared-key door

Starting from the working two-player starter, put a locked door at the center
of the board beside the coin. The party starts with one shared key. A connected
player within pickup reach can unlock the door with Up. Display which player
opened it. Each connected player should hear one sound when it opens. Keep the
original coin interaction usable. Two players can press Up together or keep
trying after the door opens.

For the independent exercise, record your start time, the time you first play
a working round with someone else, and any point where you consult a maintainer.
Keep a note of which parts of the game you changed. In your own words, explain
what each player sees and hears when the authority accepts the other player's
request. The suggested time box is one afternoon.

The acceptance driver uses the starter's existing movement and observation
methods. Expose an `unlock()` method that issues the same action as Up.
Extend `probe(key)` with three observations. For `keys`, return the shared key
count from the authority frame. For `opener`, return zero while the door is
closed and, once open, the opening player's number as people count it:
`r.seat_number(seat)`, which is 1 for seat 0. For `sounds`, return the number
of sounds actually started by the effect player or pool. The driver leaves the
coin untouched and can count the existing pool's total starts.

After building the project, run this from the project directory with Python
and the Godot executable available. If needed, pass `--godot /path/to/godot`.

```sh
python3 dev/check_door.py
```

It starts a host, a joining player and a spectator (the `host`, `join` and
`watch` roles) over local ENet. Both players try from
outside reach, approach, issue competing and repeated requests, then try again.
The check compares accepted state and verifies sound reaches each audio mixer.
The console prints the location of each peer's log. Play a separate interactive
round with another person and record the machine, network, result and any help.
To start a host and a joining player from the editor, use **Debug > Customize Run
Instances...** with the Launch Arguments `-- --role=host` and `-- --role=join`,
as the project [README](../README.md) describes.
An automated pass and an independent author's completion are separate results.
