#!/usr/bin/env bash
# Exercise the exact files delivered by the tarball, from a directory with spaces.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
runtime=${1:?Informe o caminho de SteamLinuxRuntime_sniper ou SteamLinuxRuntime_4}
runtime=$(realpath -- "$runtime")
test -x "$runtime/run"
version=$(sed -n 's/^config\/version="\([0-9.]*\)"/\1/p' game/project.godot)
file="TheLastArrow-$version-linux-x86_64.tar.gz"
(cd build && sha256sum -c "$file.sha256")
work=$(mktemp -d "$root/build/teste de runtime.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
tar -xzf "build/$file" -C "$work"
diff -qr build/linux "$work/TheLastArrow"
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME"
"$runtime/run" -- "$work/TheLastArrow/TheLastArrow.x86_64" --headless -- --smoke 2>&1 | tee "$work/game.log"
grep -q '^TLA_SMOKE .*"replay":true' "$work/game.log"
if grep -Eq 'SCRIPT ERROR|ERROR:' "$work/game.log"; then
    exit 1
fi
