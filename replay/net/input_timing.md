# Scheduled-input timing feedback

Scheduled clients submit inputs before the authority reaches their assigned
ticks. Timing feedback adjusts their prediction lead, the number of ticks they
simulate ahead of accepted authority state. The welcome exchange sets a
conservative initial lead, but its duration includes connection setup,
application work, and checkpoint handling. It can therefore overestimate the
lead needed during ordinary traffic. After admission, accepted snapshots'
existing `input_newest` value lets the client calibrate without changing the
protocol or checkpoint format.

For each scheduled input tick, the client records the first successful transport
submission time in a ring sized to its history. A newly acknowledged input must
match a retained entry from the current welcome/connection. The elapsed time
includes outbound queueing, server processing and snapshot cadence, and return
delivery. This measures input turnaround rather than transport RTT alone.
Backpressured submissions have no send-time sample. Repeated windows keep the
first successful submission time; stale or missing entries produce no estimate.

After three valid samples, the bootstrap lead becomes the recent turnaround peak
converted to ticks plus four reserve ticks, clamped by configured `lead`,
`max_future - 2` and `max_prediction - 2`. The client retains peaks from the
current and previous one-second buckets, allowing short bursts to affect the
lead until their buckets age out. `lead_ticks` bounds prediction rebuilt after
a complete snapshot ahead of the client's prediction. It does not rewrite
existing history or change queued action/input ticks.

Clock discipline separately uses the server-observed arrival margin:
`input_newest - snapshot_tick`. `input_newest` is the newest input tick the
authority has received from the client, including one that arrived too late to
use, so a negative margin says how many ticks late the client's inputs arrive.
The target is three future input ticks. Around that target a ±2% correction
applies, and above seven ticks the clock runs at 0.9× until the excess drains.

A negative margin starts a catch-up: the client runs at 2× until it has gained
the measured deficit plus the three-tick reserve, and then stops. The gain is
counted per predicted step (half a tick for each step at 2×), not from local
time between pumps, so it is the same however the caller paces its frames.
A report counts only if it names an input sampled after the prediction last
moved by other means: the end of a catch-up, prediction rebuilt from a snapshot
ahead of it, or a pump gap longer than three ticks. Reports about older inputs
describe a position the client has already left, so they hold the clock at 1×;
a rebuild from a snapshot also ends a catch-up in progress. Lost inputs are not
late ones either: while the client's packets are dropped, the authority keeps
reporting an old input whose turnaround exceeds the recent peak, and the clock
holds at 1× until a report about a current input arrives. A report with no send
record behind it uses the gentler 1.1×. After the fixed-step clock drops time in
a local stall, the client's inputs are therefore late for about one input
turnaround plus the dropped ticks, instead of roughly ten times the dropped
ticks. `Stats.input_catchups` counts finished catch-ups.
This changes future local stepping through the existing `clock_scale` API. It
does not rewind or skip authority ticks, retime accepted requests, or bypass
admission or authority fencing.
Applications driving `Client` directly must apply `clock_scale`; the Godot Session
adapter already does so. Spectators and latest-observation models keep scale 1.
While prediction depth is within two ticks of `max_prediction` the scale is held
at or below 1: running faster there only stalls on capacity and drops controls.
Complete-physics drivers receive the margin in a small `Physics_Status` at the
`snapshot_every` cadence instead of in a complete snapshot.

## Optional input delay

`Config.input_delay_max` (0 = off, at most `INPUT_DELAY_MAX`, 6) enables a
Quantum-style input offset for predicting clients with Scheduled controls. When
the round trip measured at Welcome exceeds `input_delay_ping_ms`, the client
picks `ceil((rtt - ping) * hz)` ticks, capped at the maximum, as `input_delay`
for that Welcome. Each sampled control is then scheduled that many ticks ahead
and sent at once; the tick plays it when it arrives. Because inputs reach the
authority earlier, the arrival-margin controller settles the client that many
ticks closer to the authority, so prediction depth, correction work and remote
misprediction shrink, at the cost of the same local response delay. The delay
is fixed per Welcome so a sent sample never changes, and every tick's sample is
still repeated in `INPUT_WINDOW` consecutive input packets.

Long local pump gaps invalidate outstanding samples, avoiding calibration from
local suspension. The gap threshold is the larger of 250 ms and
`(snapshot_every + 2) / hz` seconds. Reconnect, a new authority and every accepted
Welcome reset timing history. The configured minimum lead still applies.
Choose that minimum for the application's expected conditions; the calibration
policy does not establish a universal latency setting.

Inspect `input_timing.turnaround_ms`, `input_timing.arrival_lead`, `lead_ticks`,
`clock_scale`, and the cumulative `Stats.timing_samples`, `timing_rejected` and
`lead_updates`. None is simulation state. The send-time ring adds one bounded
`Input_Sent` record per history slot (24 bytes per slot on the tested arm64 build).

Tests include a delayed welcome that initially selects 62 ticks, changing latency
and jitter, unchanged queued action due ticks, convergence, backpressure, local
stalls, reconnect and non-scheduled clients. A paused client resumes with late
inputs for a bounded number of ticks without overshooting the reserve, and a
burst of lost inputs does not start a catch-up. On a compressed local clock, where
many frames share one millisecond, a catch-up gains the same ticks as at 60 frames
per second, and a report from before a snapshot rebuild starts none. This policy does not promise zero
corrections or hide link failure; ordinary history/capacity/recovery bounds remain.
