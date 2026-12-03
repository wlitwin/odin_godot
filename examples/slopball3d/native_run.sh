#!/usr/bin/env bash
# ----------------------------------------------------------------------------
# Three-peer test for slopball3d (ENet, headless) that checks 3D physics
# replication with an idle host, a striker client and a watcher client. It
# checks the same things as slopball's test (the striker takes over the ball,
# its local physics scores, the host detects the goal from the streamed pose,
# every peer sees the match end) with gravity, lofted kicks and a replicated
# quaternion rotation.
#
# Convergence: at the same session tick, all three screens report the ball
# within a few centimeters (SB3_BALL tick=N, positions in cm; the tolerance
# covers interpolation and f16). Process handling comes from the template's
# test harness. Prints SLOPBALL3D_NATIVE_OK.
# ----------------------------------------------------------------------------
set -uo pipefail
ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/examples/slopball3d"

bash "$ROOT/build/build_scripts.sh" "$PROJ" >/dev/null || { echo "SLOPBALL3D_NATIVE_FAIL (build)"; exit 1; }
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"

HARNESS_PROJ="$PROJ"
HARNESS_LOGS="$PROJ/.sloplogs"
source "$ROOT/build/template/test/harness.sh"

GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ" || exit 1

slop3_launch() { # slop3_launch <role> <bot> <name> <token> <log> <port>
	local role="$1" bot="$2" name="$3" token="$4" log="$5" port="$6"
	SLOP3_ROLE="$role" SLOP3_BOT="$bot" SLOP3_NAME="$name" SLOP3_TOKEN="$token" \
	SLOP3_PORT="$port" SLOP3_GOALS=1 SLOP3_PEERS=3 \
		"$GODOT" --headless --path "$PROJ" >"$log" 2>&1 &
	echo $! >>"$HARNESS_PIDS"
	echo $!
}

