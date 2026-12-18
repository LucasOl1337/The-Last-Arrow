# The Last Arrow · Direção criativa e fila de testes

> “A base é TowerFall, mas a alma é League of Legends.” — Lucas

**Frente ativa: 1 · Impacto do combate.** Protótipo solicitado, ainda sem validação jogável. As frentes 2–8 são ideias guardadas, não tarefas liberadas. Só passar à próxima quando Lucas validar a atual. Seguir o [ADR 0002](adr/0002-modo-dev-isolado.md): comparar no [Modo Dev](modo-dev.md); promoção ao jogo oficial só com aprovação explícita de Lucas e Isa.

A base é um duelo de arena fácil de começar, preciso e rápido de repetir. A alma tem mais peso nas decisões criativas: reconhecer o estilo do arqueiro, ler uma ameaça, provocar uma resposta e virar uma luta com uma escolha bem executada. Quem perdeu deve entender o que aconteceu e enxergar uma alternativa para a revanche. A sombra da Mizu é a referência interna: o primeiro corte instala uma ameaça; o momento e a direção do segundo contam a jogada. Buscar linguagem própria de imagem e som.

**Próxima conversa com Lucas e Nonno:** [retomar a sessão de 17/12/2026 — cinco sentimentos e perguntas em aberto](sessoes/2026-12-17.md). Começar por uma lembrança de partida. Voltar a essa pauta após o teste de impacto e antes de escolher cada próxima frente: o que o jogador já sente e o que ainda falta?

## O que queremos trazer de League of Legends e Counter-Strike

Lucas apontou os dois como seus jogos favoritos. **League continua sendo a referência principal de identidade e expressão. Counter-Strike acrescenta a leitura do adversário de uma rodada para outra.** As ideias abaixo são hipóteses para os testes da fila, não novas frentes de execução.

### League · Quero ter um main, não só escolher o mais forte

- **Apego ao personagem (frentes 3 e 6).** Conseguir dizer “jogo de Mizu porque gosto de fazer o outro se comprometer primeiro”. Mostrar essa promessa na seleção e deixar o jogador descobri-la na arena. Dois bons jogadores de Mizu podem ser reconhecíveis: um usa o eco para pressionar; o outro guarda o segundo corte para punir a fuga.
- **Domínio com resposta (frentes 2 e 3).** Para cada poder, descrever o uso que o iniciante entende, a escolha que o veterano ainda está explorando e o sinal que permite ao rival responder. A sombra armada informa **de onde** vem o perigo. **Quando e em que direção** cortar continua sendo escolha de quem joga. Não antecipar tudo na interface nem esconder o que torna a defesa possível.
- **Prazer de criar a jogada junto (frentes 7 e 8).** Em uma sessão de Co-op, procurar o lance em que alguém diz “eu atraio, você finaliza”. Ver se os dois reconhecem a contribuição de quem criou a abertura, mesmo que só o outro acerte o tiro. Antes de pensar em sistemas de assistência, observar se essa parceria já acontece.

### Counter-Strike · Quero mais uma rodada contra essa pessoa

- **Confiança no fundamento (frentes 1 e 2).** Distinguir pelo som o disparo, a captura e o acerto. Em tela compartilhada, uma captura audível informa aos dois que a posse da flecha mudou. O rival não deve precisar desviar os olhos para o placar para entender a troca. Testar também sem áudio.
- **Conhecimento do mapa (frente 5).** Uma flecha cravada pode transformar uma plataforma em território disputado. Quem está sem munição quer chegar lá; quem guarda o ângulo pode prever a aproximação. Antes de acrescentar obstáculos, procurar uma segunda rota ou uma finta que permita quebrar essa previsão. Uma boa arena rende decisões diferentes no mesmo lugar.
- **Tensão e adaptação (frente 4).** O placar dá peso à rodada, e um hábito observado dá ao outro jogador uma hipótese para a próxima. Valorizar a virada com poucos recursos sem dar bônus a quem está perdendo. A economia que importa aqui já está na arena: cada flecha disparada pode virar munição do outro. Não pressupor loja, dinheiro entre rodadas, itens de poder ou ranqueada.

### Onde as referências se encontram · O duelo em três leituras

