# The Last Arrow

<p align="center"><img src="game/art/ui/logo.png" width="470" alt="The Last Arrow"></p>

**0.4.0 • Linux x86-64 • Godot 4.7.2**

Uma arena, quatro arqueiros e poucas flechas. Cada disparo que erra vira uma oportunidade para alguém. Pegue a flecha cravada, capture uma em voo com a esquiva, ou use o poder do seu personagem para virar o duelo.

![Mizu e Storm Dragon usam seus poderes em uma partida com quatro arqueiros no Templo do Totem](docs/partida.png)

## Jogar no Linux

Com o pacote descompactado, abra `TheLastArrow.x86_64`. Deixe o executável, o arquivo `TheLastArrow.pck` e a pasta `licenses` juntos. O jogo roda sem navegador, servidor externo ou editor.

No repositório, use `./jogar`. Ele prefere o pacote em `build/linux`. Se o pacote ainda não existir, abre o projeto com Godot 4.7.2. Para testar os arquivos que acabou de editar, use `godot --path game`.

1. Pressione **Enter** duas vezes para entrar em uma partida contra um bot.
2. Em **Montar partida**, altere as linhas com as setas. Escolha até quatro participantes, incluindo os bots. Com zero jogadores humanos, você pode assistir à partida.
3. Pressione **F5** ou **Start** para começar. No resultado, escolha **Rever último lance** ou **Revanche**.

Duas pessoas podem dividir o teclado. Para três ou quatro pessoas, conecte controles adicionais. A tela de partida indica quem usa cada dispositivo. Para jogar em dois computadores, entre em **Duelo em rede**. Um jogador cria a sala e o outro digita o IPv4 mostrado pelo anfitrião. O anfitrião escolhe os dois personagens. A conexão usa UDP 27947 em rede local.

## Regras

| Modo | Como vencer |
| --- | --- |
| Versus | Comece com três flechas. O último sobrevivente marca um ponto. Vence quem chegar a 3, 5 ou 7. |
| Última Flecha | Mesma disputa com uma flecha por participante e sem baús. |
| Caçada | Some abates durante dois minutos. Os arqueiros voltam após a eliminação. |

A arena continua pela borda oposta. Segure o pulo para subir mais, salte na parede ou aproveite o impulso logo após a esquiva. Você pode aparar uma flecha com o golpe corpo a corpo e eliminar um rival ao cair sobre ele. A joia dourada no placar indica que o poder está pronto.

| Arqueiro | Poder | Efeito |
| --- | --- | --- |
| Mizu | Corte do Eco | Avança e deixa uma sombra que repete o corte. |
| Storm Dragon | Descarga | Libera eletricidade em volta do corpo. |
| Kaze | Rajada | Atinge rivais e devolve flechas em um cone à frente. |
| Akane | Selo de Fogo | Marca um ponto na direção da mira e o detona com atraso. |

As cinco arenas são Ruínas do Musgo, Templo do Totem, Copas Altas, Cachoeira Sagrada e Raízes Antigas.

## Comandos padrão

| Ação | P1 | P2 no teclado | Controle |
| --- | --- | --- | --- |
| Andar e mirar | WASD e mouse | IJKL | Direcional ou analógico esquerdo. O direito mira. |
| Pular | Espaço | Enter | A |
| Segurar para mirar e soltar para disparar | Clique esquerdo ou Q | Ctrl direito | X |
| Esquivar | Shift esquerdo | Shift direito ou M | LB, RB, LT ou RT |
| Golpe corpo a corpo | Clique direito ou E | Alt direito | B |
| Poder | R | P | Y |
| Pausar | Esc | Esc | Start |

Em **Opções**, P1 também pode escolher o modo clássico pelo teclado ou o modo plataforma, com W para pular e Espaço para esquivar. **C** ou **Select** alterna a câmera entre ampla e próxima no modo individual ou por rede. A aproximação de 28% preserva a mira do mouse. **F10** silencia o áudio e **F11** alterna a tela cheia. Na rede, abrir o menu libera seus comandos e a partida continua. Na reprise, **Espaço** ou **A** pausa e **Esc** ou **B** volta ao resultado.

## Desenvolvimento

- Abra [game/project.godot](game/project.godot) no editor. A simulação em [game/sim](game/sim) roda a 120 passos por segundo. Renderização, áudio, menus e entrada ficam em módulos separados.
- Use `./jogar -- --demo --map=totem --mode=last --seed=42` para assistir aos bots. Os mapas possíveis são `moss`, `totem`, `canopy`, `falls` e `roots`. As regras são `versus`, `last` e `headhunter`.
- Execute `tools/build-linux.sh` para gerar o executável e o arquivo compactado. O [guia de Linux e Steam](docs/linux-steam.md) cobre requisitos, testes e preparação para SteamPipe.
- Depois de exportar, `tools/steam-page.sh` prepara um ZIP com a descrição em português e cinco capturas de partida em 1080p. O [guia de gravação](docs/linux-steam.md#página-da-loja) também mostra como gravar uma partida com som e reprise.
- O [laboratório de agentes](docs/laboratorio.md) aceita comandos do antigo `PlayerInputFrame` em uma simulação local, independente do jogo aberto. Teste com `python3 -B tools/lab.py`.
- Consulte o [registro de análise com REA](docs/analise-rea.md) e a [origem dos personagens e dos recursos](docs/acervo.md).

O [acervo](archive/) conserva o projeto Unity, o laboratório de agentes e o ponto de retorno no Git. A edição web com salas por convite continua em seu próprio repositório. A versão nativa tem bots locais e duelo por IP. O serviço online web, os agentes externos da Unity e os convites Steamworks ficam fora deste pacote.
