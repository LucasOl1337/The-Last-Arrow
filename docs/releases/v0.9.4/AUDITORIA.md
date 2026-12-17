# Auditoria de Release — The Last Arrow v0.9.4

- **Data:** 17/12/2026
- **Repositório oficial:** `https://github.com/LucasOl1337/The-Last-Arrow.git` (branch `main`)
- **Base oficial anterior (GitHub Releases):** `v0.1.0` (publicado em 22/06/2026 na branch legada `agent-loop`, protótipo Unity; ancestral comum distante `86758c6`).
- **Base da linha Godot 4.7.2 usada para recorte:** `cbd25ea` (ponto de divergência entre `origin/main` e `main` local) e `11bfe96` (início da linha Godot 0.5.1 / 0.9.3).
- **Versão anterior em `game/project.godot`:** `0.9.3` → **Versão deste release:** `0.9.4`.
- **Integração realizada:**
  - `origin/main` (`7aab770` — Regente v2; e `060d66e` — Cidadela do Zênite com 7 fases rotativas + Sol Eclipse Dourado animado no Modo Dev) integrado via merge preservando o elenco enxuto aprovado (`mizu`, `storm`, `kaisa`, `guts`, `vyra`, `ferro`, `breu`, `regente`, `sol`, sem reintroduzir os 15 protótipos removidos em `6677f86` nem `eclipse_2`).
  - Entregas locais consolidadas em `main`: promoção da Cidade do Eclipse ao Versus/LAN oficial (4K UHD + protocolo `0x544c410a`), integração da Kai'Sa 4×, Laboratório de SFX + 4 kits estéreo padrão League of Legends (`lol_yasuo`, `lol_agua`, `lol_sombra`, `lol_arcade`), Cidadela do Zênite (7 fases) e Sol (11 clipes animados).

## Cobertura de Agentes e Sessões

