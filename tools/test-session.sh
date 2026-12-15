#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
temp=$(mktemp -d)
trap 'rm -r -- "$temp"' EXIT
export XDG_DATA_HOME="$temp" TLA_TEST_HOME="$temp"
godot=${GODOT:-godot}
"$godot" --headless --path game --script res://tests/session.gd
"$godot" --headless --path game --script res://tests/menu_v1_rea.gd
"$godot" --headless --path game --script res://tests/pad_session.gd -- --combo --pad=ps
