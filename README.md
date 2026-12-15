# The Last Arrow

<p align="center"><img src="game/art/ui/logo.png" width="470" alt="The Last Arrow"></p>

**0.9.2 • Linux x86-64 • Godot 4.7.2**

Quatro arqueiros, até quatro participantes por arena e poucas flechas. Cada disparo que erra vira uma oportunidade para alguém. Pegue a flecha cravada, capture uma em voo com a esquiva, ou use o poder do seu personagem para virar o duelo.

![Mizu e Storm Dragon usam seus poderes em uma partida com quatro arqueiros no Templo do Totem](docs/partida.png)

## Jogar no Linux

Com o pacote descompactado, abra `TheLastArrow.x86_64`. Deixe o executável, o arquivo `TheLastArrow.pck` e a pasta `licenses` juntos. O jogo roda sem navegador, servidor externo ou editor.

No repositório, use `./jogar`. Ele prefere o pacote em `build/linux`. Se o pacote ainda não existir, abre o projeto com Godot 4.7.2. Para testar os arquivos que acabou de editar, use `godot --path game`.

1. Pressione **✕** no PlayStation, **A** no Xbox ou **Enter** no teclado duas vezes para entrar em uma partida contra um bot.
2. Em **Montar partida**, altere as linhas com as setas. Escolha até quatro participantes, incluindo os bots. Com zero jogadores humanos, você pode assistir à partida.
3. Pressione **F5**, **Options** ou **Menu** para começar. No resultado, escolha **Rever último lance** ou **Revanche**.

Duas pessoas podem dividir o teclado. Para três ou quatro pessoas, conecte controles adicionais. A tela de partida indica quem usa cada dispositivo.

Para jogar em dois PCs, entre em **Duelo em rede**. O anfitrião cria a sala, escolhe os dois personagens e inicia. O outro jogador confere o IP e escolhe **Entrar na sala**. Para trocar o endereço, selecione o campo e use o teclado numérico na tela. O jogo aceita redes locais ou privadas, pela porta UDP 27947. Use a versão 0.9.2 nos dois computadores. A 0.4.0 usava outro formato de comandos.

## Campanha · As Cinco Fendas

No título escolha **Campanha**, ajuste a dificuldade, o número de pessoas (1–4) e os arqueiros. **F5 / Options / Menu** inicia. É uma campanha local, sem bots nem fogo amigo. A rede continua exclusiva dos duelos. Na seleção local, **R1 / RB** vai para o seu próprio cartão. Mesmo que o foco esteja em outro humano, o direcional do seu controle só troca o seu arqueiro.

Cada fase tem três ondas. Elimine os inimigos antes de o relógio zerar. Atravessando a Ponte da Fenda, os Portões Gêmeos, a Escada das Copas e o Véu das Águas, você chega à Coroa de Geada. A rainha muda de ataque duas vezes. Use esquiva ou golpe para dispersar tiros inimigos e aproveite quando a criatura que investe bate na pedra e fica atordoada.

- **Leia o ataque:** a linha pontilhada acompanha o alvo; quando fica contínua, a direção está travada. Passe para o lado e ataque durante a recuperação.
- **Normal:** a equipe recebe duas vidas extras mais uma por pessoa no início de cada fase. Sem reservas, os caídos aguardam a equipe vencer a onda.
- **Hardcore:** sem vidas extras, com ataques mais agressivos e menos tempo. Um aliado ainda pode resgatar o restante da equipe ao limpar a onda. O jogo salva as fases liberadas separadamente por dificuldade em `user://fendas.cfg`.
- **Terreno:** pule por baixo das passarelas turquesa e pouse por cima. Use bombas ou a flecha perfurante para abrir caminho nos blocos âmbar. O estrago dura até o fim da fase.
- **Baús:** aproxime-se para abrir e recolha o item que saltar. O escudo absorve um golpe. A flecha elétrica atravessa paredes, a bomba explode e a perfurante abre blocos frágeis até encontrar pedra. A flecha especial coletada é a próxima a sair.

## Regras

| Modo | Como vencer |
| --- | --- |
| Versus | Comece com três flechas. O último sobrevivente marca um ponto. Vence quem chegar a 3, 5 ou 7. |
| Última Flecha | Mesma disputa com uma flecha por participante e sem baús. |
| Caçada | Some abates durante dois minutos. Os arqueiros voltam após a eliminação. |

