# The Last Arrow × TowerFall: 13 ajustes para testar em dupla

TowerFall deixa claro o instante em que o duelo vira. The Last Arrow já dá mais opções a quem ficou sem flechas. A prioridade é fazer os dois jogadores enxergarem e ouvirem por que um golpe valeu, sem tirar a vantagem de quem jogou melhor.

Fonte: vídeo narrado `video.mp4` · 13 pontos de comparação em 5 módulos.

## O que a partida mostra

![TowerFall · 05:51 — seis flechas sobre o branco; nenhuma sobre o azul.](prints/p12_0351s.jpg)
![The Last Arrow · partida anterior, 05:18 — Tsuki vence mesmo terminando sem flechas.](comparacao/tla_318.jpg)

**O que vale preservar.** Em TowerFall, basta olhar o rival para contar as flechas. No Templo do Totem, o painel informa nome, poder e munição, e o resultado dá a causa da vitória. A arqueira vencedora encerrou sem flechas porque venceu com a última: isso não prova uma virada sem munição. A vantagem do nosso sistema está nas alternativas de combate próximo e nos poderes de cada herói. Vale mostrar a falta de flechas perto do personagem sem duplicar todo o painel.

**O que prendeu os jogadores.** Entre “vai, joga pra valer” (02:59) e a provocação aos 03:22, a partida já mudou de rodada. Aos 03:39 o replay permite rever o desfecho. O placar marca 4 a 3 aos 04:45 e, doze segundos depois, cada jogador vê suas estatísticas. A graça é poder contestar a última jogada e tentar outra logo em seguida. Eu manteria o replay curto e opcional, sem tutorial interrompendo a revanche.

![TowerFall · 04:45 — um ponto separa os jogadores.](comparacao/duelo_285.jpg)
![TowerFall · 04:57 — eliminações e destaques individuais, não o placar de pontos.](comparacao/duelo_297.jpg)

**Onde o nosso visual ganha.** O Templo ocupa a tela larga, com profundidade e personagens maiores no campo de jogo. A fortaleza pintada já diferencia a pista central do restante. A referência ganha na separação imediata de superfícies em movimento; não há motivo para trocar a paisagem ou copiar a geometria. A rodada das montanhas e a seleção de Frostfang Keep são momentos diferentes.

![The Last Arrow · partida anterior, 06:18 — arco, marcador e cenário do Templo do Totem.](comparacao/tla_378.jpg)
![The Last Arrow · composição das camadas de ice_storm, sem personagens. Não é uma captura de partida.](comparacao/pista.png)

**Como validar.** Começar com P1 e P2, cinco pontos, mesma arena e controles trocados na revanche. Usar uma variação por vez. Salvar antes e depois da situação equivalente em The Last Arrow, com o comando e o replay; para som, gravar também a saída de áudio. Não usar a imagem de TowerFall como se fosse um defeito registrado no nosso jogo.

**Limites da comparação.** São duas sessões de 14/12, não um teste da mesma versão. A anterior precede a integração do gelo. O vídeo a 30 quadros por segundo não identifica o comando exato, o algoritmo de colisão ou a latência sonora. O diagnóstico técnico vem da leitura da árvore local sobre f53b859, com alterações em andamento, não de testes executados. As cinco decisões de design foram aprovadas; a implementação ainda precisa ser validada.

Base técnica: game/sim/{rules,motion,combat,maps}.gd · game/audio/mixer.gd · game/tests/sim_mechanics.gd. Fontes: sessões Combo de 19:34:24 (The Last Arrow) e 20:07:21 (TowerFall), de 14/12/2026. Os tempos dos itens indicam a fala; o lance pode ocorrer antes.

## Decisões aprovadas · 14/12/2026

- Conservar a vantagem de seis flechas contra zero, sem reposição automática no versus.
- Manter assistência curta e sutil, sem perseguição nem aumento da área de acerto.
- Usar uma hitbox estável por postura, sem incluir cabelo ou capa.
- Apoiar na parede enquanto o jogador a pressiona, sem agarrar quinas automaticamente.
- Criar uma arena experimental independente, preservando as sete arenas de gelo.

## Índice

