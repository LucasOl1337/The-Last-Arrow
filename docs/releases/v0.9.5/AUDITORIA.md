# Auditoria de Release — The Last Arrow v0.9.5

- **Data:** 17/12/2026
- **Repositório oficial:** `https://github.com/LucasOl1337/The-Last-Arrow.git` (branch `main`)
- **Base oficial anterior (GitHub Releases):** `v0.9.4` (commit `25e5f62`, publicado em 17/12/2026 na branch `main`).
- **Versão anterior em `game/project.godot`:** `0.9.4` → **Versão deste release:** `0.9.5`.
- **Alcance Git (`v0.9.4..HEAD`):**
  - `83df4b0` — `docs(agents): oficializa skill tla-criar-sfx como padrão obrigatório para gerar SFX`
  - Integração das 5 variantes HD 2× do Guts (Cavaleiro Negro) no Modo Dev (`game/dev/dev_mode.gd`, `game/dev/cast/knight_guts_*.png`, `game/dev/cast/guts_*_atlas.gd`, `game/dev/ui/guts_*.png`, `tools/guts_*_cast.py`, `game/tests/modo_dev.gd`, `game/project.godot`).

## Matriz de Evidências (v0.9.4 → v0.9.5)

| Entrega | Comportamento anterior → atual | Arquivos / Evidências | Agente / Sessão | Situação | Destino |
| --- | --- | --- | --- | --- | --- |
| **Guts · Video2Sprite** | Guts 4× com 3 poses de corrida → variante HD 2× (`114 px`) com 245 quadros únicos via vídeo Veo 3.1 Lite + `bensanmorris/video2spritesheet` | `tools/guts_vid2spr_cast.py`, `game/dev/cast/knight_guts_vid2spr.png`, `guts_vid2spr_atlas.gd`, `game/dev/ui/guts_vid2spr.png` | Antigravity Neon High (`74ab8a80-c9f5-4519-99b0-4c9cf45b6aac`, alta confiança) | Integrada e validada | Notas + Arte |
| **Guts · Dotomata** | Sem variante Sunburst+Dotomata → variante HD 2× (`116 px`) com 196 quadros únicos validados por `zeikar/dotomata` | `tools/guts_dotomata_cast.py`, `game/dev/cast/knight_guts_dotomata.png`, `guts_dotomata_atlas.gd`, `game/dev/ui/guts_dotomata.png` | Antigravity Neon High (`594481f7-f3d1-452f-9f7b-80b6b6dd647e`, alta confiança) | Integrada e validada | Notas + Arte |
| **Guts · SpriteGen** | Sem variante anti-drift+pixel-cat → variante HD 2× (`112 px`) com 196 quadros únicos via `aldegad/sprite-gen` + `pyros-projects/pixel-cat` | `tools/guts_spritegen_cast.py`, `game/dev/cast/knight_guts_spritegen.png`, `guts_spritegen_atlas.gd`, `game/dev/ui/guts_spritegen.png` | Antigravity Neon High (`dd087871-944a-4c2b-b5fc-24dbdb9bae8e`, alta confiança) | Integrada e validada | Notas + Arte |
| **Guts · 3D-2D** | Sem pipeline 3D→2D → variante HD 2× (`114–118 px`) com 268 quadros únicos via Godot 3D ortográfico estilo *Dead Cells* | `tools/guts_3d2d_cast.py`, `game/dev/cast/knight_guts_3d2d.png`, `guts_3d2d_atlas.gd`, `game/dev/ui/guts_3d2d.png` | Antigravity Neon High (`df295b26-9332-4da4-80f7-0411269a926f`, alta confiança) | Integrada e validada | Notas + Arte |
| **Guts · Rig2D** | Sem rig 2D pixel art → variante HD 2× (`112 px`) com 260 quadros únicos via `GAlbanese09/spritebrew` + rig hierárquico + capa física 9 segmentos + re-outline 1 px | `tools/guts_rig2d_cast.py`, `game/dev/cast/knight_guts_rig2d.png`, `guts_rig2d_atlas.gd`, `game/dev/ui/guts_rig2d.png` | Antigravity Neon High (`6487f225-5ad1-489e-88db-153cd425bbed`, alta confiança) | Integrada e validada | Notas + Arte |
| **Integração Modo Dev + Densidade HD 2×** | `knight_density` fixo em `4.0` e 9 personagens no Dev → suporte simultâneo a `2.0` (5 novos Guts) e `4.0` (anteriores), 14 personagens no Modo Dev, 5.114 verificações | `game/dev/dev_mode.gd`, `game/tests/modo_dev.gd`, `game/project.godot` | Antigravity Neon High (`bb49dec0-2fdb-426b-b6c1-09d3f1af7c6c`, alta confiança) | Integrada e validada | Notas + Arte |
| **Padrão oficial `tla-criar-sfx`** | Convenção de SFX informal → documentada em `AGENTS.md` | `AGENTS.md` (`83df4b0`) | Sessão anterior em `origin/main` (evidência Git) | Integrada | Notas + Arte |

