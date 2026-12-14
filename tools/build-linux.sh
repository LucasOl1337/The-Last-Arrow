#!/usr/bin/env bash
# Export the desktop game without installing templates into the user's editor.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
godot=${GODOT:-godot}
engine=4.7.2
template=linux_release.x86_64
cache=${XDG_CACHE_HOME:-"$HOME/.cache"}/tla-linux/$engine
installed=${XDG_DATA_HOME:-"$HOME/.local/share"}/godot/export_templates/$engine.stable
archive_sha=f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011
binary_sha=d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63
version=$(sed -n 's/^config\/version="\([0-9.]*\)"/\1/p' game/project.godot)
[[ -n "$version" && $("$godot" --version) == "$engine.stable"* ]] || {
    echo "Este pacote usa Godot $engine stable. Ajuste GODOT para o executável correto." >&2
    exit 1
}

check_hash() {
    printf '%s  %s\n' "$1" "$2" | sha256sum --check -
}

mkdir -p build "$cache"
if [[ -f "$installed/$template" ]]; then
    source_template="$installed/$template"
else
    source_template="$cache/$template"
    if [[ ! -f "$source_template" ]]; then
        if [[ ! -f "$cache/templates.tpz" ]]; then
            url="https://github.com/godotengine/godot-builds/releases/download/${engine}-stable/Godot_v${engine}-stable_export_templates.tpz"
            curl -fL --retry 3 -C - "$url" -o "$cache/templates.tpz.part"
            check_hash "$archive_sha" "$cache/templates.tpz.part"
            mv "$cache/templates.tpz.part" "$cache/templates.tpz"
        fi
        check_hash "$archive_sha" "$cache/templates.tpz"
        unzip -jo "$cache/templates.tpz" "templates/$template" -d "$cache"
    fi
fi
check_hash "$binary_sha" "$source_template"

work=$(mktemp -d "$root/build/.export-XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
export XDG_DATA_HOME="$work/data" XDG_CONFIG_HOME="$work/config"
dest="$XDG_DATA_HOME/godot/export_templates/$engine.stable"
stage="$work/linux"
mkdir -p "$stage" "$dest" "$XDG_CONFIG_HOME"
ln -s "$source_template" "$dest/$template"
printf '%s\n' "$engine.stable" > "$dest/version.txt"

"$godot" --headless --path game --import 2>&1 | tee "$work/import.log"
"$godot" --headless --path game --export-release Linux "$stage/TheLastArrow.x86_64" 2>&1 | tee "$work/export.log"
if grep -Eq 'ERROR:|Storing File: res://tests/' "$work/import.log" "$work/export.log"; then
    echo "Confira a importação e a lista de arquivos exportados." >&2
    exit 1
fi
test -s "$stage/TheLastArrow.pck"
chmod 755 "$stage/TheLastArrow.x86_64"
chmod 644 "$stage/TheLastArrow.pck"
cp -R packaging/licenses "$stage/"
"$stage/TheLastArrow.x86_64" --headless -- --smoke 2>&1 | tee "$work/smoke.log"
grep -q '^TLA_SMOKE .*"replay":true' "$work/smoke.log"
if grep -Eq 'SCRIPT ERROR|ERROR:|WARNING:' "$work/smoke.log"; then
    echo "Falha na verificação do executável." >&2
    exit 1
fi
TLA_TEST_HOME="$XDG_DATA_HOME" "$godot" --headless --main-pack "$stage/TheLastArrow.pck" \
    --script "$root/game/tests/pad_session.gd" -- --combo --pad=ps 2>&1 | tee "$work/pads.log"
grep -q '^Combo com controles: .* 0 falhas\.' "$work/pads.log"
if grep -Eq 'SCRIPT ERROR|ERROR:' "$work/pads.log"; then
    echo "Falha no teste dos controles do pacote." >&2
    exit 1
fi

package="TheLastArrow-$version-linux-x86_64.tar.gz"
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 \
    --transform="s,^linux,TheLastArrow," -C "$work" -cf - linux | gzip -n > "$work/$package"
mkdir -p build/linux/licenses
# Never truncate the running game or its open pack. The export staging
# directory is on the same filesystem, so each rename is atomic.
for file in TheLastArrow.x86_64 TheLastArrow.pck; do
    if ! cmp -s "$stage/$file" "build/linux/$file"; then
        mv -f -- "$stage/$file" "build/linux/$file"
    fi
done
install -m 644 "$stage"/licenses/*.txt build/linux/licenses/
python3 packaging/steam/prepare.py --check
mv "$work/$package" build/
(cd build && sha256sum "$package" | tee "$package.sha256")
echo "Pronto para jogar em $root/build/linux/TheLastArrow.x86_64"