Exemplo imaginado para testar no sofá, não um lance observado na gravação. Repetir uma arena e manter os mesmos arqueiros por algumas rodadas:

1. Mizu deixa a sombra perto de uma flecha cravada. O rival corre para recuperá-la e cai no segundo corte.
2. Na próxima oportunidade, o rival finge que vai pegar a flecha, recua e faz Mizu gastar o corte cedo. Agora pode buscar munição.
3. Mizu reconhece a finta, segura o corte e usa o tempo ganho para recolher a flecha antes do rival. **Desta vez, a melhor jogada foi não apertar o botão.**

A regra não mudou. O que mudou foi o que cada um sabia sobre o outro. Esse é o tipo de história que queremos ouvir depois da partida. Perguntar separadamente a Lucas e Isa: **“O que você percebeu que o outro fazia? O que mudou por causa disso? O que tentaria na revanche?”** Anotar um lance concreto e a resposta dos dois. Se só o vencedor entendeu, revisar a leitura da ameaça; se ambos entenderam, mas o perdedor não tinha alternativa viável, investigar a possibilidade de resposta antes de acrescentar mais efeitos.

## 1 · Impacto do combate — em prototipagem

**Pergunta:** acertar uma única flecha já dá prazer? Se só a finalização especial estiver boa, ainda falta o principal. O objetivo é tornar o lance legível na TV sem interromper a próxima decisão.

**Lance de referência** — gravação narrada de Lucas, 17/12/2026, 03:20–03:23, Vale do Aqueduto. Placar 2×2. Storm Dragon captura a última flecha de Mizu; sem munição, ela se aproxima e vence no corpo a corpo, 3×2. Três informações precisam sobreviver aos efeitos: quem capturou, quem ficou sem flechas, quem virou a rodada. O contraste é o último ponto, por volta de 03:41: uma flecha do bot decide o duelo quando **a vítima** está sem flechas. Não é a mesma façanha.

| Momento | Direção de teste | Limite |
| --- | --- | --- |
| Flecha acerta | Ataque sonoro curto e nítido, distinto do disparo, seguido de partículas breves na direção do golpe. Usar o congelamento de impacto já existente. | O ponto de contato e os dois arqueiros continuam visíveis. Não duplicar pausas nem tocar o som de acerto num erro. |
| Captura perfeita | Assinatura sonora própria, de defesa, reconhecível sem ler o texto. | Não confundir captura com dano ou eliminação. |
| Golpe que encerra a rodada | Câmera lenta breve no desfecho e aproximação sutil em direção ao contato **depois** da decisão. Experimentar 2–4% de aproximação, não como valor obrigatório. | HUD estável, retorno completo, inclusive nas bordas. Nada de travar o duelo de quem continua vivo em 3–4 jogadores. |
| Vitória sem flechas | Acento visual e sonoro curto sobre a finalização. Caso principal: vencer diretamente no corpo a corpo com aljava vazia. | Verificar o vencedor. Disparar a última flecha e acertar não é vencer desarmado. Não premiar empates, suicídios nem mortes ambientais. |

Som e imagem apenas: sem mudar dano, munição, direção, colisão, cancelamentos, controles, ritmo competitivo ou regras. Sem efeitos novos fora do Modo Dev. Evitar excesso de partículas, tremor ou picos de volume. Não transformar toda eliminação em uma cena longa.

### Roteiro de validação com Lucas e Isa

Comparar A (atual) e B (protótipo) pelo controle, na mesma arena e à distância do sofá. Repetir em gelo claro e fundo escuro. Primeiro avaliar o tiro comum; depois o lance excepcional.

- [ ] Acertar uma flecha horizontal e uma diagonal; errar de propósito. A direção e o instante do acerto ficam claros? Repetir sem som.
- [ ] Deixar o rival capturar a flecha. De olhos na luta, dá para distinguir a captura pelo áudio? Conferir também volume baixo e mudo.
- [ ] Comparar vitória com a última flecha, vitória corpo a corpo sem munição e derrota com aljava vazia. Apenas a segunda recebe o destaque especial.
- [ ] Encerrar a rodada perto da borda. Conferir enquadramento, HUD, pausa, retomada, nova rodada, revanche e volta ao menu.
- [ ] Com três ou quatro jogadores, eliminar um enquanto os outros duelam. Eles mantêm a visão e o controle? Conferir também A desligado e modos oficiais.
- [ ] Jogar uma partida até cinco pontos. O oitavo abate ainda agrada ou já dá vontade de pular o efeito? O perdedor consegue explicar como teria escapado?

