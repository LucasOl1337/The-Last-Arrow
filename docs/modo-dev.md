# Modo Dev

**Modo Dev → Escolha seu arqueiro → Regras → Mapa-múndi → Começar.** É o fluxo do Versus local. Com um jogador e nenhum bot, o jogo abre o treino livre. Os protótipos não aparecem no Versus oficial, Co-op ou LAN.

## Elenco

Cada coluna escolhe um personagem diretamente com esquerda/direita. Mizu, Storm Dragon, Grifo, Vyra, Ferro Negro, Breu, Ônix, Cinza Lunar, Orla · 6, Orla · 16, Brasa, Musgo, Sol, Ameixa, Coral, Cinza, Âmbar, Veneno, Rubi e Ferrugem têm entradas individuais. É possível usar Grifo e Ônix ou Brasa e Musgo ao mesmo tempo. Os cartões têm artes independentes, mas personagens da mesma classe compartilham física e golpes. Orla tem repouso e corrida próprios e usa Ferro nas demais ações da partida.

O menu guarda IDs visuais e o renderizador consulta `dev_opts.picks` por participante. Só a classe base entra na simulação. Para regenerar os dez arqueiros da Isa use `python3 -I tools/isa_cast.py`.

## Testes rápidos

Acesse pelas **Regras** ou pela **Pausa**. Selecione o participante, personagem, mapa e faixa de atalhos. **Voltar** descarta o rascunho. **Aplicar** mantém a pontuação para trocas dentro da classe. Na pausa, uma mudança de classe pede **Reiniciar partida** e zera o placar.

**Comparar animações** abre duas escolhas independentes que não alteram a partida. Cima/baixo navega, esquerda/direita ajusta A, B, ação, ritmo ou quadro. Mover o quadro pausa os dois lados na mesma fase. Retome em Ritmo. Ações sem arte são indicadas no painel correspondente.

Durante o combate: R3 avança o mapa, L3 percorre o elenco do jogador e Tab faz o mesmo para P1, Share/View ou 7 alterna a faixa. 1 a 4 selecionam as fases da Cidade, N e O alternam para os dois acabamentos do salão. No menu, Tab continua navegando. Start ou Esc pausa.

## Mapa-múndi

Use esquerda/direita para escolher entre 13 destinos, inclusive a Fortaleza de Gelo do Versus com os sete salões. `--dev --dev-play --dev-map=ice` abre esse treino diretamente.

**Cidade do Eclipse** começa nas Muralhas. Com dois ou mais participantes (inclusive bots), cada rodada avança para a próxima fase e a quarta volta à primeira se a partida continuar. No treino, troque livremente. A mudança de geometria recoloca todos nos pontos seguros da fase, limpa os projéteis e preserva o placar. Trocar só o acabamento ou alternar entre **Gelo · Nano Banana** e **Salão de Gelo** no Salão Congelado não altera a partida.

Nas passarelas finas, dê dois toques para baixo, soltando entre eles, para descer. Um só toque agacha. No HUD, o raio em zigue-zague e a palavra **RAIO** indicam que o próximo disparo atravessa paredes.

1. **Muralhas** — atravesse a ponte alta, passe sob as caixas ou abra os portões com um golpe de perto ou uma explosão.
2. **Rosácea** — santuário inundado com ponte central quebrável sob a rosácea, pilares destrutíveis e quedas pelo espelho d'água.
3. **Abismo** — ilhas em torno do poço; caia pelo centro para reaparecer no alto.
4. **Eclipse** — altar entre dois anéis, com trechos frágeis e passagens destrutíveis.

Seis mapas em teste seguem a Cidade no seletor (R3, **Mapa-múndi**, **Testes rápidos → Mapa** ou `--dev-map=<id>`; sem tecla própria no teclado). Em duelo com dois ou mais participantes eles giram entre si a cada rodada, como as fases da Cidade; no treino a troca é livre. A geometria já é a de playtest — plataformas sólidas reforçadas, simetria exata e inícios sobre pedra — mas a pintura ainda é emprestada de arenas existentes até ganharem arte própria:

1. **Porto das Lanternas** (`porto_das_lanternas`) — mastros e cais de pedra, vergas finas e caixotes quebráveis sobre o píer.
2. **Biblioteca Invertida** (`biblioteca_invertida`) — estantes inclusive no teto, galerias finas e a pilha de livros quebrável no centro baixo.
3. **Deserto de Sal** (`deserto_de_sal`) — crosta escorregadia e rachada sobre rocha de sal; os inícios pisam em pedra.
4. **Torre do Relógio** (`torre_do_relogio`) — ponteiros finos, contrapesos quebráveis e a engrenagem central embaixo.
5. **Minas de Vidro** (`minas_de_vidro`) — vidro escorregadio entre rocha escura e cristais quebráveis, sem vão vazio no fundo.
6. **Cemitério de Navios** (`cemiterio_de_navios`) — cascos e mastros de pedra, cordas finas, barris quebráveis e píeres largos.

A arena Dev renderiza em 3840×2160 quando a saída comporta essa resolução. As plataformas são compostas em 4K; as pinturas distantes têm resolução menor. A interface e o jogo oficial continuam em 1920×1080.

Na seleção, corrida e esquiva comparam velocidades, alcance mede a distância do golpe e cadência compara `HZ / shot`. Cada barra cheia corresponde ao maior valor daquele elenco. A mira direcional tem as mesmas oito direções para todos. A velocidade herdada do movimento pode variar sem mudar a direção escolhida.

## Manutenção

A partida só carrega recursos locais. Os experimentos não mudam o elenco nem a simulação de Versus, LAN ou Co-op. Veja [ADR 0002](adr/0002-modo-dev-isolado.md).

A partir da raiz do projeto, com Pillow e NumPy:

- `python3 -I tools/eclipse_cast.py` lê as pinturas em `tools/eclipse_src/`, recompõe as poses, as duas folhas, o atlas comum e o retrato.
- `python3 -I tools/eclipse_city.py` usa as grades de `game/sim/maps.gd` para gerar o plano sólido, as passarelas e as peças quebráveis na ordem da máscara de colisão. Aceita os números das fases como argumentos. `sky.gd` e `air.gdshader` usam o relógio da arena para o movimento dos fundos.
- `python3 -I tools/tide_title.py` redesenha as pinceladas, os links, o selo Dev e a sombra inferior da ilustração.
- Depois de importar no Godot, use `tools/test-session.sh` e `godot --headless --path game --script res://tests/modo_dev.gd` (com dados de usuário temporários). `tools/build-linux.sh` exporta, testa e instala na pasta usada por `jogar`. Teste também os recursos carregados dinamicamente com `godot --headless --main-pack "$PWD/build/linux/TheLastArrow.pck" --script "$PWD/game/tests/modo_dev.gd"`.
- `tools/dev-shots.gd` captura o menu, os movimentos do comparador, todos os destinos e uma amostra em 4K. Execute na fila de uma bancada, com `TLA_PROOFS` apontando para uma pasta nova e `XDG_DATA_HOME` temporário. `timing.json` relaciona nome, quantidade de amostras e duração de cada ação.