| Cliente / Agente | Estado da cobertura | Evidências consultadas |
| --- | --- | --- |
| **Antigravity (sessão atual)** | Encontrado (alta confiança) | Sessão `fc4aa9ac-7651-475c-a2c4-e94d53298efd`: Laboratório de SFX, 4 kits estéreo padrão LoL (`tools/sfx_dev_lab.py`, `game/dev/sfx/*`, `game/dev/sfx_lab.gd`, `game/audio/mixer.gd`), integração de release `v0.9.4` e skill `tla-criar-sfx`. |
| **Claude Code** | Encontrado (confiança média-alta) | `~/.claude/projects/-home-lho-Projects-The-Last-Arrow/547f8d33-f5cf-43b9-98b0-1e4c3b115f1e.jsonl` (16/12/2026) — remakes e integrações do Modo Dev. |
| **Codex** | Encontrado (confiança média-alta) | `~/.codex/sessions/2026/12/{14,17}/rollout-*.jsonl` (5 sessões correlacionadas a `/home/lho/Projects/The-Last-Arrow`, incluindo entregas de 17/12/2026: Cidade do Eclipse oficial, Kai'Sa, remakes 4×, comparador Dev). |
| **Pi** | Encontrado (confiança média) | `~/.pi/agent/sessions/--home-lho-Projects-The-Last-Arrow--/2026-12-16T22-46-13-635Z_01a28108-e583-71cb-9380-10d7dd101551.jsonl` e sessões em Combo/home correlacionadas ao projeto. |
| **Hermes** | Encontrado (referência indireta) | `~/.hermes/state.db` e despachos de 14–15/12/2026 mencionam o projeto em relatórios operacionais; sem commits diretos atribuídos. |
| **Grok** | Nenhuma sessão relacionada encontrada | Diretório `~/.grok` presente, sem sessões recentes vinculadas a `The-Last-Arrow`. |
| **Orca** | Fonte indisponível | `~/.orca` ausente neste ambiente. |
| **GitHub / `pc-isa`** | Encontrado (alta confiança) | Commits `7aab770` (Regente v2), `060d66e` (Cidadela do Zênite + Sol) e `cbd25ea` (`pc-isa/main`). |

## Exclusões e Frentes Paralelas Preservadas

- **Worktree `dev/impacto-fatal-6415` (`5059979`):** protótipo experimental "Impacto" (`game/dev/impact/`, câmera fatal e vitória sem flechas) mantido em branch/worktree separado sem alteração, fora da `main` até revisão explícita do Lucas.
- **Assets brutos de geração (`.local/sfx_dev_takes/`):** mantidos fora do Git (`.gitignore`) e fora do `.pck` exportado.
- **Documentação interna de direção criativa (`docs/direcao-criativa.md`, `docs/sessoes/2026-12-17.md`):** versionada na `main`, omitida das notas públicas por ser pauta interna de design.

## Validações Executadas no Candidato `v0.9.4`

- `audio.gd`: **195 verificações, 0 falhas**
- `campaign.gd`: **1164 verificações, 0 falhas**
- `cast.gd`: **2535 verificações, 0 falhas**
- `controls.gd`: **265 verificações, 0 falhas**
- `dev_comparison.gd`: **0 falhas**
- `encounters.gd`, `feel.gd` (260/0), `framing.gd` (28/0), `hero_cards.gd` (0), `ice_column.gd` (ok)
- `modo_dev.gd`: **2221 verificações, 0 falhas** (inclui Kai'Sa, Regente, Sol, Cidadela do Zênite 7 fases, R3 debounce, Laboratório de SFX e troca ao vivo)
- `net_duel.gd` (43/0), `net_protocol.gd` (**39180/0**), `net_scene.gd` (20/0)
- `platform_drop.gd` (33/0), `replay.gd` (20/0), `sim_balance.gd`, `sim_combat.gd` (49/0), `sim_mechanics.gd` (**3003/0**), `sim_terrain.gd` (**798/0**)
- `sim_curtain.gd`: **1 falha preexistente** (744 verificações; bots em mapas experimentais Dev + `eclipse_1`/`ice_hall`/`rift5` encostam na cortina — comportamento preexistente registrado como risco residual).
- `tools/test-session.sh`: **88 + 133 verificações, 0 falhas**.
- `tools/test-network.sh`: host sobe e escuta em `10.203.47.1` após ajuste do fluxo de 3 etapas em `tools/lan-peer.gd`, mas a verificação de spawn do `guest` em `lan-peer.gd` (`guest.pos.x > 1410`) ainda assume o antigo mapa padrão `moss` (atual: `ice`) — registrado como risco residual de teste (o protocolo e duelo LAN seguem cobertos por `net_protocol.gd`, `net_duel.gd` e `net_scene.gd` com 0 falhas).
- `tools/build-linux.sh` (`TLA_SMOKE` + `pad_session.gd` + verificação Steam depot) e `tools/instalar-linux.sh`: executados e confirmados antes da publicação.

## Migrations, Deploy e Infraestrutura

- **Migrations de banco:** não aplicável (jogo desktop offline/LAN sem banco remoto).
- **Deploy web/servidor:** não aplicável (distribuição desktop via GitHub Releases + instalação local Linux via `tools/instalar-linux.sh`, sem janela de indisponibilidade e sem fechar instância aberta).
- **Revisão publicada e prova:** tag `v0.9.4` (`25e5f62`) publicada em `https://github.com/LucasOl1337/The-Last-Arrow/releases/tag/v0.9.4`; `TheLastArrow-0.9.4-linux-x86_64.tar.gz` conferido por SHA256 (`2d492807a52a6b40c077090e054e44400db002108af1fdde23b76ad67efc48d2`) no GitHub e localmente; versão `0.9.4` embutida em `game/project.godot` / `TheLastArrow.pck`; primeiro uso real confirmado pelo Lucas no executável instalado em 17/12/2026 (19:32–19:35 BRT).
- **Consumidores verificados na máquina:** atalho Linux/Combo `~/.local/share/applications/io.github.LucasOl1337.TheLastArrow.desktop` atualizado para `/home/lho/Projects/The-Last-Arrow/jogar`; timer `nonno-tla-20261218.timer` (lembrete de direção criativa) não afetado; nenhum cron ou outro consumidor externo quebrado.
- **Divisão de escopo (`/si-release`):**
  - **Produto:** `/home/lho/Projects/The-Last-Arrow` (`v0.9.4` em `25e5f62`, seguido de `AGENTS.md` e `docs/acervo.md` na `main`).
  - **Satélites:** `/home/lho/Projects/LucasOl-Skills` (`Omarchy/skills/projetos/jogos/tla-criar-sfx/{SKILL.md,agents/openai.yaml}` publicado em branch dedicada `feat/tla-criar-sfx-17dez` + symlinks em `~/.agents/skills`, `~/.gemini/skills`, `~/.claude/skills`, `~/.codex/skills`).
  - **Alheio (preservado sem alteração):** worktree `dev/impacto-fatal-6415` (`5059979`), arquivos não rastreados paralelos (`game/dev/cast/guts_*`, `game/dev/impact/`, `game/dev/ui/guts_*`, `game/tests/dev_impact.gd`, `tools/guts_*`) e WIP de outras frentes em `LucasOl-Skills`.
- **Rollback exato:** `git checkout d691375 && bash tools/build-linux.sh && bash tools/instalar-linux.sh` (ou baixar o artefato anterior no GitHub Releases).