three_peers_3d() {
	local port="$1"
	local hlog="$HARNESS_LOGS/host.log" slog="$HARNESS_LOGS/striker.log" wlog="$HARNESS_LOGS/watcher.log"
	: >"$hlog"; : >"$slog"; : >"$wlog"
	local hp sp wp
	hp=$(slop3_launch host idle hosty 9301 "$hlog" "$port")
	harness_ready "$hlog" "SB3_HOSTING" 8 "$hp" || { echo "  port $port: host never bound"; return 1; }
	sp=$(slop3_launch join striker striker 9302 "$slog" "$port")
	# Seat order is arrival order — hold the watcher until the striker sits in
	# seat 2, or the two joins race and the assertions point at the wrong logs.
	harness_ready "$slog" "SB3_SEATED me=2" 15 "$sp" || { echo "  striker never seated"; return 1; }
	wp=$(slop3_launch join idle watcher 9303 "$wlog" "$port")

	# The whole match should land inside 40s; then a beat of REST so the last
	# SB3_BALL reports show a settled ball for the convergence diff.
	local deadline=$((SECONDS + 40))
	while ((SECONDS < deadline)); do
		if grep -q "SLOPBALL3D_DONE" "$hlog" && grep -q "SLOPBALL3D_DONE" "$slog" && grep -q "SLOPBALL3D_DONE" "$wlog"; then
			break
		fi
		sleep 0.5
	done
	sleep 4 # the last kick's roll must settle, or interp lag reads as disagreement
	harness_reap

	expect "$hlog" "SB3_WORLD_UP" "host never spawned the world"
	expect "$slog" "SB3_SEATED me=2" "striker not seated as 2"
	expect "$wlog" "SB3_SEATED me=3" "watcher not seated as 3"
	expect "$hlog" "SB3_BALL_OWNER player=2" "host never granted the striker the seat"
	expect "$slog" "SB3_BALL_OWNER player=2" "striker never heard it holds the seat"
	expect "$wlog" "SB3_BALL_OWNER player=2" "watcher never heard the seat transfer"
	expect "$slog" "SB3_KICK" "striker never kicked"
	expect "$hlog" "SB3_GOAL by=2" "host never saw the goal"
	expect "$hlog" "SB3_MATCH winner=2" "no match edge on the host"
	expect "$wlog" "SB3_MATCH winner=2" "no match edge on the watcher"
	expect "$slog" "SLOPBALL3D_DONE" "striker never finished"
	for l in "$hlog" "$slog" "$wlog"; do
		expect_absent "$l" "SCRIPT ERROR|signal 11" "runtime errors in $(basename "$l")"
	done

	# Convergence: at common ticks, positions within 40 cm (x, y and z; a
	# resting ball's y is the same on every peer), and the quaternion within
	# tolerance per sampled component. The settled ball's orientation checks
	# the rotation's encoding and interpolation end to end, which the position
	# comparison cannot see.
	local hpts="$HARNESS_LOGS/h.pts" spts="$HARNESS_LOGS/s.pts" wpts="$HARNESS_LOGS/w.pts"
	sed -nE 's/.*SB3_BALL tick=([0-9]+) x=(-?[0-9]+) y=(-?[0-9]+) z=(-?[0-9]+) qx=(-?[0-9]+) qw=(-?[0-9]+).*/\1 \2 \3 \4 \5 \6/p' "$hlog" >"$hpts"
	sed -nE 's/.*SB3_BALL tick=([0-9]+) x=(-?[0-9]+) y=(-?[0-9]+) z=(-?[0-9]+) qx=(-?[0-9]+) qw=(-?[0-9]+).*/\1 \2 \3 \4 \5 \6/p' "$slog" >"$spts"
	sed -nE 's/.*SB3_BALL tick=([0-9]+) x=(-?[0-9]+) y=(-?[0-9]+) z=(-?[0-9]+) qx=(-?[0-9]+) qw=(-?[0-9]+).*/\1 \2 \3 \4 \5 \6/p' "$wlog" >"$wpts"
	# Judge the common tick with the smallest spread, not the last one: peers
	# whose worlds have split apart disagree by meters at every shared tick,
	# while under machine load the final samples land mid-flight, where the
	# normal interpolation spread (about 30 cm at 60 Hz, more when frames
	# stretch) would read as disagreement. The quaternion gets its own minimum,
	# because its quiet moments (settled spin) need not match the position's.
	local verdict
	verdict=$(awk '
		function A(v){return v<0?-v:v}
		FNR==1{f++}
		f==1{hx[$1]=$2; hy[$1]=$3; hz[$1]=$4; hqx[$1]=$5; hqw[$1]=$6}
		f==2{sx[$1]=$2; sy[$1]=$3; sz[$1]=$4; sqx[$1]=$5; sqw[$1]=$6}
		f==3{
			t=$1
			if ((t in hx) && (t in sx)) {
				span=0
				if(A(hx[t]-sx[t])>span)span=A(hx[t]-sx[t]); if(A(hx[t]-$2)>span)span=A(hx[t]-$2); if(A(sx[t]-$2)>span)span=A(sx[t]-$2)
				if(A(hy[t]-sy[t])>span)span=A(hy[t]-sy[t]); if(A(hy[t]-$3)>span)span=A(hy[t]-$3); if(A(sy[t]-$3)>span)span=A(sy[t]-$3)
				if(A(hz[t]-sz[t])>span)span=A(hz[t]-sz[t]); if(A(hz[t]-$4)>span)span=A(hz[t]-$4); if(A(sz[t]-$4)>span)span=A(sz[t]-$4)
				qs=0
				if(A(hqx[t]-sqx[t])>qs)qs=A(hqx[t]-sqx[t]); if(A(hqx[t]-$5)>qs)qs=A(hqx[t]-$5); if(A(sqx[t]-$5)>qs)qs=A(sqx[t]-$5)
				if(A(hqw[t]-sqw[t])>qs)qs=A(hqw[t]-sqw[t]); if(A(hqw[t]-$6)>qs)qs=A(hqw[t]-$6); if(A(sqw[t]-$6)>qs)qs=A(sqw[t]-$6)
				ticks[n]=t; spans[n]=span; qs_[n]=qs; n++
			}
		}
		END{
			if (n==0) {print "none"; exit}
			# min over the LAST five common ticks: late enough that the
			# kickoff stillness cannot trivially converge, wide enough that
			# one mid-flight sample cannot trivially diverge.
			from = n>5 ? n-5 : 0
			for (i=from; i<n; i++) {
				if (best=="" || spans[i]<best) {best=spans[i]; bt=ticks[i]}
				if (qbest=="" || qs_[i]<qbest) {qbest=qs_[i]}
			}
			print bt, best, qbest
		}
	' "$hpts" "$spts" "$wpts")
	if [ "$verdict" = "none" ]; then
		echo "  FAIL: convergence: no common SB3_BALL tick across the three logs"; HARNESS_OK=0
	else
		local tick span qspan
		read -r tick span qspan <<<"$verdict"
		echo "  convergence: best common tick=$tick span=${span}cm qspan=$qspan"
		((span<=40)) || { echo "  FAIL: convergence: screens disagree past tolerance at EVERY shared tick (best span ${span}cm)"; HARNESS_OK=0; }
		# The quaternion tolerance comes from the ball's remaining slow roll,
		# not from the network: a rolling quaternion changes by about ω/2 per
		# second, and sampling skew spreads it by 10-25 units. Corruption (a bad
		# decode or a sign flip) shows as 70-200 at every tick. 40 separates them.
		((qspan<=40)) || { echo "  FAIL: convergence: quaternions disagree past tolerance at EVERY shared tick (wire/nlerp)"; HARNESS_OK=0; }
		# Check that rotation replicated at all: every peer must have seen the
		# ball's quaternion leave identity during the match (if the rot field
		# never replicated, qw would stay at 100 on watchers).
		for f in "$hpts" "$spts" "$wpts"; do
			awk 'BEGIN{m=999} {v=$6; if(v<0)v=-v; if(v<m)m=v} END{exit !(m<=50)}' "$f" \
				|| { echo "  FAIL: quat receipt: $(basename "$f") never left identity — rotation not replicating"; HARNESS_OK=0; }
		done
	fi

	if ((!HARNESS_OK)); then
		for l in "$hlog" "$slog" "$wlog"; do
			echo "  ==== $(basename "$l") ===="; tail -n 20 "$l" | sed 's/^/    /'
		done
		return 1
	fi
}

harness_act "three peers, third axis" 4 three_peers_3d
if harness_verdict SLOPBALL3D_NATIVE; then
	echo "SLOPBALL3D_NATIVE_OK proved: client-simulated RigidBody3D under gravity, quaternion stream, host seat grants, goal off the stream, 3-screen convergence"
	exit 0
fi
exit 1
