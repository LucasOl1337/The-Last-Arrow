#!/usr/bin/env bash
# Works from the project or through ~/.local/bin/the-last-arrow-dev.
set -euo pipefail
cd -- "$(dirname -- "$(readlink -f -- "$0")")/.."
godot=${GODOT:-godot}
command=${1:-editor}
if (($#)); then shift; fi
if [[ $command == poses || $command == jogar ]] && [[ ! -d game/.godot/imported ]]; then
    "$godot" --headless --path game --import
fi
case "$command" in
    editor) exec "$godot" --editor --path game "$@" ;;
    jogar) exec "$godot" --path game "$@" ;;
    poses) exec "$godot" --path game --script "$PWD/tools/poses.gd" "$@" ;;
    compilar) exec tools/build-linux.sh "$@" ;;
    testar)
        "$godot" --headless --path game --import
        for suite in controls cast sim_mechanics sim_terrain sim_combat novos_personagens \
                arsenal_rea arenas_gimmicks_rea bestiary_bosses_rea variants_rea trials_rea modes_awards_rea \
                swarm campaign encounters audio replay net_protocol stress_v1_rea solvability_v1_rea; do
            "$godot" --headless --path game --script "res://tests/$suite.gd"
        done
        "$godot" --headless --path game --script "$PWD/tools/poses.gd" --quit-after 3
        exec tools/test-session.sh
        ;;
    animacoes)
        node tools/cast.mjs "$@"
        python3 tools/cast_px.py
        "$godot" --headless --path game --import
        exec "$godot" --headless --path game --script res://tests/cast.gd
        ;;
    -h|--help|ajuda) echo 'the-last-arrow-dev [editor|jogar|testar|compilar|animacoes|poses]' ;;
    *) echo "Ação desconhecida. Veja the-last-arrow-dev ajuda." >&2; exit 2 ;;
esac
