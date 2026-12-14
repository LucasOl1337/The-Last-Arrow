#!/usr/bin/env bash
# Register a working copy in the Linux application menu and Combo.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
root=$PWD
id=io.github.LucasOl1337.TheLastArrow
applications=$HOME/.local/share/applications
icons=$HOME/.local/share/icons/combo-jogos
bin=$HOME/.local/bin
dev=false
if [[ ${1:-} == --dev ]]; then dev=true; shift; fi
if (($#)); then echo 'Use tools/instalar-linux.sh [--dev]' >&2; exit 2; fi
if [[ ! -x build/linux/TheLastArrow.x86_64 || ! -s build/linux/TheLastArrow.pck ]]; then
    echo 'Gere o pacote com tools/build-linux.sh antes de instalar.' >&2
    exit 1
fi
if $dev; then
    command -v "${GODOT:-godot}" >/dev/null
    [[ -x tools/desenvolver.sh ]]
fi
temp=$(mktemp -d)
trap 'rm -r -- "$temp"' EXIT
# Desktop entry Exec has its own quoting and field code rules.
launch=$(python3 - "$root/jogar" "$root/tools/desenvolver.sh" <<'PY'
import sys
for name in sys.argv[1:]:
    if any(c in name for c in '\n\r\t'):
        sys.exit('O caminho de instalação contém caracteres de controle.')
    text = ''.join(('\\\\' if c in '\\"$`' else '') + c for c in name)
    print('"' + text.replace('%', '%%') + '"')
PY
)
game=${launch%%$'\n'*}
editor=${launch#*$'\n'}
cat > "$temp/$id.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=The Last Arrow
Comment=Duelo de arqueiros para até quatro jogadores
Exec=$game
TryExec=$root/jogar
Icon=$root/game/art/icon.png
Terminal=false
Categories=Game;ActionGame;ArcadeGame;
Keywords=arqueiros;flecha;arena;multiplayer;TLA;
Actions=Watch;

[Desktop Action Watch]
Name=Assistir a uma partida
Exec=$game -- --demo
EOF
if $dev; then
    cat > "$temp/$id.Editor.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=The Last Arrow Editor
Comment=Editar o projeto do jogo no Godot
Exec=$editor editor
TryExec=$root/tools/desenvolver.sh
Icon=applications-development
Terminal=false
Categories=Development;IDE;
Keywords=Godot;TLA;desenvolvimento;
Actions=Poses;

[Desktop Action Poses]
Name=Examinar animações
Exec=$editor poses
EOF
fi
if command -v desktop-file-validate >/dev/null; then desktop-file-validate "$temp"/*.desktop; fi
mkdir -p "$applications" "$icons"
install -m 644 "packaging/combo/$id.png" "$icons/"
install -m 644 "$temp"/*.desktop "$applications/"
if $dev; then
    mkdir -p "$bin"
    ln -sfnT "$root/tools/desenvolver.sh" "$bin/the-last-arrow-dev"
fi
if command -v update-desktop-database >/dev/null; then update-desktop-database "$applications"; fi
printf 'Atalhos instalados em %s\n' "$applications"