- **Arte e animação**: #1 Definir melhor os heróis sem perder o cenário; #2 Mostrar o instante que decidiu a rodada
- **Movimento e colisão**: #3 Distinguir apoio na parede de queda livre; #4 Fazer o contato coincidir com o corpo visível; #13 Premiar o pulo e o dash no tempo certo
- **Som**: #5 Ouvir salto e disparo mesmo quando coincidem
- **Flechas e equilíbrio**: #6 Deixar a orientação da flecha legível; #7 Preservar a curva sutil sem fazer a mira jogar sozinha; #8 Mostrar e sonorizar o choque entre duas flechas; #12 Manter a vantagem sem deixar o rival sem saída
- **Arenas e gelo**: #9 Criar rotas alternativas que mudem o duelo; #10 Diferenciar gelo liso, neve e piso quebrável; #11 Sentir a derrapagem e recuperar o controle

## Arte e animação

### #1 Definir melhor os heróis sem perder o cenário

- Quando: 00:26–00:35
- Prioridade: média

> O gráfico é um pouco mais de bem definido, as animações talvez são um pouco mais fluídas.

**Problema:** O retrato distingue os competidores; em combate, contorno, arco e cor fazem esse trabalho em poucos pixels. As duas gravações são 4K: resolução de saída não explica sozinha a diferença percebida.

**O que mudar:** Manter a arte do Templo do Totem. Reforçar a mão, o arco e a separação entre rosto e fundo nos cinco heróis, em escala de jogo.

**Pronto quando:** Em fundo claro e escuro, os dois jogadores identificam o herói e o lado da mira sem marcador P1/P2. Sem tremor de contorno em movimento.

