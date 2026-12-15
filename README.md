# The Last Arrow

<p align="center"><img src="game/art/ui/logo.png" width="470" alt="The Last Arrow"></p>

**1.0.0 • Linux x86-64 • Godot 4.7.2**

Quatro arqueiros, até quatro participantes por arena e poucas flechas. Cada disparo que erra vira uma oportunidade para alguém. Pegue a flecha cravada, capture uma em voo com a esquiva, domine 11 arenas interativas, 11 tipos de flechas, 89 modificadores, 48 Provas de Precisão, 12 Fendas, 2 Gauntlets e o Mundo das Fendas com 5 chefes multifase!

![Mizu e Storm Dragon usam seus poderes em uma partida com quatro arqueiros no Templo do Totem](docs/partida.png)

## Jogar no Linux

Com o pacote descompactado, abra `TheLastArrow.x86_64`. Deixe o executável, o arquivo `TheLastArrow.pck` e a pasta `licenses` juntos. O jogo roda sem navegador, servidor externo ou editor.

No repositório, use `./jogar`. Ele prefere o pacote em `build/linux`. Se o pacote ainda não existir, abre o projeto com Godot 4.7.2. Para testar os arquivos que acabou de editar, use `godot --path game`.

1. Pressione **✕** no PlayStation, **A** no Xbox ou **Enter** no teclado duas vezes para entrar em uma partida contra um bot.
2. Em **Montar partida**, altere as linhas com as setas. Escolha entre **5 modos**, **11 arenas** (+ Ponte da Fenda), até **4 participantes** (humanos e bots), **4 arqueiros**, times Azul/Rubro em **Equipes** (`T` no teclado / `□` ou `X` no controle) e abra **Modificadores** para combinar até **89 variantes**. Com zero jogadores humanos, você pode assistir à partida.
3. Pressione **F5**, **Options** ou **Menu** para começar. No resultado, veja os **prêmios da partida** e escolha **Rever último lance** ou **Revanche**.

Duas pessoas podem dividir o teclado. Para três ou quatro pessoas, conecte controles adicionais. A tela de partida indica quem usa cada dispositivo.

Para jogar em dois PCs, entre em **Duelo em rede**. O anfitrião cria a sala, escolhe qualquer um dos **4 arqueiros** e qualquer uma das **11 arenas** e inicia. O outro jogador confere o IP e escolhe **Entrar na sala**. Para trocar o endereço, selecione o campo e use o teclado numérico na tela. O jogo aceita redes locais ou privadas, pela porta UDP 27947. Use a versão **1.0.0** nos dois computadores.

## Os 4 Arqueiros

Cada participante pode escolher um herói diferente ou repetir qualquer arqueiro; cada um mantém a cor do seu jogador no placar e nos marcadores.

| Arqueiro | Poder | Efeito |
| --- | --- | --- |
| **Mizu** | Corte do Eco | Avança e deixa uma sombra que repete o corte. |
| **Storm Dragon** | Descarga | Libera eletricidade em volta do corpo. |
| **Kazan** | Salto da Fênix | Avança em chamas em 8 direções, explode brasas na partida e chegada, incendeia flechas hostis e quebra blocos frágeis. |
| **Nyx** | Fenda Astral | Teleporta na direção da mira atravessando flechas e paredes finas, deixando um vórtice lunar que desacelera/estilhaça flechas e fere rivais na chegada. |

## Modos Versus (5 modos)

| Modo | Como vencer |
| --- | --- |
| **Versus** | Comece com três flechas. O último sobrevivente marca um ponto. Vence quem chegar a 3, 5 ou 7. |
| **Última Flecha** | Mesma disputa com uma flecha por participante e sem baús. Recupere cada disparo. |
| **Caçada** | Abates valem +1 e auto-abate -1. Vença pela meta de pontos (Instantânea, Rápida, Padrão, Épica) ou em 2 minutos. |
| **Equipes** | Azul contra Rubro (2v2, 2v1 ou 3v1). Fique 1,0 s sobre o aliado caído para revivê-lo com um pulso protetor. |
| **Cálice** | Domine o altar do Cálice por 2,25 s (defendendo-se dos Espíritos do Cálice) ou elimine todos os rivais. |

