#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Duel test for quickdraw: at 240 ms RTT, shots land with lag compensation
# and miss without it.
#
# Three processes over ENet, each with 120 ms of injected receive latency
# (QD_LATENCY): a dedicated server (QD_ROLE=serve, logged as "marshal"), a
# strafer client that patrols at full speed and never fires, and a deadeye
# client that stands still and fires at the strafer exactly where its own
# screen draws it. At this latency the drawn position trails the server's by
# about 25-30 px, three body widths, so:
#
#   phase A (lag compensation on): the accurate but old aim hits, repeatedly.
#                            The server rewinds the strafer to what the
#                            deadeye's screen was drawing (its snapshot
#                            acknowledgement minus the watch delay) and the
#                            ray lands. Kills and respawns follow, with the
#                            delta lane carrying the simulation's results.
#   phase B (QD_NOREWIND=1): the same duel judged against the live world; the
#                            shots almost never land. The difference between
#                            the phases is what lag compensation provides.
#
# Prints QUICKDRAW_NATIVE_OK.
# ----------------------------------------------------------------------------
set -uo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
source "$ROOT/tests/import_project.sh"
PROJ="$ROOT/examples/quickdraw"
LOGDIR="$PROJ/.qdlogs"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null || { echo "QUICKDRAW_NATIVE_FAIL (build)"; exit 1; }
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

# Launching, waiting and cleanup come from the template's test harness; the
# phases and checks below are this test's own.
HARNESS_PROJ="$PROJ"
HARNESS_LOGS="$LOGDIR"
source "$ROOT/build/template/test/harness.sh"

odin_godot_test_import "$PROJ" "$ODIN_SCRIPTS_DLL" "$LOGDIR/import.log" || exit 1

launch() { # launch <role> <bot> <name> <token> <log> <port> <norewind>
    local role="$1" bot="$2" name="$3" token="$4" log="$5" port="$6" norewind="$7"
    QD_ROLE="$role" QD_BOT="$bot" QD_NAME="$name" QD_TOKEN="$token" \
    QD_PORT="$port" QD_PEERS=2 QD_LATENCY=120 QD_NOREWIND="$norewind" \
        "$GODOT" --headless --path "$PROJ" >"$log" 2>&1 &
    echo $! >>"$HARNESS_PIDS"
    echo $!
}

# run_phase <label> <port> <norewind> -> hit count in $PHASE_HITS (99=setup failed)
run_phase() {
    local label="$1" port="$2" norewind="$3"
    local mlog="$LOGDIR/$label-marshal.log" slog="$LOGDIR/$label-strafer.log" dlog="$LOGDIR/$label-deadeye.log"
    : >"$mlog"; : >"$slog"; : >"$dlog"
    PHASE_HITS=99

    local mp sp dp
    : >"$HARNESS_PIDS"
    mp=$(launch serve none marshal 9101 "$mlog" "$port" "$norewind")
    harness_ready "$mlog" "QD_SERVING" 8 "$mp" || { harness_reap; return 2; }
    sp=$(launch join strafer strafer 9102 "$slog" "$port" 0)
    harness_ready "$slog" "QD_SEATED me=2" 15 "$sp" || { harness_reap; return 1; }
    dp=$(launch join deadeye deadeye 9103 "$dlog" "$port" 0)

    # 60 s of dueling is about 40 deadeye shots, enough that a loaded
    # machine's lowest results stay clear of the thresholds (35 s runs were
    # unreliable: 6 to 12 hits against a bar of 8).
    sleep 60
    harness_reap

    for want in "QD_SERVING" "QD_WORLD_UP"; do
        grep -q "$want" "$mlog" || { echo "[$label] missing on marshal: $want"; return 1; }
    done
    grep -q "QD_STARTED" "$dlog" || { echo "[$label] deadeye never saw the world"; return 1; }
    grep -q "QD_FIRE" "$dlog" || { echo "[$label] deadeye never pulled the trigger"; return 1; }
    grep -q "QD_SHOT by=3" "$mlog" || { echo "[$label] the marshal never adjudicated a deadeye shot"; return 1; }
    # The tracer on every screen (the _fx form with `mine`): the strafer
    # watches the deadeye, so its screen must draw the deadeye's beam,
    # delivered as a SIM_FACT message and shown when its watch clock reaches
    # the shot's tick (from the delayed barrel). The deadeye's own log must not
    # show a QD_TRACER for its own shots: it presented them live with
    # mine=true, and the authority leaves it out of the broadcast.
    grep -q "QD_TRACER pid=3" "$slog" || { echo "[$label] the strafer never saw the deadeye's tracer (every-screen fx)"; return 1; }
    if grep -q "QD_TRACER pid=3" "$dlog"; then
        echo "[$label] the deadeye's own tracer echoed back (owner exclusion broken)"; return 1
    fi
    if grep -qE "SCRIPT ERROR|signal 11" "$mlog" "$slog" "$dlog"; then
        echo "[$label] runtime errors in the logs"; return 1
    fi
    PHASE_HITS=$(grep -c "QD_HIT by=3 on=2" "$mlog" || true)
    echo "[$label] deadeye shots: $(grep -c "QD_SHOT by=3" "$mlog" || true), hits on the strafer: $PHASE_HITS"
    return 0
}

