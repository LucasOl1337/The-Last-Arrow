# Modo Dev — comparação de arte

No título, entre em **Modo Dev**, confirme o Cavaleiro Negro e avance para **Opções Dev → Comparar animações**. Com um jogador e sem bots, a partida é um treino livre. Também é possível abrir o comparador na pausa. Ao voltar, a partida continua pausada.

## Como jogar

- No título, **Como jogar** abre uma demonstração com Mizu. Depois de confirmar um personagem na seleção local, **Triângulo/Y** demonstra o personagem daquele controle. Antes de confirmar, o botão continua adicionando um bot nos modos que permitem bots.
- O personagem responde sem atravessar o cenário. Os controles destacados seguem o esquema escolhido em Opções, inclusive os gatilhos. Experimente os dois analógicos, agachar, pular, mirar, soltar o disparo, esquivar, golpear e usar o poder. **Círculo/B** demonstra o golpe. **Options/Menu (Start)** volta sem desfazer a confirmação.
- No PC, o guia demonstra as teclas de P1 e a mira do mouse nos esquemas que a utilizam. **Tab** alterna entre demonstração e tabela de comandos de P1, P2 e controle. **Esc** volta. O diagnóstico de dispositivos e vibração continua em **Opções → Testar controles**.

## Grifo · variante do Cavaleiro

Confirme o Cavaleiro e, em **Opções Dev → Cavaleiro**, pressione **esquerda** uma vez a partir de **Ferro Negro** para selecionar **Grifo**. O elmo dourado em forma de ave, a armadura azul-petróleo e a besta de antebraço mudam o visual, mas o alcance, os controles e a Fúria continuam os do Cavaleiro. Você também pode escolher Grifo na pausa ou usar **Share/View** ou **6** na arena.

## Orla · teste de corrida

Em **Opções Dev → Cavaleiro**, pressione **esquerda** duas vezes a partir de Ferro para **Orla · Articulada** (16 poses), ou mais uma vez para **Orla · Ilustrada** (6). Na arena e na pausa, **5** entra direto no teste. Com Orla ativa, **L3**, **Tab** ou **5** troca as duas corridas sem interromper a passada. **Share/View** ou **6** percorre todos os desenhos. O comparador mostra as duas Orlas ao lado de Mizu e Ferro. O repouso é comum; as outras ações usam o desenho de Ferro Negro. A física é a do Cavaleiro.

## Comparar animações

Use **cima/baixo** para escolher Ação, Ritmo, Quadro, Usar ou Voltar. Ajuste com **esquerda/direita**. Ritmo alterna entre normal, metade, um quarto e quadro a quadro. Alterar Quadro pausa a reprodução; volte a Ritmo para retomá-la.

Compare **Mizu**, **Cavaleiro**, **Breu** (tinta e hachuras) e **Ônix** (placas articuladas) na mesma fase do movimento. **Ferro Negro** e **Cinza Lunar** ocupam a mesma coluna. Em **Usar**, escolha o desenho que vai para a arena. Ao selecionar **Grifo**, ele aparece no lugar de **Ônix**. A moldura dourada e o contador de quadros acompanham essa escolha. Os desenhos do Cavaleiro compartilham os mesmos atributos. Compare a esquiva no chão e no ar, o golpe aéreo e a transformação de Fúria.

Mizu serve de referência visual e não entra no ciclo de acabamentos. O ciclo segue o tempo do Cavaleiro. Quando os clipes têm comprimentos diferentes, os quadros de Mizu são amostrados pela fase. Para o pouso, a referência é o agachamento de Mizu; para as ações da Fúria, os movimentos básicos correspondentes, exceto a varredura, que usa o especial de Mizu.

| Na arena | Controle | Teclado |
|---|---|---|
| Ferro Negro → Breu → Ônix → Cinza Lunar → Orla ilustrada → Orla articulada → Grifo | Share/View (com Cavaleiro) | 6 |
| Arqueiros Isa (Brasa, Musgo, Sol, Ameixa, Coral, Cinza, Âmbar, Veneno, Rubi, Ferrugem) | Share/View (com Arqueiro Isa) ou Opções Dev | 8 |
| Trocar mapa | R3, em ciclo | 1–4 (Cidade), N (Nano), O (oficial) |
| A/B da última categoria alterada (com Orla: troca a corrida) | L3 | Tab |
| Pausar | Start | Esc |
| Mostrar/ocultar a faixa | — | 7 |

## Arqueiros protótipos da Isa

Os 10 arqueiros originais criados pela Isa (**Brasa**, **Musgo**, **Sol**, **Ameixa**, **Coral**, **Cinza**, **Âmbar**, **Veneno**, **Rubi** e **Ferrugem**) ficam isolados em `game/dev/isa/` e aparecem como o 4º lutador na seleção do **Modo Dev**, com cor própria de rastro de dash e retrato. Troque entre os 10 em **Opções Dev → Arqueiro Isa**, na **Pausa**, com a tecla **8** ou com **Share/View** quando estiver jogando com o Arqueiro Isa. Para re-assar as folhas a partir de `tools/isa_src/`, rode `python3 -I tools/isa_cast.py`.

**Cidade do Eclipse** começa nas Muralhas. Com dois ou mais participantes (inclusive bots), cada rodada avança para a próxima fase e a quarta volta à primeira se a partida continuar. No treino, troque livremente. A mudança de geometria recoloca todos nos pontos seguros da fase, limpa os projéteis e preserva o placar. Trocar só o acabamento ou alternar entre **Nano Banana 3 original** e **Mapa oficial** no Salão Congelado não altera a partida.

Nas passarelas finas, dê dois toques para baixo, soltando entre eles, para descer. Um só toque agacha. No HUD, o raio em zigue-zague e a palavra **RAIO** indicam que o próximo disparo atravessa paredes.

1. **Muralhas** — atravesse a ponte alta, passe sob as caixas ou abra os portões com um golpe de perto ou uma explosão.
2. **Rosácea** — santuário inundado com ponte central quebrável sob a rosácea, pilares destrutíveis e quedas pelo espelho d'água.
3. **Abismo** — ilhas em torno do poço; caia pelo centro para reaparecer no alto.
4. **Eclipse** — altar entre dois anéis, com trechos frágeis e passagens destrutíveis.

Seis mapas em teste seguem a Cidade no seletor (R3, **Opções Dev → Mapa inicial**, **Pausa → Mapa atual** ou `--dev-map=<id>`; sem tecla própria no teclado). Em duelo com dois ou mais participantes eles giram entre si a cada rodada, como as fases da Cidade; no treino a troca é livre. A geometria já é a de playtest — plataformas sólidas reforçadas, simetria exata e inícios sobre pedra — mas a pintura ainda é emprestada de arenas existentes até ganharem arte própria:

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
- `tools/dev-shots.gd` captura o menu, 16 movimentos, cinco fases, as duas referências e uma amostra em 4K. Execute na fila de uma bancada, com `TLA_PROOFS` apontando para uma pasta nova e `XDG_DATA_HOME` temporário. `timing.json` relaciona nome, quantidade de amostras e duração de cada ação.