A mira tem oito direções, como no controle. Em voo, a flecha curva de leve na direção do rival mais próximo à frente, se não houver parede no caminho. Nos modos de rodada, uma cortina mortal surge nas laterais nos últimos 30 segundos e fecha no centro quando o tempo acaba.

A arena continua pela borda oposta. Segure o pulo para subir mais, salte na parede, agarre beiradas ou aproveite o impulso logo após a esquiva. Você pode aparar flechas com o golpe corpo a corpo e eliminar rivais ao cair sobre eles. A joia dourada no placar indica que o poder está pronto.

## Arsenal Completo: 11 Flechas, 4 Equipamentos e 5 Orbes

- **11 Flechas:** *Normal*, *Bomba* (detona em área e quebra âmbar), *Super Bomba* (explosão massiva em cadeia), *Laser* (rebate em paredes em alta velocidade), *Espinheiro* (cresce vinhas mortais ao impactar), *Broca* (perfura blocos sólidos e frágeis), *Raio* (atravessa paredes e eletrifica a área), *Pena* (voa em linha reta sem gravidade), *Gatilho* (detonação remota ao apertar tiro novamente), *Prisma* (aprisiona o rival em um cristal destrutível) e *Brinquedo* (inofensiva, derruba itens e empurra).
- **4 Equipamentos:** *Escudo* (absorve um golpe), *Asas* (permitem múltiplos saltos aéreos), *Botas Velozes* (corrida e aceleração extras) e *Espelho* (invisibilidade parcial que se revela ao atacar).
- **5 Orbes de Arena:** *Orbe das Trevas* (escurece a arena com holofotes), *Orbe do Tempo* (câmera lenta global 0,5×), *Orbe de Lava* (maré de magma que sobe e recua), *Orbe do Vazio* (deslocamento espacial contínuo) e *Orbe do Caos* (combina efeitos aleatórios).
- **Baús:** *Normal*, *Grande* (pacote triplo), *Sem Fundo* (reabre continuamente) e *Armadilha Bomba*.

## 11 Arenas Autorais (960×540) e 23 Gimmicks

Todas as 11 arenas estão disponíveis no **Duelo Local** (junto com a *Ponte da Fenda*) e no **Duelo em Rede**, com cenários múltiplos sorteados a cada rodada e 23 mecânicas interativas:

| Arena | Destaques e Gimmicks |
| --- | --- |
| **Ruínas do Musgo** | 4 cenários · molas de impulso, pêndulos e corredores clássicos. |
| **Templo do Totem** | 4 cenários · blocos alternáveis por interruptor, pilares gêmeos e lanternas explosivas. |
| **Copas Altas** | 4 cenários · correntes de vento ascendentes e vendavais nas copas. |
| **Cachoeira Sagrada** | 4 cenários · bacias de lama, comportas esmagadoras e cascatas em circuito. |
| **Raízes Antigas** | 4 cenários · sensores de proximidade, espinhos retráteis e túneis úmidos. |
| **Fortaleza de Gelo** | 7 cenários · gelo liso, gelo rachado que desaba e estalactites de teto. |
| **Forja das Engrenagens** | 4 cenários · plataformas móveis, fornalhas de lava, engrenagens e blocos alternados. |
| **Corte das Sombras** | 4 cenários · zonas de penumbra, esferas de espinhos e armadilhas góticas. |
| **Observatório Lunar** | 4 cenários · baixa gravidade lunar, prismas refletores e anéis orbitais. |
| **Navio dos Ventos** | 4 cenários · rajadas laterais, mastros móveis e convés em tempestade. |
| **Abismo do Cataclismo** | Geração **procedural determinística** a cada rodada (a partir da semente da partida) com portais e fissuras dimensionais. |

