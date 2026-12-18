# Instruções para agentes — The Last Arrow

## Regra obrigatória: novas frentes entram primeiro no Modo Dev

Sempre que criar ou integrar **novos personagens, variações visuais, skins, novos mapas, arenas experimentais ou mecânicas ainda em teste** (tanto no PC do Lucas quanto no PC da Isa):

1. **Isole primeiro no Modo Dev (`game/dev/` + `game/dev/dev_mode.gd`)**:
   - **Nunca altere o elenco oficial (`Rules.ROSTER`) nem os mapas/modos oficiais (Versus, Co-op, LAN)** antes de validação jogável e aprovação explícita do Lucas e da Isa.
   - Siga o [ADR 0002 — Isolar protótipos jogáveis no Modo Dev](docs/adr/0002-modo-dev-isolado.md).
   - O Modo Dev deve permitir testar e alternar os protótipos em tempo real (seleção de arqueiros, Opções Dev, pausa e atalhos A/B na arena), compartilhando o núcleo de simulação para que física, controles e hitboxes sejam fiéis à partida real.
2. **Integre na `main` sem quebrar o jogo oficial**:
   - Em vez de deixar entregas presas em branches paralelas ou apenas em pastas de prévia fora do git, integre a novidade no **Modo Dev** na `main`, valide os testes (`game/tests/modo_dev.gd`, `tools/test-session.sh`, suíte de simulação), exporte (`tools/build-linux.sh`) e instale no atalho sem fechar o jogo aberto.
   - Só promova um recurso do Modo Dev para o jogo oficial depois de testado e aprovado.
3. **Sincronização entre PCs (`lol` e `pc-isa`)**:
   - Antes de mexer, dê `git fetch` e verifique se há trabalho recente no outro PC ou no GitHub (`origin/main`).
   - Se o outro PC ou outro agente estiver editando o working tree principal, trabalhe num worktree isolado e nunca sobrescreva WIP alheio.
4. **Testes gráficos, capturas e áudio (use a bancada, sem vazar som)**:
   - Nunca rode `xvfb-run ... godot` solto no shell da sessão humana (ele herda o áudio do Lucas e vaza som no fone).
   - Para testes puramente headless, use `godot --headless --audio-driver Dummy`.
   - Para render, capturas ou testes visuais/jogáveis, rode dentro de uma bancada dedicada (`agent-bench ensure NOME` e `agent-bench exec NOME -- ...`, ou `agent-bench fila NOME rodar -- agent-bench exec NOME -- ...`), onde o runtime e o áudio ficam isolados.
5. **Efeitos sonoros (SFX) — skill oficial obrigatória (`tla-criar-sfx`)**:
   - **Daqui para frente, toda criação, revisão ou melhoria de efeitos sonoros (SFX) de personagens, armas, combate, arena ou UI deve seguir obrigatoriamente a skill oficial `tla-criar-sfx`** (`~/.agents/skills/tla-criar-sfx/SKILL.md`, fonte em `LucasOl-Skills/Omarchy/skills/projetos/jogos/tla-criar-sfx/`).
   - Padrão obrigatório: **ElevenLabs Sound Generation v2 em estéreo nativo 44.1 kHz (`-ac 2`)**, janelas `1.0–2.6 s`, composição full-spectrum com graves preservados (sem `-ac 1`, sem high-pass agressivo `140–280 Hz`, sem frases musicais/instrumentos colados em ações rápidas de combate/UI), auditoria por **escuta + espectro**, e integração inicial isolada no **Laboratório de SFX do Modo Dev** (`game/dev/sfx/` + `tools/sfx_dev_lab.py`) antes de qualquer promoção para `game/audio/clips/`.
   - **Kit oficial aprovado (18/12/2026):** **`LoL · Lâmina & Vento`** promovido para toda a base oficial do jogo (`game/audio/clips/sfx/`, 37 bancos estéreo via `tools/sfx_official_lol.py`, cobrindo Mizu, Storm Dragon, Cavaleiro Negro/Guts, combate, superfícies, arena e interface).
   - Não gere novos SFX oficiais por síntese procedural legada (`tools/sfx.py`) nem sobrescreva `game/audio/clips/` sem aprovação explícita do Lucas.
6. **Animações — regra obrigatória anti-teleporte e técnica principal de personagens (18/12/2026)**:
   - **Proibido teleporte ou salto brusco entre quadros:** nenhuma animação de personagem (corrida, repouso, agache, pulo, combate) pode deslocar o centro do corpo lateralmente ou verticalmente de forma brusca entre quadros consecutivos. Ancore o `pivot_x` sempre pela mediana horizontal do tronco/cabeça (nunca alternando entre pé da frente e pé de trás). Esta regra é validada automaticamente em `game/tests/cast.gd` e `game/tests/modo_dev.gd`.
   - **Técnica principal #1 de personagens:** **`SpriteGen`** (melhor qualidade visual, detalhe e fidelidade; meta **~16 quadros reais por ação** para fluidez sem teleportes). Técnicas secundárias promissoras para refino futuro: **`Video2Sprite`** (mais quadros, ritmo mais controlado e sem pisca/teleporte), **`Dotomata`** (completar ações e corrigir bugs como rotação da espada na mira) e **`3D-2D`** (explorar aprendizados da skill `/si-3d` para elevar qualidade). Técnica **`Rig2D` reprovada e removida**. Veja o veredito completo em `/home/lho/relatorios/guts-lab-20261217/VEREDITO.md`.