![#1 em 00:15](prints/p01_0015s.jpg)
![#1 em 00:36](prints/p01_0036s.jpg)

### #2 Mostrar o instante que decidiu a rodada

- Quando: 00:39–00:45
- Prioridade: média

> Dá pra ver essa fluidez dessa movimentação, dessa kill agora, por exemplo.

**Problema:** A luta já dá lugar à revisão do lance aos 00:39. O nosso placar informa a causa, mas a inscrição depois da jogada não substitui o contato visível.

**O que mudar:** Sincronizar a mudança de pose, o sinal curto no ponto de contato e a reação do derrotado. Deixar o replay pulável e não atrasar a rodada.

**Pronto quando:** Sem ler o placar, ambos conseguem apontar quem acertou quem e onde. O replay reproduz a mesma posição e o mesmo resultado, inclusive em empate.

![#2 em 00:36](prints/p02_0036s.jpg)
![#2 em 00:39](prints/p02_0039s.jpg)
![#2 em 03:39](prints/p02_0219s.jpg)


## Movimento e colisão

### #3 Distinguir apoio na parede de queda livre

- Quando: 00:48–00:54
- Prioridade: média

> O jeito que os bonecos grudam na parede é interessante também.

**Problema:** À direita, o azul fica junto à quina. Já temos descida limitada ao pressionar a parede e salto para fora; a seleção de animação aérea não distingue esse apoio da queda comum.

**O que mudar:** Apoiar na parede enquanto o jogador a pressiona, sem agarrar quinas automaticamente. Mostrar mão e pé apoiados durante a descida controlada. Soltar a pose ao sair do contato e permitir o salto para fora.

**Pronto quando:** Em ambas as paredes, pressionar reduz a queda, soltar libera o personagem e pular o afasta. Na quina não há flutuação nem pose de apoio no vazio. Passar junto à quina sem pressionar a parede não interrompe o movimento.

![#3 em 00:48](prints/p03_0048s.jpg)

### #4 Fazer o contato coincidir com o corpo visível

- Quando: 00:52–01:07
- Prioridade: alta

> Esse tipo de precisão por pixel também, em relação à hitbox do personagem.

**Problema:** A referência sugere precisão, mas a filmagem não revela a técnica. Nosso corpo usa 34 × 64 unidades em pé e 34 × 38 agachado, com margem de contato. O teste de mira da gravação anterior merece repetição na versão atual.

**O que mudar:** Usar uma hitbox estável por postura, sem incluir cabelo ou capa. Sobrepor corpo, origem do disparo e ponta simulada no diagnóstico. Corrigir o desenho antes de alterar a colisão.

**Pronto quando:** Repetir com os cinco heróis nos dois sentidos, em pé e agachado. Um disparo imediatamente fora da margem passa; dentro, acerta. Pés não mudam de altura ao agachar e a mira parte do arco. A animação da roupa não altera o resultado do mesmo tiro.

![#4 em 00:48](prints/p04_0048s.jpg)
![#4 em 01:03](prints/p04_0063s.jpg)

### #13 Premiar o pulo e o dash no tempo certo

- Quando: 06:12–06:17
- Prioridade: alta

> Esse tipo de jogada deveria ser possível, com a questão de precisão de pulos e dash no momento certo.

**Problema:** O lance vem antes da fala: os dois convergem no alto, há contato e queda à direita. O vídeo não registra os botões. Nosso salto com impulso já exige novo toque depois do dash horizontal.

**O que mudar:** Reproduzir uma disputa em altura com dois controles. Registrar o instante do salto, do dash, da captura e do contato, antes de mexer na janela de defesa.

**Pronto quando:** No limite da janela, repetir a mesma entrada um passo antes, dentro e depois. A captura só vale durante a defesa; o salto com impulso não se repete no ar. A repetição dá o mesmo vencedor.

![#13 em 06:09](prints/p13_0368s.jpg)
![#13 em 06:10](prints/p13_0369s.jpg)
![#13 em 06:10](prints/p13_0370s.jpg)


## Som

### #5 Ouvir salto e disparo mesmo quando coincidem

- Quando: 01:13–01:29
- Prioridade: alta

> O feedback sonoro das flechas, do pulo, enfim, é bem instantâneo, responsivo e ele não tem uma fila.

**Problema:** É uma percepção dos jogadores, não uma latência medida. Temos 20 vozes independentes da música, sem fila serial evidente. O rodízio pode cortar uma voz ativa mesmo com outra livre.

**O que mudar:** Medir comando, evento e início audível. Usar vozes livres primeiro e proteger captura, choque e eliminação quando todas estiverem ocupadas.

**Pronto quando:** Com música e dois controles, salto e disparo simultâneos começam no mesmo bloco de áudio elegível. Uma sequência rápida não acumula atraso nem corta o som decisivo. Comparar gravações antes e depois no mesmo aparelho.

![#5 em 01:21](prints/p05_0081s.jpg)
![#5 em 01:27](prints/p05_0087s.jpg)


## Flechas e equilíbrio

### #6 Deixar a orientação da flecha legível

- Quando: 01:29–01:33
- Prioridade: baixa

> A flecha fica mexendo também, ó.

**Problema:** Há flechas verticais e horizontais junto às plataformas. A fala pode se referir ao voo ou à reação ao cravar; uma foto não resolve a ambiguidade.

**O que mudar:** Em voo, alinhar o desenho à trajetória. Como opção visual, fazer só a cauda vibrar brevemente no impacto; nunca deslocar a ponta física.

**Pronto quando:** No replay lento, a ponta fica no primeiro contato com chão, teto ou parede, sem girar ao contrário. A coleta continua no local visível.

![#6 em 01:30](prints/p06_0090s.jpg)
![#6 em 01:48](prints/p06_0108s.jpg)

### #7 Preservar a curva sutil sem fazer a mira jogar sozinha

- Quando: 01:35–02:19
- Prioridade: média

> Ela faz uma pequena curva. […] Acabou de fazer outra curva a flecha.

**Problema:** O relato se repete aos 02:18. A sequência mostra a aproximação, não o algoritmo. A simulação do nosso jogo já limita a correção por distância, direção e visibilidade.

**O que mudar:** Manter assistência curta e sutil, sem perseguição nem aumento da área de acerto. Comparar a curva atual e uma variante mais fraca nos mesmos disparos; manter os limites de direção, alcance e visibilidade.

**Pronto quando:** Um quase acerto à frente pode desviar pouco; não há retorno, desvio para alvo atrás da parede ou perseguição depois de passar. Os dois lados recebem a mesma ajuda. Um disparo distante ou já ultrapassado não muda de direção para buscar o rival.

![#7 em 01:52](prints/p07_0112s.jpg)
![#7 em 01:53](prints/p07_0113s.jpg)
![#7 em 02:18](prints/p07_0138s.jpg)

### #8 Mostrar e sonorizar o choque entre duas flechas

- Quando: 01:59–02:10
- Prioridade: média

> A maneira que as flechas batem em si, faz o efeito sonoro instantâneo pra tudo.

**Problema:** As imagens situam o duelo, não isolam o som do choque. No nosso versus já há um evento de choque entre flechas comuns opostas, com queda para coleta.

**O que mudar:** Concentrar um único som e uma faísca curta no cruzamento. Separar esse sinal de acerto em pedra, captura por dash e eliminação.

**Pronto quando:** Dois disparos comuns de frente produzem um choque, nenhum abate e duas flechas recuperáveis. Em trajetórias paralelas não há choque falso. Repetir junto à borda da arena.

![#8 em 01:53](prints/p08_0113s.jpg)
![#8 em 02:03](prints/p08_0123s.jpg)

### #12 Manter a vantagem sem deixar o rival sem saída

- Quando: 05:51–06:00
- Prioridade: alta

> A outra pessoa coletou todas as flechas e faz quem tá sem flecha um escravo. Tem que refletir um pouco sobre isso, se isso é certo ou não.

**Problema:** Às 05:51, o branco exibe seis flechas e o azul nenhuma. No nosso jogo o limite é seis, mas há captura durante o dash, coleta, corpo a corpo e poderes. O risco é o rival se recusar a atirar.

**O que mudar:** Conservar a vantagem de seis flechas contra zero, sem reposição automática no versus. Mostrar a falta de munição junto ao personagem e manter coleta, captura por dash, corpo a corpo e poderes. Não mudar o modo de uma flecha.

**Pronto quando:** Com seis contra zero, testar o líder atacando e depois apenas fugindo. O outro deve saber como ameaçar sem depender de um disparo rival. Registrar tempo até a primeira reação viável e repetir trocando os lados. Esperar sem agir não cria munição.

![#12 em 05:51](prints/p12_0351s.jpg)
![#12 em 05:54](prints/p12_0354s.jpg)
![#12 em 05:57](prints/p12_0357s.jpg)


## Arenas e gelo

### #9 Criar rotas alternativas que mudem o duelo

- Quando: 03:56–04:08
- Prioridade: média

> Olha o layout desse mapa, por exemplo, que incrível, tipo a arquitetura dele. A gente quer ter esse tipo de coisa também no nosso jogo, nos mapas.

**Problema:** O espaço central e as passagens laterais mudam entre rodadas. A paisagem nevada desse duelo não é a pista de gelo selecionada aos 05:09.

**O que mudar:** Criar uma arena experimental independente, preservando as sete arenas de gelo. Oferecer uma travessia exposta, uma rota inferior coberta e saídas laterais em um desenho original.

**Pronto quando:** A partir de cada lado há duas rotas independentes para disputar o centro e uma saída se o rival dominar a altura. Jogar cinco pontos, inverter lados e comparar as escolhas. A arena é selecionável em separado, sem substituir nenhuma pintura ou rota original.

![#9 em 03:33](prints/p09_0213s.jpg)
![#9 em 04:00](prints/p09_0240s.jpg)
![#9 em 04:06](prints/p09_0246s.jpg)

### #10 Diferenciar gelo liso, neve e piso quebrável

- Quando: 05:08–05:48
- Prioridade: média

> A gente pode comparar a qualidade dos assets, da definição das imagens, o layout do mapa com o nosso próprio.

**Problema:** Em Frostfang Keep, a faixa clara contínua destoa da neve irregular e dos blocos. A nossa Fortaleza já tem pistas ciano e sete variações pintadas.

**O que mudar:** Preservar as pinturas. Conferir a faixa de brilho contra as células que realmente deslizam. Reservar rachaduras para piso frágil e textura fosca para pedra com neve.

**Pronto quando:** Nos sete mapas os jogadores conseguem apontar onde vão deslizar e onde o chão pode ceder antes de pisar, inclusive sem animação de fundo.

![#10 em 05:12](prints/p10_0312s.jpg)
![#10 em 05:42](prints/p10_0342s.jpg)
![#10 em 06:09](prints/p10_0369s.jpg)

### #11 Sentir a derrapagem e recuperar o controle

- Quando: 05:40–05:48
- Prioridade: alta

> O nosso gelo do jogo tem que deslizar também, tem que ter essa qualidade visual um pouquinho mais polida.

**Problema:** O azul atravessa a pista com rastro junto aos pés. Nosso gelo já acelera e freia de forma diferente da pedra. A questão é se o jogador sente isso no controle.

**O que mudar:** Comparar a frenagem atual nas duas superfícies e sincronizar um rastro breve com a derrapagem. Ajustar o atrito só depois do teste com dois controles.

**Pronto quando:** Entrando a 300 unidades por segundo, soltar a direção por 12 passos de simulação: na pedra a velocidade cai abaixo de 1; no gelo permanece acima de 150. Inverter e saltar continuam respondendo.

![#11 em 05:42](prints/p11_0342s.jpg)
![#11 em 05:45](prints/p11_0345s.jpg)
![#11 em 05:48](prints/p11_0348s.jpg)