A mira tem oito direções, como no controle. Em voo, a flecha curva de leve na direção do rival mais próximo à frente, se não houver parede no caminho.

No Versus e na Última Flecha, uma cortina mortal surge nas laterais nos últimos 30 segundos e fecha no centro quando o tempo acaba. Encostar nela elimina na hora. Se ninguém vencer antes, a rodada empata.

A arena continua pela borda oposta. Segure o pulo para subir mais, salte na parede ou aproveite o impulso logo após a esquiva. Você pode aparar uma flecha com o golpe corpo a corpo e eliminar um rival ao cair sobre ele. A joia dourada no placar indica que o poder está pronto.

| Arqueiro | Poder | Efeito |
| --- | --- | --- |
| Mizu | Corte do Eco | Avança e deixa uma sombra que repete o corte. |
| Storm Dragon | Descarga | Libera eletricidade em volta do corpo. |
| Kazan | Salto da Fênix | Dispara em chamas em 8 direções, explode brasas na partida e chegada, incendeia flechas hostis e quebra blocos frágeis. |
| Nyx | Fenda Astral | Teleporta na direção da mira atravessando flechas e paredes finas, deixando um vórtice lunar que desacelera/estilhaça flechas e fere rivais na chegada. |

Com quatro arqueiros distintos, cada participante pode escolher um herói diferente ou repetir qualquer arqueiro; cada um mantém a cor do seu jogador.

No jogo local, a Ponte da Fenda também está disponível para disputas. As arenas de duelo em rede são Ruínas do Musgo, Templo do Totem, Copas Altas, Cachoeira Sagrada, Raízes Antigas e Fortaleza de Gelo.

A Fortaleza de Gelo tem sete cenários: Salão congelado, Caverna de geleira, Capela sem telhado, Topo da muralha, Mina de cristais, Vale do aqueduto e Aqueduto na nevasca. A primeira rodada sorteia um deles, e cada rodada seguinte troca para um cenário diferente do anterior. No gelo liso o arqueiro demora a ganhar velocidade e escorrega ao frear ou virar. O gelo rachado quebra pouco depois de alguém pisar nele e derruba as flechas cravadas. Na rodada seguinte ele volta inteiro.

## Controle e Combo

No **Combo**, escolha **The Last Arrow**. A partida abre em tela cheia e usa só os controles. No título, confirme com o controle de P1. Em **Montar partida**, **R1 / RB** leva ao personagem do seu controle. Use esquerda e direita para alternar entre **Mizu**, **Storm Dragon**, **Kazan** e **Nyx**. Comece com **Options / Menu**.

| Ação | PlayStation | Xbox |
| --- | --- | --- |
| Mover e mirar em oito direções | Direcional ou analógico esquerdo | Direcional ou analógico esquerdo |
| Mirar independentemente do movimento | Analógico direito | Analógico direito |
| Pular e confirmar | ✕ | A |
| Segurar para mirar e soltar para atirar | □ | X |
| Esquivar e capturar flechas | L1, R1, L2 ou R2 | LB, RB, LT ou RT |
| Golpe corpo a corpo e voltar | ○ | B |
| Poder | △ | Y |
| Iniciar e pausar | Options | Menu |

No chão, segure o disparo para firmar os pés e escolher uma das oito direções. Para correr enquanto mira, use o analógico direito. Pule logo depois de uma esquiva horizontal para ganhar impulso. A mira mantém a direção quando você solta o direcional e o tiro juntos.

**Opções → Esquema do controle → Gatilhos** libera o polegar direito para a mira. L2 / LT pula, R2 / RT dispara, L1 / LB esquiva e R1 / RB ativa o poder. Os quatro botões frontais continuam funcionando. Se o sistema apresentar um controle como outro modelo, ajuste **Ícones do controle**. Em automático, a ajuda acompanha o controle em uso e o placar indica o botão de poder de cada jogador. A vibração pode ser desligada em **Opções**.

### Testar os controles

Ligue os controles antes de abrir o jogo pelo Combo. Em **Opções**, pressione **△ / Y** ou escolha **Testar controles**. Se um controle conectado depois não aparecer, feche o jogo pelo menu e abra de novo pelo Combo.