## Modificadores (89 Variantes), 48 Provas e 72 Prêmios

- **89 Modificadores (Variantes):** em **Montar partida → Modificadores**, navegue por **7 categorias** (*Regras*, *Baús*, *Flechas*, *Arqueiros*, *Maldições*, *Arena*, *Itens e Filtros*) com `Q/E` ou `LB/RB`, aplique **presets** (*Padrão*, *Torneio 1v1*, *Torneio 2v2*, *Caos Aleatório*, *Limpar Tudo*), alterne efeitos **Globais** (`Enter` / `A`) ou aplique **handicaps individuais por jogador** (`1–4`, setas ou `□`/`X`).
- **48 Provas de Precisão (Trials):** acesse pelo Menu Principal em **Provas** (16 torres × 3 tiers: *Iniciante*, *Veterano*, *Mestre*). Destrua alvos estáticos, móveis e blindados com flechas limitadas buscando 4 medalhas (**Bronze**, **Ouro**, **Diamante**, **Mestre**). Reinicie instantaneamente com `R` ou `Share/View`. Recordes salvos em `user://trials.json`.
- **72 Prêmios e Arquivos:** toda partida Versus avalia **72 prêmios pós-partida** e registra estatísticas vitalícias em **Arquivos** (partidas, tempo em combate, vitórias de Mizu/Storm/Kazan/Nyx, causas de abate, 72 prêmios desbloqueados, medalhas das 48 Provas, progresso das Fendas e histórico recente em `user://stats.json`).

## Campanha: 12 Fendas, 2 Gauntlets e Mundo das Fendas

No título escolha **Campanha**, ajuste a **Dificuldade** (*Normal*, *Hardcore*, ***Lendário***), escolha a **Expedição** (*12 Fendas*, *Gauntlets* ou *Mundo das Fendas*), o número de pessoas (1–4 locais, sem fogo amigo) e os arqueiros. **F5 / Options / Menu** inicia.

- **As 12 Fendas:** 12 fases progressivas (3 ondas cada), cobrindo **13 famílias / 45 subtipos** de inimigos (espectros, carneiros, videntes, limos, morcegos, sentinelas arqueiros, harpias, cristais, crânios, vermes escavadores, artífices, explosivos e fantasmas), da *Ponte da Fenda* e *Rainha de Geada* até a *Ascensão do Ceifador* (*Rei Ceifador*).
- **2 Gauntlets de Sobrevivência (6 ondas + Revive ativo):** *Horda das Sombras* (monstros das Fendas) e *Horda dos Arqueiros* (todas as ordens de Sentinelas Espectrais).
- **Mundo das Fendas (Dark World — 5 Campanhas + 5 Chefes Multifase):**
  1. *A Caravela Fantasma* (4 salas · chefe: **Capitão Espectral**)
  2. *Bosque das Raízes* (4 salas · chefe: **Hidra das Raízes**)
  3. *Fortaleza do Colosso* (4 salas · chefe: **Colosso de Pedra**)
  4. *Núcleo do Cataclismo* (4 salas · chefe: **Núcleo do Cataclismo**)
  5. *Provação dos Chefes* (**Boss Rush** consecutivo contra todos os **5 chefes**: *Rei Ceifador*, *Capitão Espectral*, *Hidra das Raízes*, *Colosso de Pedra* e *Núcleo do Cataclismo*!).
- **3 Dificuldades:**
  - **Normal:** 2 vidas extras + 1 por jogador no início de cada fase.
  - **Hardcore:** sem vidas extras, inimigos mais agressivos e menos tempo.
  - **Lendário:** sem vidas extras, escoltas blindadas, cadência máxima e chefes implacáveis.
- **TeamReviver cooperativo:** nos Gauntlets e no Mundo das Fendas, fique sobre um aliado caído para revivê-lo com uma onda de choque protetora. Todo progresso é salvo em `user://fendas.cfg`.

