# Modo Dev

**Modo Dev → Escolha seu arqueiro → Regras → Mapa-múndi → Começar.** É o fluxo do Versus local. Com um jogador e nenhum bot, o jogo abre o treino livre. Os protótipos não aparecem no Versus oficial, Co-op ou LAN.

## Elenco

Cada coluna escolhe um personagem diretamente com esquerda/direita. O elenco curado do Modo Dev mantém **8 entradas**: **Mizu**, **Storm Dragon**, **Itachi** (entrega paralela integrada), as quatro variantes HD 2× mantidas do **Guts (Cavaleiro Negro)** — **Guts · SpriteGen** (técnica principal #1), **Guts · Video2Sprite**, **Guts · Dotomata** e **Guts · 3D-2D** — além de **Sol** (em desenvolvimento com a Isa). Personagens reprovados (`Kai'Sa`, `Guts · Rig2D`, `Guts` 4× antigo, `Vyra`, `Ferro Negro`, `Breu` e `Regente`) foram removidos do projeto.

**Mizu · Claude** (`mizu_claude`) é uma versão visual da Mizu ao lado da oficial no elenco Dev: mesma classe, física, hitbox e Corte do Eco, com folha própria em `game/dev/mizu_claude/` (223 quadros em 27 ações, HD 2×, 26 cores, 111 px em pé). O arco fica na mão o tempo todo, a katana sai da bainha só no corte (iai) e no Corte do Eco, e cabelo, fita, mangas e hakama seguem o movimento em cada quadro. Corrida e repouso têm 16 quadros; mira e disparo cobrem as cinco elevações; a esquiva tem um clipe por direção e o quadro nunca é girado. A Sombra armada de quem joga com ela usa a própria silhueta. **A arte atual é provisória**: foi desenhada por código (`tools/mizu_claude_cast.py`) e fica abaixo da Mizu oficial em acabamento. A arte definitiva segue a técnica principal do projeto (SpriteGen): `tools/mizu_claude_gen.py` gera as folhas com um modelo de imagem a partir de uma âncora travada e da Mizu oficial como referência, e faz o bake para este mesmo atlas, sem mexer em `skin.gd` nem na integração.

O menu guarda IDs visuais e o renderizador consulta `dev_opts.picks` por participante. Só a classe base entra na simulação. Todas as animações seguem a regra obrigatória **anti-teleporte** (ancoragem horizontal pelo centro do tronco, validada automaticamente em `game/tests/cast.gd` e `game/tests/modo_dev.gd`).

## Testes rápidos

Acesse pelas **Regras** ou pela **Pausa**. Selecione o participante, personagem, mapa, kit de SFX, faixa de atalhos ou o **Protótipo Impacto**. **Voltar** descarta o rascunho. **Aplicar** mantém a pontuação para trocas dentro da classe. Na pausa, uma mudança de classe pede **Reiniciar partida** e zera o placar.

**Comparar animações** abre duas escolhas independentes em uma coluna vertical limpa (sem alterar a partida): **↑↓** navega entre `Personagem A`, `Personagem B`, `Ação`, `Ritmo`, `Quadro` e `Voltar`; **←→** ajusta o item focado; no controle, **LB/RB** troca a ação de qualquer linha, **Y** alterna o ritmo e **X** pausa/retoma; no teclado, **Q/E** troca a ação. Mover o quadro pausa os dois lados na mesma fase.

Durante o combate: **R3** avança o mapa, **L3** percorre o elenco do jogador (**Tab** no teclado), **View/Share** ou **8/9** alterna o kit de SFX, **6** liga/desliga o **Protótipo Impacto** e **7** alterna a faixa de atalhos. **1 a 5** e **Z** selecionam as 6 fases da Cidade do Eclipse; **N** e **O** alternam entre os dois acabamentos do salão de gelo. **Start** ou **Esc** pausa.

## Mapa-múndi

Use esquerda/direita para escolher entre os **9 destinos curados**: as **6 fases oficiais da Cidade do Eclipse** e os **3 mapas de gelo** (**Gelo · Nano Banana**, **Salão de Gelo** e **Fortaleza de Gelo** com os sete salões). `--dev --dev-play --dev-map=ice` abre a Fortaleza diretamente.

**Cidade do Eclipse** (pacote oficial de 6 fases no Versus, LAN e Modo Dev) começa nas Muralhas. Com dois ou mais participantes (inclusive bots), cada rodada avança para a próxima fase e a sexta volta à primeira se a partida continuar. No treino, troque livremente. A mudança de geometria recoloca todos nos pontos seguros da fase, limpa os projéteis e preserva o placar.

1. **Muralhas** (`eclipse_1`) — atravesse a ponte alta, passe sob as caixas ou abra os portões com um golpe de perto ou uma explosão.
2. **Rosácea** (`eclipse_3`) — santuário inundado com ponte central quebrável sob a rosácea, pilares destrutíveis e quedas pelo espelho d'água.
3. **Abismo** (`eclipse_4`) — ilhas em torno do poço; caia pelo centro para reaparecer no alto.
4. **Eclipse** (`eclipse_5`) — altar entre dois anéis, com trechos frágeis e passagens destrutíveis.
5. **Salão do Eclipse** (`zenite_1`) — duas passarelas longas sob o eclipse e altar central elevado.
6. **Pátio das Colunas** (`zenite_2`) — pilares altos de wall-jump e combate aéreo aberto.

Mapas descartados (`Porto das Lanternas`, `Biblioteca Invertida`, `Deserto de Sal`, `Torre do Relógio`, `Minas de Vidro`, `Cemitério de Navios` e as fases redundantes `Zênite 3–7`) foram removidos do jogo.

A arena Dev renderiza em 3840×2160 quando a saída comporta essa resolução. As plataformas são compostas em 4K; as pinturas distantes têm resolução menor. A interface e o jogo oficial continuam em 1920×1080.

Na seleção, corrida e esquiva comparam velocidades, alcance mede a distância do golpe e cadência compara `HZ / shot`. Cada barra cheia corresponde ao maior valor daquele elenco. A mira direcional tem as mesmas oito direções para todos. A velocidade herdada do movimento pode variar sem mudar a direção escolhida.

## Manutenção

A partida só carrega recursos locais. Os experimentos não mudam o elenco nem a simulação de Versus, LAN ou Co-op. Veja [ADR 0002](adr/0002-modo-dev-isolado.md).

A partir da raiz do projeto, com Pillow e NumPy:

- `python3 -I tools/guts_spritegen_cast.py` (e scripts irmãos `guts_vid2spr_cast.py`, `guts_dotomata_cast.py`, `guts_3d2d_cast.py`, `itachi_cast.py`) recompõem folhas, atlas e retratos do Modo Dev com ancoragem anti-teleporte.
- `python3 -I tools/mizu_claude_cast.py` redesenha a folha, o atlas (com o ritmo de cada clipe, lido por `game/dev/mizu_claude/skin.gd`) e o cartão de seleção de Mizu · Claude. Com `--sheet PASTA` grava também tiras de conferência e GIFs. O resultado é sempre o mesmo para o mesmo script.
- `tools/mizu_claude_gen.py` é o caminho da arte definitiva de Mizu · Claude: `refs` recorta a referência da Mizu oficial para `.local/mizu_claude_src/`, `anchor` gera a âncora travada e o retrato, `gen` gera 29 folhas (uma por ação, com célula de calibração; repouso e corrida em duas folhas de 8 quadros) e `bake` grava `cast.png`, `atlas.gd` e `ui/mizu.png` com os mesmos 223 quadros e ritmos que `skin.gd` lê. `anchor` e `gen` precisam de um motor de imagem (9Router: `NINEROUTER_URL`, `NINEROUTER_KEY`); `selftest` prova o bake sem motor, com folhas montadas a partir de `tools/cast_src/mizu`.
- `python3 -I tools/eclipse_city.py` usa as grades de `game/sim/maps.gd` para gerar o plano sólido, as passarelas e as peças quebráveis na ordem da máscara de colisão. Aceita os números das fases como argumentos. `sky.gd` e `air.gdshader` usam o relógio da arena para o movimento dos fundos.
- `python3 -I tools/tide_title.py` redesenha as pinceladas, os links, o selo Dev e a sombra inferior da ilustração.
- Depois de importar no Godot, use `tools/test-session.sh` e `godot --headless --path game --script res://tests/modo_dev.gd` (com dados de usuário temporários). `tools/build-linux.sh` exporta, testa e instala na pasta usada por `jogar`. Teste também os recursos carregados dinamicamente com `godot --headless --main-pack "$PWD/build/linux/TheLastArrow.pck" --script "$PWD/game/tests/modo_dev.gd"`.
- `tools/dev-shots.gd` captura o menu, os movimentos do comparador, todos os destinos e uma amostra em 4K. Execute na fila de uma bancada, com `TLA_PROOFS` apontando para uma pasta nova e `XDG_DATA_HOME` temporário. `timing.json` relaciona nome, quantidade de amostras e duração de cada ação.
