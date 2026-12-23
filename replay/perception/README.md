# Perception in a tick simulation

Use `godot:replay/perception` when an actor should need time to notice and react to a stimulus. It is a small Odin package with no scene tree, allocation, wall clock, random source or networking dependency. Keep one `Track`, one `Cue` and the angular rates in the actor's simulation state. Copy them with the rest of the actor on rewind.

## Visual evidence

Pass the best **currently visible** sample every tick, including an empty sample on loss. Reserve key zero for no contact. Use a positive identity that changes when a target is replaced. Supply the exposed aim point and a consistent reference position for motion estimation. Switching aim from shoulder to head should not look like movement.

```odin
import sense "godot:replay/perception"

Observer :: struct {
    track: sense.Track,
    cue: sense.Cue,
    yaw_rate: f32,
}

notice :: proc(actor: ^Observer, tick: int, visible: sense.Sample) -> bool {
    // Recognition at 12 ticks. Response at 24 ticks from first sight.
    sense.observe(&actor.track, tick, visible, 12, 24, 60)
    return sense.ready(&actor.track)
}
```

`recognized` allows the game to act on the observation, for example by turning toward it. `ready` adds a second deadline. Both delays start at the first sample. Repeated observations in the same tick do not accelerate them. A different identity, missing tick, backwards tick or loss of sight discards the previous evidence and resets the velocity estimate. Save a last known position separately if the agent should search after losing sight.

Use `turn(&rate, error, speed, acceleration)` for a bounded angular increment. Compute signed shortest-arc error before calling. Units are radians, radians per tick and radians per tick squared. The caller owns pose limits, line checks and weapon rules.

## Hearing and other cues

`suggest(&cue, tick, point, priority, latency, lifetime)` queues a fixed point, with positive priority and lifetime longer than latency. All times are integer ticks relative to the observation. A stronger cue can interrupt a weaker one. Repeated noise at equal priority leaves the deadline and point alone while the cue is pending. Poll `audible(&cue, tick)` and clear the cue after consuming it. A cue supplies no actor identity.

The game supplies range, occlusion, reaction profiles, task selection and shot validation. Run `tests/replay_perception/run.sh` from the repository root in the development shell to exercise the time and motion contracts and check the package for WebAssembly.
