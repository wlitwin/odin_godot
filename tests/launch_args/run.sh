#!/usr/bin/env bash
# Launch settings from the command line. Runs the probe scene headless with
# different environment variables and arguments and checks what
# gd.launch_param and kit/boot's settings answer:
#   - `--key=value` and `--key value` are read, user arguments (after `--`)
#     before the engine's argument list, the last occurrence winning;
#   - an environment variable wins over the command line;
#   - kit/boot's port/name/token settings follow the same rule, a long value
#     arrives whole, and `--token` names the same player as <ENV>_TOKEN;
#   - kit/boot's role setting is one of solo, host, join, watch and serve, and
#     any other word is no role, with a warning that lists the five;
#   - the link-simulation settings (launch.link) have one unit in Kit and
#     Replay, and each framework warns about the ones it does not simulate;
#   - `signaling` is the signaling server's URL in both frameworks.
# Prints LAUNCH_ARGS_OK. Run inside the Nix dev shell:
#   nix develop --command bash tests/launch_args/run.sh
set -uo pipefail

ROOT="${ODIN_GODOT_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
source "$ROOT/tests/platform.sh"
PROJ="$ROOT/tests/launch_args"

if ! bash "$ROOT/build/build_scripts.sh" "$PROJ"; then
	echo "LAUNCH_ARGS_FAIL: script build failed"
	exit 1
fi
export ODIN_SCRIPTS_DLL="$PROJ/bin/libodinscripts.${ODIN_GODOT_TEST_LIB_EXT}"
if ! GODOT="$GODOT" ODIN_GODOT_ROOT="$ROOT" bash "$ROOT/build/import_project.sh" "$PROJ"; then
	echo "LAUNCH_ARGS_FAIL: import failed"
	exit 1
fi

logs="$(mktemp -d)"
trap 'rm -rf "$logs"' EXIT
ok=1
case_no=0
log=""

# launch NAME [VAR=VALUE]... — run the probe with those environment variables
# and the Godot arguments in ARGS; the inherited LAUNCH_* variables are cleared.
launch() {
	local name="$1"
	shift
	case_no=$((case_no + 1))
	log="$logs/$case_no.log"
	echo "==> $name"
	env -u LAUNCH_ROLE -u LAUNCH_PORT -u LAUNCH_NAME -u LAUNCH_TOKEN -u LAUNCH_SIGNALING \
		-u LAUNCH_LATENCY -u LAUNCH_JITTER -u LAUNCH_LOSS -u LAUNCH_DUPLICATE -u LAUNCH_BURST -u LAUNCH_BANDWIDTH "$@" \
		"$GODOT" --headless --path "$PROJ" ${ARGS[@]+"${ARGS[@]}"} >"$log" 2>&1
	if ! grep -qx 'LAUNCH_PROBE_DONE' "$log" ||
		grep -Eq 'SCRIPT ERROR|ERROR:|leaked at exit|resources still in use' "$log"; then
		echo "  FAIL: the probe did not finish cleanly"
		sed 's/^/    /' "$log" | tail -20
		ok=0
	fi
}

# expect LINE — the last probe printed exactly this line.
expect() {
	if ! grep -qxF -- "$1" "$log"; then
		echo "  FAIL: wanted '$1'"
		grep '^LAUNCH_' "$log" | sed 's/^/    /' | cut -c1-120
		ok=0
	fi
}

# value KEY — the last probe's KEY=value line, value only.
value() {
	grep -m1 "^$1=" "$log" | cut -d= -f2-
}

ARGS=()
launch "defaults with no settings"
expect "LAUNCH_ROLE=none"
expect "LAUNCH_PORT=1"
expect "LAUNCH_NAME=nobody"

ARGS=(-- --role=host --port=4711 --name=Ann)
launch "user arguments, --key=value"
expect "LAUNCH_ROLE=host"
expect "LAUNCH_PORT=4711"
expect "LAUNCH_NAME=Ann"

ARGS=(-- --role join --port 4712 --name "Two words")
launch "user arguments, --key value"
expect "LAUNCH_ROLE=join"
expect "LAUNCH_PORT=4712"
expect "LAUNCH_NAME=Two words"

ARGS=(-- --role=from-args --port=4713 --name=ArgName)
launch "environment wins over the command line" \
	LAUNCH_ROLE=from-env LAUNCH_PORT=5001 LAUNCH_NAME=EnvName
expect "LAUNCH_ROLE=from-env"
expect "LAUNCH_PORT=5001"
expect "LAUNCH_NAME=EnvName"

ARGS=(--role=early --port=4714)
launch "arguments without the -- separator"
expect "LAUNCH_ROLE=early"
expect "LAUNCH_PORT=4714"

# The run-instances dialog appends the instance's Launch Arguments to the
# shared Main Run Args, so `-- --port=4715` plus `-- --role=first --role=last`
# reaches the game as one list with a second `--` inside the user arguments.
ARGS=(--role=early -- --port=4715 -- --role=first --role=last)
launch "user arguments first, last occurrence wins"
expect "LAUNCH_ROLE=last"
expect "LAUNCH_PORT=4715"

