# Nadir · pacote de geração no Google Flow

Personagem novo e original do Modo Dev, pela mesma rota do Guts · NB3 (`tools/guts_nb3_gem_cast.py`): folhas 2K geradas no Google Flow, depois o bake para pixel art HD 2x. Nada aqui foi gerado ainda. Este arquivo é o que falta para gerar: conceito, referências, prompts, arquivos esperados e o comando de bake.

## Conceito

**Nadir, arqueira do eclipse.** O rosto fica na sombra da lua e o cabelo é a coroa de luz em volta dela.

- **Corpo e rosto:** mulher adulta, pele marrom escura, olhos dourados, uma pequena marca dourada em meia-lua abaixo do olho. Expressão calma e firme.
- **Cabelo:** branco prateado, penteado para trás em mechas pontudas, com uma trança longa que desce pelas costas e termina num anel dourado.
- **Roupa:** casaco longo índigo, aberto da cintura para baixo, com debrum dourado e forro escuro salpicado de estrelas. Capa curta sobre o ombro de trás com uma meia-lua prateada. Calça lavanda clara, botas escuras até o joelho com punho dourado, braçadeiras douradas, luvas escuras.
- **Cor de assinatura:** magenta. Cachecol magenta com uma ponta longa que voa para trás e faixa magenta na cintura com fivela dourada.
- **Arco:** recurvo violeta em forma de crescente, com amarras douradas e corda de luz lavanda. Aljava nas costas, na altura do quadril, com penas magenta.
- **Proporção:** a da Mizu, 111 px em pé no jogo, cerca de 4,5 cabeças.
- **O que ela não é:** não tem capuz (o Sol tem), não tem rabo de cavalo nem óculos (a Mizu tem), não usa armadura pesada nem espada (o Guts usa).

Paleta mestre do bake (33 cores) em `tools/nadir_cast.py`. Ela foi escolhida antes de existir imagem gerada, então deve ser ajustada contra a primeira âncora aprovada.

Kit e ultimate ainda não foram decididos com o Lucas. A folha `n_ult.png` é opcional e fica para depois dessa conversa.

## Referências para subir no Flow

- `tools/nadir_src/ref-estilo-elenco.png`: Mizu oficial, Sol e Guts · NB3 lado a lado. É a referência de estilo, proporção e nível de detalhe.
- `tools/nadir_src/ref-design-nadir.png`: rascunho desenhado por código, só como guia de figurino e de distribuição das cores. O desenho final deve ficar bem acima dele.
- Depois do passo 1, a âncora aprovada entra como referência em todas as folhas.

## Passo 1 · Âncora

Um quadro só, 16:9, 2K, fundo transparente. Se o modelo não entregar transparência, fundo verde puro `#00FF00`. Nunca magenta, porque magenta é a cor dela e o recorte comeria o cachecol.

```text
Full-body character design of an original fantasy archer for a 2D arena fighting game, single figure, three-quarter side view facing right, relaxed ready stance with feet apart.
She is an adult woman with dark brown skin, golden eyes and a small gold crescent mark under her eye. Silver-white hair swept back in pointed layers, with one long braid down her back ending in a gold ring.
She wears a long indigo coat open below the waist, with gold trim and a dark star-speckled lining, a short capelet over her rear shoulder with a silver crescent emblem, pale lavender trousers, dark knee-high boots with gold cuffs, gold bracers and dark gloves. A magenta scarf with one long tail streaming behind her, and a magenta sash with a gold buckle.
Her far hand holds a violet crescent-shaped recurve bow with gold wraps and a thin glowing lavender string, held low in front of her. A quiver with magenta fletching sits at her lower back.
Match the art style, body proportions, line weight and level of detail of the three characters in the style reference image: crisp 2D game sprite art, clean flat colours with three or four tones per material, hard-edged shading, bold dark outline, no gradients, no painterly texture, no blur, no glow haze.
Use the second reference only as a rough guide for the costume and colour layout; draw her far better than that sketch.
Transparent background. No text, no labels, no ground, no shadow on the ground, no frame.
```

**Portão:** a âncora passa pelo bake sozinha (`--allow-missing`) e vai ao Lucas ao lado da Mizu e do Sol no tamanho do jogo. As folhas só começam depois do sim dele.

## Passo 2 · Folhas por ação

Regras comuns, coladas no início de cada prompt de folha:

```text
Sprite sheet of the exact same character as the reference image: same face, hair, braid, coat, scarf, colours and bow in every pose. Three-quarter side view facing right.
The canvas is a grid of {ROWS} rows and {COLS} columns of equal cells, one full-body pose per cell, read left to right and top to bottom. Keep the character the same size in every cell, fully inside its cell, with clear empty space between neighbouring poses and nothing overlapping. In each row all feet rest on the same invisible baseline.
Same art style as the reference: crisp 2D game sprite art, flat colours with three or four tones per material, hard-edged shading, bold dark outline.
Transparent background. No text, no numbers, no grid lines, no ground, no ground shadows.
```

Depois vem a lista de poses da folha. A célula 1 de várias folhas é a pose em pé da âncora: ela trava a escala do corpo no bake e não entra no jogo.