## Cobertura de Agentes e Sessões

| Cliente / Agente | Estado da cobertura | Evidências consultadas |
| --- | --- | --- |
| **Antigravity (coordenador + 5 subagentes Neon High)** | Encontrado (alta confiança) | Sessão coordenadora `bb49dec0-2fdb-426b-b6c1-09d3f1af7c6c` + 5 subagentes paralelos (`74ab8a80`, `594481f7`, `dd087871`, `df295b26`, `6487f225`) e `fc4aa9ac` (base `v0.9.4`). |
| **Claude Code** | Nenhuma sessão nova após `v0.9.4` | `~/.claude/projects/-home-lho-Projects-The-Last-Arrow/` consultado; última atividade coberta na `v0.9.4`. |
| **Codex** | Nenhuma sessão nova após `v0.9.4` | `~/.codex/sessions/2026/12/` consultado; entregas anteriores já cobertas em `v0.9.4`. |
| **Hermes** | Nenhuma sessão direta no escopo `v0.9.5` | `~/.hermes/` consultado; menções anteriores apenas operacionais. |
| **Pi** | Nenhuma sessão nova após `v0.9.4` | `~/.pi/` consultado; sem alterações pós-`v0.9.4`. |
| **Grok** | Nenhuma sessão relacionada encontrada | `~/.grok` presente, sem sessões ligadas a `The-Last-Arrow`. |
| **Orca** | Fonte indisponível | `~/.orca` ausente neste ambiente. |

## Exclusões e Trabalho Paralelo Preservado

- **Protótipo "Impacto" (`game/dev/impact/`, `game/tests/dev_impact.gd` + stash `wip-impacto-fatal-preserved`):** trabalho paralelo inacabado (6 falhas em `dev_impact.gd`), preservado fora do commit e fora da `v0.9.5`.
- **Repositórios clonados e artefatos brutos (`.local/guts-lab/`):** ignorados pelo `.gitignore`, fora do repositório e fora do `.pck`.

## Validações Executadas no Candidato `v0.9.5`

- `godot --headless --path game --import` — OK
- `modo_dev.gd`: **5.114 verificações, 0 falhas**
- `dev_comparison.gd`: **0 falhas**
- `hero_cards.gd`: **0 falhas**
- `audio.gd`: **195 verificações, 0 falhas**
- `cast.gd`: **2.535 verificações, 0 falhas**
- `net_duel.gd` (**43/0**), `net_protocol.gd` (**39.180/0**), `net_scene.gd` (**20/0**): **0 falhas**
- `tools/test-session.sh` (`session.gd` 88/0 + `pad_session.gd` 133/0): **0 falhas**
- `tools/build-linux.sh` (`TheLastArrow-0.9.5-linux-x86_64.tar.gz`, SHA-256 `8baf2a270c2694a0f324b26a8cdc3d084245e6f96c18ef599ab93a9ec9694962`, `TLA_SMOKE` + `pad_session.gd` + Steam depot): **OK**
- `tools/test-network.sh` (namespace `unshare`/`tc netem` no host): timeout preexistente do ambiente (`TLA_LAN_FAIL host Tempo esgotado`), sem alterações em `game/net/` e com todas as 3 suítes determinísticas de rede (`net_duel`, `net_protocol`, `net_scene`) em **0 falhas**.
- `tools/instalar-linux.sh`: atalhos locais atualizados sem fechar processos abertos
- Auditoria visual real (`read_file` dos 5 comparativos 1:1 com a Mizu, das 5 grades de ciclos, da arte clara `v0.9.5-card.png` e das 3 capturas reais em jogo em `1920×1080`).

## Migrations, Deploy e Infraestrutura

- **Migrations:** não aplicável (jogo desktop offline/LAN sem banco de dados remoto).
- **Deploy web/servidor:** não aplicável.
- **Distribuição:** pacote Linux `x86_64` publicado nos assets do GitHub Release `v0.9.5` + atalho local atualizado.
