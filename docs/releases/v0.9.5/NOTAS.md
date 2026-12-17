# The Last Arrow v0.9.5 (17/12/2026)

Laboratório comparativo de pixel art HD 2× no **Modo Dev**: cinco novas variantes jogáveis do **Guts (Cavaleiro Negro)** — cada uma produzida por uma técnica open source distinta, todas calibradas na proporção e grade pixel art da **Mizu** com 12 a 16 quadros reais na corrida, capa animada e transformação completa para a **Armadura Berserker**.

## Novidades

- **Cinco variantes HD 2× do Guts no Modo Dev** — O seletor do Modo Dev passa a oferecer cinco implementações paralelas nomeadas pela técnica usada, prontas para jogar na arena ou inspecionar lado a lado no comparador:
  - **`Guts · SpriteGen`** (`aldegad/sprite-gen` + `pyros-projects/pixel-cat` + Sunburst/Flare · 196 quadros únicos)
  - **`Guts · Dotomata`** (`zeikar/dotomata` + Sunburst · 196 quadros únicos)
  - **`Guts · Video2Sprite`** (`bensanmorris/video2spritesheet` + Veo 3.1 Lite · 245 quadros únicos)
  - **`Guts · Rig2D`** (`GAlbanese09/spritebrew` + rig 2D hierárquico com capa física · 260 quadros únicos)
  - **`Guts · 3D-2D`** (pipeline 3D→2D ortográfico estilo *Dead Cells* no Godot 3D · 268 quadros únicos)
- **Ciclos de alta fluidez com capa viva e Elmo Berserker** — Todas as cinco variantes cumprem mínimos rígidos de quadros únicos reais (`12–16` quadros em corrida e corrida Berserker, `8–12` em idle, `8–10` em melee com impacto sincronizado no quadro inicial, `6–8` em disparo da mini-besta, pulo, queda, agachado, esquiva e derrota), somando **1.165 quadros novos únicos** nos 33 clipes cada.
- **Retratos 640×640 e Comparador A/B sincronizado** — Cada técnica inclui retrato próprio na seleção de arqueiro e pode ser comparada quadro a quadro diretamente contra a **Mizu** (ou entre si) em *Regras → Testes → Comparar animações*.

## Melhorias

- **Encaixe visual e proporção alinhados à Mizu** — Todas as cinco variantes operam na mesma densidade pixel art **HD 2× (`density = 2.0`, 111–116 px cabeça-sola)** da Mizu, com silhueta chunky (~3,5 cabeças), paleta reduzida de 22–26 cores, transparência binária sem halo e contorno escuro sólido de 1 px (`#0d0a12`).
- **Diretriz oficial para criação de efeitos sonoros** — O repositório documenta o uso obrigatório da skill `tla-criar-sfx` para manter consistência sonora em novas entregas de áudio.

## Sistemas

- **Elenco oficial preservado** — O modo Versus, Co-op e LAN oficiais permanecem intactos com **Mizu** e **Storm Dragon**; as cinco novas variantes ficam isoladas em `game/dev/`.
- **Validação automatizada expandida** — A suíte `modo_dev.gd` passou de 2.007 para **5.114 verificações** com 0 falhas, validando recortes, densidade `2.0`, enquadramento no comparador e contagem mínima de quadros por ação em todas as variantes.

---

### Download e instalação (Linux x86_64)

Baixe `TheLastArrow-0.9.5-linux-x86_64.tar.gz` nos assets abaixo, confira o checksum em `TheLastArrow-0.9.5-linux-x86_64.tar.gz.sha256` e execute `TheLastArrow/TheLastArrow.x86_64`.