| Arquivo | Grade | Células |
| --- | --- | --- |
| `n_idle.png` | 2×3 | Respiração em ciclo: 1 neutra; 2 inspira, peito sobe um pouco; 3 topo, ponta do cachecol sobe; 4 expira; 5 barra do casaco balança; 6 volta à neutra. Pés e cabeça no mesmo lugar nas seis. |
| `n_walk.png` | 2×3 | Corrida em ciclo: 1 contato com o pé de trás à frente; 2 afunda; 3 passagem; 4 contato com o outro pé; 5 afunda; 6 passagem. Arco baixo na mão da frente, cachecol e trança para trás. |
| `n_jump_fall.png` | 2×3 | 1 em pé (âncora); 2 impulso agachado; 3 subindo, pernas recolhidas; 4 ápice; 5 caindo, casaco abrindo para cima; 6 caindo mais rápido, braços abertos. |
| `n_crouch_wall.png` | 2×3 | 1 em pé (âncora); 2 agachada com um joelho no chão, arco baixo; 3 a mesma, respirando; 4 deslizando numa parede à direita dela, mão livre na parede, joelhos dobrados; 5 a mesma, um pouco mais baixa; 6 aterrissagem, agachada com a mão no chão. |
| `n_crouch_walk.png` | 2×3 | 1 em pé (âncora); 2 a 5 andando agachada em ciclo de quatro passos; 6 repete a 2. |
| `n_aim_shoot.png` | 2×4 | Linha 1, mira horizontal para a direita: 1 ergue o arco e encaixa uma flecha de luz; 2 meio puxada; 3 puxada inteira; 4 segura, corda mais brilhante. Linha 2, disparo: 5 solta, clarão no arco; 6 braço de trás segue para trás; 7 recupera; 8 volta à guarda. A mão do arco fica na mesma altura nas oito. |
| `n_ang_up.png` | 2×4 | Igual à anterior, mirando reto para cima. Opcional. |
| `n_ang_high.png` | 2×4 | Igual, mirando 45° para cima. Opcional. |
| `n_ang_low.png` | 2×4 | Igual, mirando 45° para baixo. Opcional. |
| `n_ang_down.png` | 2×4 | Igual, mirando reto para baixo, corpo um pouco inclinado. Opcional. |
| `n_dash.png` | 2×3 | 1 em pé (âncora); 2 arranque inclinada; 3 corpo baixo e esticado para a direita, casaco e cachecol em linha; 4 a mesma com o pé trocado; 5 freando; 6 repete a 3. |
| `n_dash_up.png` | 2×3 | 1 em pé (âncora); 2 a 5 impulso reto para cima, corpo esticado na vertical, braço do arco à frente; 6 repete a 3. |
| `n_dash_diag_up.png` | 2×3 | 1 em pé (âncora); 2 a 5 impulso em diagonal para cima e para a direita; 6 repete a 3. |
| `n_dash_diag_down.png` | 2×3 | 1 em pé (âncora); 2 a 5 mergulho em diagonal para baixo e para a direita; 6 repete a 3. |
| `n_dash_down.png` | 2×3 | 1 em pé (âncora); 2 a 5 mergulho reto para baixo, um joelho à frente, casaco abrindo para cima; 6 repete a 3. |
| `n_melee.png` | 2×3 | 1 em pé (âncora); 2 arma o golpe com o arco para trás; 3 corta para a frente com a ponta do arco, rastro violeta em crescente; 4 braço estendido no impacto; 5 recupera; 6 repete a 5. |
| `n_death.png` | 2×3 | 1 em pé (âncora); 2 recua com o golpe; 3 joelhos cedem, o arco escapa; 4 caindo de costas; 5 deitada no chão; 6 repete a 5. |
| `n_ult.png` | 2×4 | Opcional, depois de o kit ser decidido. |
| `portrait.png` | 16:9 | Retrato do peito para cima, olhando para a direita, com o eclipse atrás dela. Pode ter fundo. |

Onde salvar: `.local/nadir/raw/` na raiz do repositório (a pasta `.local/` já está fora do git), com exatamente esses nomes.

## Passo 3 · Bake

```bash
python3 tools/nadir_cast.py                  # todas as folhas obrigatórias
python3 tools/nadir_cast.py --allow-missing  # só as que existirem, para a âncora e os primeiros testes
python3 tools/nadir_cast.py --palette-from .local/nadir/raw/anchor.png  # paleta tirada da âncora aprovada
```

Saída: `game/dev/nadir/cast.png` (cores em cima, máscara de contorno branco embaixo), `game/dev/nadir/atlas.gd` e `game/dev/nadir/ui/nadir.png` (384×225), no mesmo contrato do Sol.

O script imprime a altura dos quadros parados (deve dar 111), o número de cores, se sobrou pixel meio transparente e o maior salto do centroide em `idle` e `walk` (limite de 9 px da regra anti-teleporte).

Testado com folhas de exemplo montadas a partir de quadros existentes, com fundo transparente e com fundo verde: recorte das células, escala travada em 111 px, 33 cores, alfa binário, contorno `#0d0a12` e pivô estável. Ainda não foi testado com uma folha real do Flow.

## Depois do bake

Ligar o `nadir` no Modo Dev (`game/dev/dev_mode.gd`, `game/render/cast.gd`, teste em `game/tests/modo_dev.gd`, `docs/modo-dev.md`) sem tocar em `Rules.ROSTER`. Som só pela skill `tla-criar-sfx`.
