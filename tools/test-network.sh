#!/usr/bin/env bash
# Load the packaged PCK in two Godot processes linked only by a virtual cable.
# The network devices live inside private, temporary namespaces.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export engine="${GODOT:-godot}" pack="$PWD/build/linux/TheLastArrow.pck" peer="$PWD/tools/lan-peer.gd"
test -s "$pack"
for dependency in "$engine" unshare ip tc ss timeout; do
    command -v "$dependency" >/dev/null || { echo "Falta $dependency" >&2; exit 1; }
done
work=$(mktemp -d "$PWD/build/.lan-XXXXXXXX")
export work
trap 'cat "$work"/{host,guest}.log 2>/dev/null || true; rm -r -- "$work"' EXIT
timeout 60s unshare --user --map-root-user --net -- bash -eu <<'SERVER'
export GODOT_SILENCE_ROOT_WARNING=1
export XDG_DATA_HOME="$work/host" XDG_CONFIG_HOME="$work/host"
mkdir -p "$work/host" "$work/guest"
ip link set lo up
ip link add tla-host type veth peer name tla-guest
ip address add 10.203.47.1/30 dev tla-host
ip link set tla-host up
tc qdisc add dev tla-host root netem delay 12ms
unshare --net -- bash -eu <<'GUEST' &
export XDG_DATA_HOME="$work/guest" XDG_CONFIG_HOME="$work/guest"
echo "$$" > "$work/guest-tmp"
mv "$work/guest-tmp" "$work/guest-pid"
until test -f "$work/ready"; do sleep .05; done
ip link set lo up
ip address add 10.203.47.2/30 dev tla-guest
ip link set tla-guest up
tc qdisc add dev tla-guest root netem delay 12ms
exec "$engine" --headless --main-pack "$pack" --script "$peer" -- guest > "$work/guest.log" 2>&1
GUEST
guest=$!
trap 'kill "$guest" 2>/dev/null || true' EXIT
until test -s "$work/guest-pid"; do kill -0 "$guest"; sleep .05; done
ip link set tla-guest netns "$(cat "$work/guest-pid")"
"$engine" --headless --main-pack "$pack" --script "$peer" -- host > "$work/host.log" 2>&1 &
host=$!
trap 'kill "$guest" "$host" 2>/dev/null || true' EXIT
until ss -Huan 'sport = :27947' | grep -q .; do kill -0 "$host"; sleep .1; done
touch "$work/ready"
wait "$guest"
trap 'kill "$host" 2>/dev/null || true' EXIT
wait "$host"
trap - EXIT
grep -q '^TLA_LAN_IP 10\.203\.47\.1$' "$work/host.log"
grep -q '^TLA_LAN_OK host ' "$work/host.log"
grep -q '^TLA_LAN_OK guest ' "$work/guest.log"
if grep -q 'ERROR:' "$work"/{host,guest}.log; then exit 1; fi
SERVER