## Controle e Combo

No **Combo**, escolha **The Last Arrow**. A partida abre em tela cheia e usa só os controles. No título, confirme com o controle de P1. Em **Montar partida**, **L1/LB** vai para Regras e **R1/RB** leva ao personagem do seu controle. Use esquerda e direita para alternar entre **Mizu**, **Storm Dragon**, **Kazan** e **Nyx**. Comece com **Options / Menu**.

| Ação | PlayStation | Xbox |
| --- | --- | --- |
| Mover e mirar em oito direções | Direcional ou analógico esquerdo | Direcional ou analógico esquerdo |
| Mirar independentemente do movimento | Analógico direito | Analógico direito |
| Pular e confirmar | ✕ | A |
| Segurar para mirar e soltar para atirar | □ | X |
| Esquivar e capturar flechas | L1, R1, L2 ou R2 | LB, RB, LT ou RT |
| Golpe corpo a corpo e voltar | ○ | B |
| Poder | △ | Y |
| Trocar aba (Modificadores / Provas / Arquivos) | L1 / R1 | LB / RB |
| Reiniciar Prova | Create / Share | View |
| Iniciar e pausar | Options | Menu |

**Opções → Esquema do controle → Gatilhos** libera o polegar direito para a mira (`L2/LT` pula, `R2/RT` dispara, `L1/LB` esquiva, `R1/RB` poder). Em **Opções**, pressione **△ / Y** ou escolha **Testar controles** para verificar todos os botões, gatilhos, 8 setores da mira e vibração.

## Teclado no PC

| Ação | P1 teclado e mouse | P2 |
| --- | --- | --- |
| Andar | WASD | IJKL |
| Mirar | Mouse | IJKL |
| Pular | Espaço | Enter |
| Atirar | Q ou clique esquerdo | Ctrl direito |
| Esquivar | Shift esquerdo | Shift direito ou M |
| Golpe corpo a corpo | E ou clique direito | Alt direito |
| Poder | R | P |
| Reiniciar Prova | R | — |
| Pausar | Esc | Esc |

No PC, P1 começa em **Teclado e mouse**. Em **Opções → Teclado de P1**, **Clássico** mira com WASD e **Plataforma** pula com W e esquiva com Espaço. **F10** silencia o áudio e **F11** alterna a tela cheia. Em **Modificadores**, **Provas** e **Arquivos**, use `Q`/`E` para trocar abas e `1–4` para handicaps por jogador.

## Desenvolvimento

- Após compilar, use `tools/instalar-linux.sh` para registrar o jogo no menu do Linux e instalar a capa do Combo. Com `--dev`, também cria o atalho **The Last Arrow Editor** e o comando `the-last-arrow-dev` em `~/.local/bin`.
- Use `the-last-arrow-dev jogar` para rodar o código em edição, `tools/desenvolver.sh testar` para executar **100% da suíte automatizada** (controles, animações, simulação, 4 personagens, arsenal REA, arenas/gimmicks REA, bestiário/chefes REA, 89 variantes REA, 48 provas REA, modos/prêmios REA, campanha, áudio, reprise, protocolo LAN, sessão local, menu v1.0.0 e sessão Combo com controles), `animacoes` para regenerar poses e `compilar` para gerar o pacote Linux.
- Use `./jogar -- --demo --map=abyss --mode=warlord --seed=42` para assistir aos bots. Os mapas incluem `moss`, `totem`, `canopy`, `falls`, `roots`, `ice`, `forge`, `court`, `moon`, `vessel` e `abyss`; os modos incluem `versus`, `last`, `headhunter`, `team_deathmatch` e `warlord`.
- Consulte o [registro de análise com REA](docs/analise-rea.md), o [placar final de paridade REA TowerFall](docs/rea-towerfall/PLACAR-TOWERFALL.md), o [guia de Linux e Steam](docs/linux-steam.md) e a [origem dos personagens e recursos](docs/acervo.md).