for port in 4189 4196; do
    run_phase rewound "$port" 0; rc=$?
    ((rc==2)) && continue
    ((rc!=0)) && { echo "QUICKDRAW_NATIVE_FAIL (phase A setup)"; tail -20 "$LOGDIR"/rewound-*.log; exit 1; }
    HITS_A=$PHASE_HITS

    run_phase live "$((port+1))" 1; rc=$?
    ((rc!=0)) && { echo "QUICKDRAW_NATIVE_FAIL (phase B setup)"; tail -20 "$LOGDIR"/live-*.log; exit 1; }
    HITS_B=$PHASE_HITS

    # Both directions: rewound aim hits the crossing target repeatedly;
    # live-judged aim in the identical duel almost never does. Interpolated
    # rewind reconstructs the blend of the two snapshots the shooter's screen
    # drew (the render offset travels in the input packet), so most aimable
    # shots land; the remaining misses are shots while the target is dead
    # after a kill and during the strafer's brief turns. Observed over 60 s
    # runs: rewound about 15-20 hits of about 40 shots, live 0-3; the
    # thresholds sit below the lowest results on a loaded machine, not at
    # the mean.
    if ((HITS_A >= 10)) && ((HITS_B <= 3)) && ((HITS_A > HITS_B + 6)); then
        grep -q "QD_KILL by=3" "$LOGDIR/rewound-marshal.log" || { echo "hits never became a kill"; exit 1; }
        grep -q "QD_RESPAWN" "$LOGDIR/rewound-marshal.log" || { echo "the kill never respawned"; exit 1; }

        # Edge ordering. A simulation game's authority writes hp from inside
        # the simulation tick, inside lane_frame, which runs after the frame's
        # session_tick and its edge pass. boot_pump therefore runs the pass
        # again between lane_frame and lane_present; without that call every
        # hp edge here would fire a frame after the tick that caused it (lag=1
        # on every line below, and this check fails). Co-op games are not
        # affected, because the generated <snake>_step runs the edge pass.
        MLOG="$LOGDIR/rewound-marshal.log"
        EDGE_SAME=$(grep -c "QD_EDGE .* lag=0 " "$MLOG" || true)
        EDGE_LATE=$(grep -c "QD_EDGE .* lag=[1-9]" "$MLOG" || true)
        echo "edge ordering on the marshal: same-frame $EDGE_SAME, late $EDGE_LATE"
        if ((EDGE_SAME < 3)); then
            echo "the authority's hp edges never fired same-frame (same=$EDGE_SAME late=$EDGE_LATE) — session_run_edges is missing from boot_pump"; exit 1
        fi
        if ((EDGE_LATE != 0)); then
            echo "$EDGE_LATE hp edge(s) fired a frame late — the sim lane's mutations missed the frame's edge pass"; exit 1
        fi

        # Lag-compensation headroom. Lag compensation can fail silently: when
        # a shooter's reconstructed view is older than the rewind envelope
        # (measured by the authority, or the absolute limit) the query is
        # clamped and the shot is judged against a later view, and only
        # stat_rewind_clamped records it. The hit count does not reveal this.
        # Measured with a client whose input lead is paced correctly: 1 clamp
        # (the cold-start shot) and 30 hits. With a client that keeps too
        # much lead: 12 clamps, the first eleven shots judged at the 30-tick
        # limit, and still 23 hits, above the bar of 10. So the clamp count
        # is checked directly. One cold-start clamp is expected (the first
        # shot comes before the lead controller has settled); a count that
        # keeps rising after that is a fault.
        CLAMPED=$(grep -o "clamped=[0-9]*" "$MLOG" | tail -1 | cut -d= -f2)
        CLAMPED=${CLAMPED:-0}
        DEEPEST=$(grep -o "depth=[0-9]*" "$MLOG" | cut -d= -f2 | sort -n | tail -1)
        echo "lag-comp headroom on the marshal: clamped $CLAMPED, deepest judged view $DEEPEST ticks"
        if ((CLAMPED > 4)); then
            echo "lag comp is being clamped repeatedly (clamped=$CLAMPED) — the shooter's claim is older than the authority-observed/configured envelope can honor. Suspect a deep lead surplus, excess render delay, or a rewind_max too small for this link"; exit 1
        fi

        # The shop, mid-duel: the kill's bounty reaches the deadeye as
        # delta-lane state, and its purchase is a command scheduled on the
        # simulation tick. The boots go on at the client's next tick, about 15
        # ticks before the server's answer can return at this RTT; that local
        # change is what this checks.
        DLOG="$LOGDIR/rewound-deadeye.log"
        grep -q "QD_BUY_SENT" "$DLOG" || { echo "the deadeye never bought"; exit 1; }
        grep -q "QD_GEAR_LOCAL gear=1" "$DLOG" || { echo "the boots never went on locally"; exit 1; }
        grep -q "QD_BUY by=3 item=1" "$LOGDIR/rewound-marshal.log" || { echo "the marshal never honored the buy"; exit 1; }
        if (($(grep -c "QD_BUY by=" "$LOGDIR/rewound-marshal.log" || true) != 1)); then
            echo "the shop sold other than exactly once"; exit 1
        fi
        SENT=$(grep -m1 "QD_BUY_SENT" "$DLOG" | sed 's/.*tick=//')
        WORN=$(grep -m1 "QD_GEAR_LOCAL gear=1" "$DLOG" | sed 's/.*tick=//')
        if ((WORN - SENT > 3)); then
            echo "the buy waited on the wire (sent tick $SENT, worn tick $WORN) — speculation is broken"
            exit 1
        fi

        # The lob, a predicted spawn. The deadeye's slow projectile leaves its
        # muzzle on the client's own tick (a local predicted entity, with
        # born-tick gating and reconciliation), and the authority spawns the
        # real one at the same simulation tick, with no round trip in between.
        # The authority's spawn then takes over the bullet the client
        # predicted (no duplicate, no crash) and completes its flight.
        MLOG="$LOGDIR/rewound-marshal.log"
        grep -q "QD_LOB_LOCAL" "$DLOG" || { echo "the deadeye never predicted a lob"; exit 1; }
        grep -q "QD_LOB_HOST" "$MLOG" || { echo "the authority never spawned a lob bullet"; exit 1; }
        grep -q "QD_LOB_LAND" "$MLOG" || { echo "the authority's lob never completed its flight"; exit 1; }
        LOCAL_N=$(grep -c "QD_LOB_LOCAL" "$DLOG" || true)
        HOST_N=$(grep -c "QD_LOB_HOST" "$MLOG" || true)
        if ((LOCAL_N < 4)) || ((HOST_N < 4)); then
            echo "the lob barely fired (predicted $LOCAL_N, authoritative $HOST_N)"; exit 1
        fi
        LSENT=$(grep -m1 "QD_LOB_LOCAL" "$DLOG" | sed 's/.*tick=//')
        LHOST=$(grep -m1 "QD_LOB_HOST" "$MLOG" | sed 's/.*tick=//')
        if [ -z "$LSENT" ] || [ -z "$LHOST" ]; then echo "lob ticks unreadable"; exit 1; fi
        LGAP=$((LSENT - LHOST)); LGAP=${LGAP#-}
        if ((LGAP > 2)); then
            echo "the predicted lob didn't leave on the client's own tick (local $LSENT, authority $LHOST) — it round-tripped"
            exit 1
        fi

        # The drone, a second input class. Every duelist drives a gunner and a
        # drone on the same tick from two different input structs; each is sent
        # as its own window in one upstream packet (count=2), the host buffers
        # each separately to absorb jitter, and each entity's tick reads only
        # its own. The drone sweeps purely horizontally, perpendicular to the
        # strafer's vertical gunner patrol, so a drone whose x swept wide while
        # its y never moved can only have followed its own input class. If the
        # two classes were crossed, the drone would track the gunner instead.
        grep -q "QD_DRONE_LOCAL" "$DLOG" || { echo "the deadeye never predicted its own drone (the second input class never reached the client)"; exit 1; }
        grep -q "QD_DRONE " "$MLOG" || { echo "the authority never tracked a drone"; exit 1; }
        # The horizontal-sweep fingerprint, per drone, on the authority: some
        # drone's x must span > 80px while its y stays pinned (< 3px) — steer.y
        # is always 0, so any y drift would mean a crossed input.
        DRONE_FP=$(awk '
            /QD_DRONE / {
                for (i=1;i<=NF;i++) {
                    if ($i ~ /^id=/)      { id=substr($i,4) }
                    else if ($i ~ /^x=/)  { x=substr($i,3)+0 }
                    else if ($i ~ /^y=/)  { y=substr($i,3)+0 }
                }
                if (!(id in seen)) { seen[id]=1; xmin[id]=x; xmax[id]=x; ymin[id]=y; ymax[id]=y }
                if (x<xmin[id]) xmin[id]=x; if (x>xmax[id]) xmax[id]=x
                if (y<ymin[id]) ymin[id]=y; if (y>ymax[id]) ymax[id]=y
            }
            END {
                for (id in seen) {
                    dx=xmax[id]-xmin[id]; dy=ymax[id]-ymin[id]
                    if (dx>80 && dy<3) { print id": dx="dx" dy="dy; found=1 }
                }
                exit found?0:1
            }' "$MLOG")
        if [ -z "$DRONE_FP" ]; then
            echo "no drone swept its own input class (want a drone with x-span > 80 and y-span < 3 on the authority):"
            grep "QD_DRONE " "$MLOG" | tail -6
            exit 1
        fi
        DLOC=$(grep -m1 "QD_DRONE_LOCAL" "$DLOG")

        echo "QUICKDRAW_NATIVE_OK proved: at 240ms RTT the rewound duel lands ($HITS_A hits -> kill -> respawn), the live-judged control misses ($HITS_B), the bounty shop's verb wore boots at tick $WORN ($((WORN - SENT)) ticks after issue), the lob's PREDICTED bullet left the muzzle on the client's own tick $LSENT (authority spawned + rekeyed at $LHOST, no round trip), and the drone's SECOND INPUT CLASS flowed the whole distance — the client predicted its own drone ($DLOC) and on the authority it swept its own steer while its gunner strafed the other way ($DRONE_FP)"
        exit 0
    fi
    echo "QUICKDRAW_NATIVE_FAIL: hits rewound=$HITS_A live=$HITS_B (want rewound>=10, live<=3, gap>6)"
    exit 1
done
echo "QUICKDRAW_NATIVE_FAIL: no free port"
exit 1