long="$(printf 'n%.0s' $(seq 1 300))"
ARGS=(-- "--name=$long")
launch "a 300-byte argument arrives whole"
expect "LAUNCH_NAME_LEN=300"
expect "LAUNCH_NAME=$long"

ARGS=()
launch "a 300-byte environment value arrives whole" "LAUNCH_NAME=$long"
expect "LAUNCH_NAME_LEN=300"

for pair in solo:Solo host:Host join:Join watch:Watch serve:Serve; do
	ARGS=(-- "--role=${pair%%:*}")
	launch "Kit launch role ${pair%%:*}"
	expect "LAUNCH_KIT_ROLE=${pair#*:}"
done

for word in client observer server; do
	ARGS=()
	launch "$word is not a Kit launch role" "LAUNCH_ROLE=$word"
	expect "LAUNCH_KIT_ROLE=Lobby"
	if ! grep -qF "Unknown role \"$word\" (LAUNCH_ROLE or --role): use solo, host, join, watch or serve" "$log"; then
		echo "  FAIL: no warning names the five launch roles"
		ok=0
	fi
done

# warned TEXT — the last probe printed a warning containing TEXT.
warned() {
	if ! grep -qF -- "$1" "$log"; then
		echo "  FAIL: no warning says '$1'"
		ok=0
	fi
}

# The link-simulation settings have one unit in both frameworks: latency and
# jitter in milliseconds, loss and duplicate in percent with decimals allowed.
# Replay keeps ten-thousandths, so 5 percent is 500 and 0.05 percent is 5.
ARGS=()
launch "no link simulation by default"
expect "LAUNCH_KIT_LINK=latency=0 jitter=0 loss=0.00 burst=1 bandwidth=0"
expect "LAUNCH_REPLAY_LINK=latency_ms=0 jitter_ms=0 loss_permyriad=0 duplicate_permyriad=0"
expect "LAUNCH_KIT_SIGNALING="
expect "LAUNCH_REPLAY_SIGNALING="

ARGS=()
launch "link settings from the environment, in percent" \
	LAUNCH_LATENCY=120 LAUNCH_JITTER=20 LAUNCH_LOSS=5 LAUNCH_DUPLICATE=0.05
expect "LAUNCH_KIT_LINK=latency=120 jitter=20 loss=5.00 burst=1 bandwidth=0"
expect "LAUNCH_REPLAY_LINK=latency_ms=120 jitter_ms=20 loss_permyriad=500 duplicate_permyriad=5"
warned "Kit's link simulation has no duplicate; ignoring LAUNCH_DUPLICATE or --duplicate"
if grep -qF "Replay's link simulation" "$log"; then
	echo "  FAIL: Replay warned about settings it simulates"
	ok=0
fi

ARGS=(-- --loss=0.05 --burst=4 --bandwidth=16000)
launch "link settings from the command line, decimals allowed"
expect "LAUNCH_KIT_LINK=latency=0 jitter=0 loss=0.05 burst=4 bandwidth=16000"
expect "LAUNCH_REPLAY_LINK=latency_ms=0 jitter_ms=0 loss_permyriad=5 duplicate_permyriad=0"
warned "Replay's link simulation has no burst or bandwidth; ignoring LAUNCH_BURST or --burst and LAUNCH_BANDWIDTH or --bandwidth"

ARGS=()
launch "a value out of range is ignored with a warning" LAUNCH_LOSS=150 LAUNCH_LATENCY=-5
expect "LAUNCH_KIT_LINK=latency=0 jitter=0 loss=0.00 burst=1 bandwidth=0"
expect "LAUNCH_REPLAY_LINK=latency_ms=0 jitter_ms=0 loss_permyriad=0 duplicate_permyriad=0"
warned 'Launch setting LAUNCH_LOSS or --loss "150" is not a percent from 0 to 100; ignoring it'
warned 'Launch setting LAUNCH_LATENCY or --latency "-5" is not a whole number of milliseconds; ignoring it'

# `signaling` names the signaling server's URL in both frameworks.
ARGS=(-- --signaling=ws://127.0.0.1:9080/rtc)
launch "the signaling server from the command line"
expect "LAUNCH_KIT_SIGNALING=ws://127.0.0.1:9080/rtc"
expect "LAUNCH_REPLAY_SIGNALING=ws://127.0.0.1:9080/rtc"

ARGS=()
launch "an environment token" LAUNCH_TOKEN=pilot
env_token="$(value LAUNCH_TOKEN)"
expect "LAUNCH_KSAVE_TOKEN=$env_token"

ARGS=(-- --token=pilot)
launch "a command-line token names the same player"
if [[ -z "$env_token" ]]; then
	echo "  FAIL: the environment token was never printed"
	ok=0
fi
expect "LAUNCH_TOKEN=$env_token"

if ((ok)); then
	echo "LAUNCH_ARGS_OK"
else
	echo "LAUNCH_ARGS_FAIL"
	exit 1
fi
