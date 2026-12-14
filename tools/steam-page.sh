#!/usr/bin/env bash
# Build the Portuguese store draft from the current Linux export. No upload.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
godot=${GODOT:-godot}
version=$(sed -n 's/^config\/version="\([0-9.]*\)"/\1/p' game/project.godot)
[[ -n "$version" ]] || exit 1
python3 packaging/steam/prepare.py --check
work=$(mktemp -d "$root/build/.media-XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config"
export TLA_SCREENSHOTS="$work/page/screenshots"
mkdir -p "$TLA_SCREENSHOTS" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME"
"$godot" --main-pack "$root/build/linux/TheLastArrow.pck" \
    --resolution 1920x1080 --audio-driver Dummy --fixed-fps 20 \
    --script "$root/tools/store-shots.gd" 2>&1 | tee "$work/capture.log"
if grep -q 'ERROR:' "$work/capture.log" || [[ $(grep -c '^TLA_SHOT ' "$work/capture.log") != 5 ]]; then
    echo "A captura das cinco arenas falhou." >&2
    exit 1
fi

package="TheLastArrow-$version-Steam-pt-BR.zip"
install -m 644 packaging/steam/loja-pt-BR.md "$work/page/"
chmod 644 "$TLA_SCREENSHOTS"/*.png
(cd "$work/page" && zip -q -X "$work/$package" loja-pt-BR.md screenshots/*.png)
unzip -tq "$work/$package"
mkdir -p build/steam/screenshots
install -m 644 "$TLA_SCREENSHOTS"/*.png build/steam/screenshots/
install -m 644 "$work/page/loja-pt-BR.md" build/steam/
install -m 644 "$work/$package" build/
(cd build && sha256sum "$package" | tee "$package.sha256")
echo "Rascunho local em $root/build/$package"
