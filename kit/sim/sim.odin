package kit_sim

// kit/sim is the simulation lane: the server-authority model with rollback and
// resimulation (its core is engine-free).
//
// The coop model (kit/net and kit/session) is deliberately not rollback netcode:
// owner streams never mispredict, host deltas apply on arrival, and the cost is the
// two-timelines presentation discipline. This package is the other model, for games
// that need contested, cheat-resistant, inputs-only-up play. It is a third lane beside
// the existing two, not a replacement:
//
//   field tag                authority      wire                      applied by
//   replicate                host           reliable deltas           on arrival
//   owner                    owning peer    unreliable stream         interpolated in the past
//   predict                  server sim     tick-stamped snapshots    rollback + resim
//
// Predicted fields are excluded from the host delta walk at the mask level (kit/net
// diff_mask), exactly like owner-stream fields, so the lanes can never fight over a
// field. Slow discrete state (chests, inventory, roster, blobs, stats) keeps using the
// session's delta walk and command loop unchanged; only the contested fast state
// (movement, projectiles) opts into this lane. A hybrid game chooses per field.
//
// The model has one authority (the server), a fixed simulation tick, and clients that
// run ahead of the server by an adaptive lead, so their input for tick T arrives just
// before the server simulates T. Gameplay for this lane lives in tick procedures,
// which are pure functions of (predicted fields, input, simulation queries) that both
// sides run: the server authoritatively, the client speculatively. When authoritative
// state for tick T arrives, the client compares its own prediction at T byte for byte.
// A match costs nothing and skips resimulation (the common case); a mismatch restores
// the predict set to the server's state and replays T+1 through the head from the
// stored input ring. Mispredictions are corrected at the next snapshot, which is why
// no cross-machine float determinism is required: approximate re-execution is enough,
// and the server's result is final.
//
// The pieces, all engine-free and testable headless like kit/net:
//
//   history.odin    predict-subset capture and restore, plus the tick-indexed History
//                   ring (client predicted states, and the server's state for lag
//                   compensation; the same contract as kit/combat.Trail, driven by
//                   the entity descriptor)
//   input.odin      the input pipeline: client ring, redundant unreliable packets (a
//                   lost packet is covered by redundancy, not retransmission) and the
//                   server's per-player de-jitter buffer with hold-last
//   tick.odin       the fixed simulation ticker with a timescale nudge, and the
//                   adaptive lead controller fed by knet.Clock_Sync
//   reconcile.odin  the compare, restore and resimulate driver
// Beside these live the snapshot-batch wire formats (snapshot.odin), the session
// integration (the lane driver on SES_APP, lane.odin), the script generation surfaces
// (@(gd_tick), @(gd_sample), the predict tag, and the generated <class>_lane_init),
// lag-compensation query scoping (lane_rewound_begin and lane_rewound_end), and
// render-error smoothing (present.odin).
//
// See docs/kit/sim.md for the user guide.

import knet "godot:kit/net"

// The simulation tick rate this lane defaults to. It differs from knet.DEFAULT_TICK_HZ
// (20, the wire pacing of the coop model): a resimulation lane ticks at gameplay rate
// because the tick is the simulation.
DEFAULT_SIM_HZ :: 60

// Convenience re-exports so games touching only the sim lane read one prefix.
Net_Id :: knet.Net_Id
Entity_Desc :: knet.Entity_Desc