**Registro de decisão (18/12/2026):** no review em vídeo da v0.9.5, Lucas aprovou manter o Protótipo Impacto e pediu melhoria (nota técnica: no build testado em 18/12 o botão do menu não estava conectado ao controlador de câmera/FX/áudio na `main`, o que explicava a sensação sutil). O protótipo foi integrado de fato na `main` (Modo Dev isolado, alternável em *Testes rápidos* e pela tecla `[6]`) e aprimorado com áudio estéreo full-spectrum (`tla-criar-sfx`), anel de impacto direcional mais legível, zoom fatal 3,8% e câmera lenta 0,20×. Aguardando nova validação jogável A/B com Lucas e Isa antes de qualquer promoção ao jogo oficial.

## Fila preservada — uma frente por vez

### 2 · Legibilidade na TV

Comparar personagens visualmente 10–15% maiores sem alterar hitboxes, verificando se a silhueta ainda comunica a área vulnerável. Experimentar contornos adaptativos, contraste menor nas camadas distantes, flechas em voo mais visíveis e rastros discretos em alta velocidade. O cenário deve respirar quando o jogador para; durante a luta, é preciso achar o próprio arqueiro instantaneamente. Referências: Eclipse, Rosácea e Fortaleza de Gelo.

### 3 · Identidade e domínio dos arqueiros

Tomar o Corte do Eco da Mizu (01:34–01:40) como referência de mobilidade, sombra, finta e armadilha. Explorar eletricidade e controle de território com Storm Dragon; defesa, contra-ataque e força com Ferro Negro. Guardar como conceitos futuros a manipulação de trajetória, armadilhas e controle de plataformas, e teleporte até flechas cravadas. Para cada ideia, responder: o que o jogador habilidoso consegue fazer e como o rival pode ler e responder? Não criar elenco agora.

### 4 · Tensão da última flecha e narrativa da partida

- **Escassez:** na última flecha, testar brilho, som de tensão do arco e munição destacada. Distinguir o abate com a última flecha da vitória desarmada da frente 1. Sem munição, favorecer a leitura das flechas recuperáveis, da captura e da chance de virar no corpo a corpo. Sem bônus de dano ou velocidade.
- **Placar:** a partida do vídeo foi de 0×2 para 2×2, 3×2, 3×3 e 3×5. Experimentar música dinâmica, sequência de vitórias, ponto decisivo e apresentação especial no 4×4 de uma disputa até cinco. Explorar replay opcional do melhor lance a partir do recurso de rever o último e vitória com personagens animados além da tabela. Preservar as oito rodadas em cerca de um minuto como referência de ritmo, não meta rígida.

### 5 · Identidade mecânica das arenas

Partir do gelo liso e quebrável da Fortaleza. Hipóteses: luz e plataformas temporárias no Eclipse; correntes verticais e plataformas instáveis no Abismo; vitrais destrutíveis abrindo rotas na Rosácea; plataformas suspensas oscilantes no Porto das Lanternas; vegetação reativa e emboscadas nas Ruínas do Musgo. Dar sinais previsíveis, evitar mortes aleatórias e manter alternativas competitivas neutras.

### 6 · Seleção e apresentação

Aproximar o acabamento da seleção e das regras ao da abertura e do mapa-múndi. Testar arqueiros maiores e animados, demonstração automática de habilidade, som ou fala de escolha, apresentação breve dos adversários e personalização de cores e visuais. Não atrasar o caminho até jogar.

### 7 · Progressão

Avaliar desafios de domínio, visuais e cores desbloqueáveis. Dar motivos para voltar sem condicionar a força competitiva ao tempo jogado.

### 8 · Expansão

Só então avaliar novos personagens e modos. Cada adição deve criar uma decisão e uma resposta novas. Inspirações secundárias da conversa: situações inesperadas de Duck Game, presença dos lutadores de Super Smash Bros., atmosfera de Hollow Knight e prazer de dominar o movimento de Celeste. Nenhuma substitui a direção definida por Lucas.
