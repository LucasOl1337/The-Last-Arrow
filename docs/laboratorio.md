# Laboratório de agentes

O simulador local usa o mesmo [núcleo de combate](../game/sim/arena.gd) que roda na partida. Ele avança quando o programa de teste pede. Se o agente demorar a responder, só a simulação de teste espera. Nenhum programa se conecta ao jogo que estiver aberto.

## Primeira partida

Com Godot 4.7.2 e Python 3 instalados, rode na raiz

```bash
python3 -B tools/lab.py
python3 -B tools/lab.py --package
python3 -B tools/test-lab.py
```

O primeiro comando põe um agente Python contra um bot do jogo. O segundo usa os scripts do PCK criado por `tools/build-linux.sh`. Compare o placar, a contagem de eventos e a duração em passos. O terceiro verifica duas entradas independentes, comandos inválidos, repetição e a diferença entre apertar e segurar um botão.

## Usar um agente próprio

```python
from tools.lab import Arena, play

with Arena() as arena:
    state = arena.start(agents=2, bots=0, seed=71, map="totem", target=3)
    for _ in range(6000):
        commands = [play(state, 0), play(state, 1)]
        state, events = arena.step(commands, ticks=8)
        if state["phase"] == "matchover":
            print(state["winner"], [f["score"] for f in state["fighters"]])
            break
```

Substitua `play` pelas políticas que quiser testar. Os primeiros `agents` lugares são externos e os `bots` seguintes usam a IA interna. Escolha de dois a quatro participantes ao todo. Um lugar externo sem comando fica em repouso. Cada chamada de `step` avança entre 1 e 120 passos, com 120 passos por segundo. Os identificadores começam em zero.

Os campos de entrada seguem o [PlayerInputFrame original](../archive/unity/Assets/ProjectPVP/Scripts/Runtime/Input/PlayerInputFrame.cs).

| Entrada | Significado |
| --- | --- |
| `axis` ou `left` e `right` | Deslocamento horizontal de −1 a 1 |
| `up` e `down` | Direção vertical e agachamento |
| `aim` | Objeto com `x` e `y` de −1 a 1. Como na Unity, o Y positivo aponta para cima. |
| `jumpPressed` e `jumpHeld` | Começar o salto e manter a altura |
| `shootPressed` e `shootHeld` | Apertar ou manter o botão do disparo |
| `dashPrimaryPressed` e `dashSecondaryPressed` | Duas opções de botão para a esquiva |
| `meleePressed` e `ultimatePressed` | Golpe e poder |

O simulador usa campos `Pressed` apenas no primeiro passo de uma chamada. Os campos `Held` e os eixos continuam ativos pelos demais passos. As respostas expõem a arena em coordenadas do Godot, com a origem no canto superior esquerdo, Y positivo para baixo, vetores `[x, y]` e retângulos `[x, y, largura, altura]`. Eventos recebem o passo em `tick`. O protocolo local tem versão 1 e troca JSON por entrada e saída padrão.

O adaptador mantém as ações do contrato de entrada da Unity. O broker HTTP, os perfis de modelos e o painel de observação antigos continuam em [archive/unity](../archive/unity). O laboratório não abre uma porta, usa credenciais ou chama um modelo. Ele é uma ferramenta do repositório e fica fora do pacote para jogadores.