1. Incline um analógico ou aperte um botão para escolher o controle. A tela mostra os botões, a pressão dos gatilhos e a direção usada pela Mizu. Na pausa, as abas seguem a ordem dos jogadores.
2. Gire o analógico direito até acender as oito direções. Mantenha o esquerdo para a esquerda, mire para a direita e solte o tiro junto com o analógico direito. A flecha deve sair para a direita. Os indicadores de cada controle são independentes.
3. Pressione **Create / Share** ou **View** para sentir um pulso curto, se a vibração estiver ligada em Opções e o dispositivo oferecer suporte. Confira no próprio controle se ele vibrou.
4. Volte com **Options / Menu**. No PC também funciona **Esc**. A prévia não gasta flechas, não troca o personagem e não altera a partida local. Em rede, a partida continua enquanto o menu está aberto.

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
| Pausar | Esc | Esc |

No PC, P1 começa em **Teclado e mouse**. Segure Q ou o clique esquerdo para armar o arco, aponte com o mouse e solte para atirar. A mira trava na mais próxima das oito direções. Em **Opções → Teclado de P1**, **Clássico** mira com WASD e **Plataforma** pula com W e esquiva com Espaço, mantendo a mira no mouse. Em Plataforma, W pula e Espaço esquiva. **F10** silencia o áudio e **F11** alterna a tela cheia. Na rede, o jogo continua com o menu aberto. Na reprise, **Espaço** ou o botão de confirmar pausa. Use **Esc** ou o botão de voltar para retornar ao resultado.

## Desenvolvimento

- Após compilar, use `tools/instalar-linux.sh` para registrar o jogo no menu do Linux e instalar a capa do Combo. Com `--dev`, também cria o atalho **The Last Arrow Editor** e o comando `the-last-arrow-dev` em `~/.local/bin`. Mantenha o projeto no mesmo caminho.
- Use `the-last-arrow-dev jogar` para rodar o código em edição, `testar` para conferir o projeto, `animacoes` para regenerar as poses com as [fontes do elenco](docs/acervo.md) e `compilar` para atualizar a versão acessada pelo atalho.
- Abra o visualizador com `the-last-arrow-dev poses` ou `tools/desenvolver.sh poses`. L1 / R1 ou LB / RB trocam o arqueiro. Use esquerda e direita para mudar a ação, cima e baixo ou o analógico direito para mirar. O losango marca o quadro de impacto do poder. No teclado, Q e E trocam o arqueiro, as setas escolhem ação e direção, Espaço pausa, vírgula e ponto percorrem os quadros e S altera a velocidade.
- Abra [game/project.godot](game/project.godot) no editor. A simulação em [game/sim](game/sim) roda a 120 passos por segundo. Renderização, áudio, menus e entrada ficam em módulos separados.
- Use `./jogar -- --demo --map=totem --mode=last --seed=42` para assistir aos bots. Os mapas possíveis são `moss`, `totem`, `canopy`, `falls` e `roots`. As regras são `versus`, `last` e `headhunter`.
- Execute `tools/build-linux.sh` para gerar o executável e o arquivo compactado. O [guia de Linux e Steam](docs/linux-steam.md) cobre requisitos, testes e preparação para SteamPipe.
- Depois de exportar, `tools/steam-page.sh` prepara um ZIP com a descrição em português e cinco capturas de partida em 1080p. O [guia de gravação](docs/linux-steam.md#página-da-loja) também mostra como gravar uma partida com som e reprise.
- O [laboratório de agentes](docs/laboratorio.md) aceita comandos do antigo `PlayerInputFrame` em uma simulação local, independente do jogo aberto. Teste com `python3 -B tools/lab.py`.
- Consulte o [registro de análise com REA](docs/analise-rea.md) e a [origem dos personagens e dos recursos](docs/acervo.md).

O [acervo](archive/) conserva o projeto Unity, o laboratório de agentes e o ponto de retorno no Git. A edição web com salas por convite continua em seu próprio repositório. A versão nativa tem bots locais e duelo por IP. O serviço online web, os agentes externos da Unity e os convites Steamworks ficam fora deste pacote.
