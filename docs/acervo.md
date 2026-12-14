# Origem dos personagens e dos recursos

## Personagens

O jogo distribui cinco folhas de animação em pixel art em [game/art/cast_px](../game/art/cast_px), com 819 poses desenhadas no tamanho final da arena: cada pixel da folha ocupa um pixel da tela de 480x270. A tabela [atlas.gd](../game/art/cast_px/atlas.gd) define o recorte e a posição dos pés de cada pose. Cada folha guarda as cores na metade de cima e, na de baixo, a máscara do contorno de 1 pixel que recebe a cor de cada jogador durante a partida.

O [conversor](../tools/cast_px.py) gera essas folhas a partir das folhas de origem em [game/art/cast](../game/art/cast) e da tabela [cast_atlas.gd](../game/render/cast_atlas.gd). Ele reduz cada pose por área, com a altura de cada arqueiro em 72 pixels da arena, e escolhe as cores numa paleta curta por personagem, definida à mão no próprio script. Depois limpa pixels soltos e desenha o contorno escuro. O resultado é sempre o mesmo para as mesmas fontes. As folhas de origem servem só ao conversor e ficam fora do jogo exportado. O conversor usa Python 3 com numpy e Pillow. Para refazer só as folhas em pixel art, execute `python3 tools/cast_px.py`. A opção `--sheet DIR` grava folhas de conferência ampliadas 6 vezes, com a paleta no topo.

- **Mizu e Storm Dragon** usam os sprites de [Characters](../archive/unity/Assets/ProjectPVP/Characters) do projeto Unity. O [gerador de poses](../tools/cast_moves.mjs) acrescenta a antecipação, o salto e a queda de Mizu e a mira com recuo dos dois em diferentes alturas. Corte do Eco e Descarga retomam os poderes dessas versões com tempos ajustados à simulação de 120 Hz.
- **Kaze e Akane** usam os modelos e clipes da [edição web](https://github.com/LucasOl1337/the-last-arrow-web/tree/11f933a1b7e981e4cccd9e5890f21e1cfd515f58/public/assets/models). O [conversor de modelos](../tools/cast.mjs) amostra as animações de perfil, prepara a iluminação, reduz a paleta e desenha as silhuetas. A edição nativa acrescenta a Rajada de Kaze e o Selo de Fogo de Akane como poderes distintos. A esquiva continua disponível para todos.
- **Tsuki** tem 205 poses. O [esqueleto 2D](../tools/pixel_rig.mjs) e a [coreografia](../tools/tsuki.mjs) posicionam pés, tronco, mãos, arco, cabelo e faixa. A pose de ataque coincide com o instante em que o Fio Lunar alcança o adversário. O [registro de arte](../packaging/combo/arte.md) descreve a criação do retrato e da capa do Combo.

O jogo e o exportador funcionam diretamente com as folhas versionadas. Para refazê-las com o kit local, execute `the-last-arrow-dev animacoes`, que gera as folhas de origem e, em seguida, as de pixel art. O kit usa `.local/fontes-elenco` com os seis modelos GLB de Kaze e Akane em `public/assets/models`, Three.js 0.187.0 e sharp 0.35.5. O diretório fica fora do pacote exportado. Para usar as fontes de outro projeto, mantenha a edição web ao lado deste projeto na revisão indicada, instale as dependências dela com `npm ci` e, na raiz deste repositório, execute

```bash
node tools/cast.mjs ../the-last-arrow-web
python3 tools/cast_px.py
godot --headless --path game --import
godot --headless --path game --script res://tests/cast.gd
```

## Som, marca e cenários

O jogo é desenhado numa grade de 480x270 pixels, ampliada sem suavização por [pixel_screen.gd](../game/render/pixel_screen.gd). Os cinco fundos são pixel art gerada dos originais por [pixel_arenas.py](../tools/pixel_arenas.py), com paleta própria por mapa e pontilhado só nos degradês. Os JPGs originais ficam para os menus. As plataformas são blocos de 15x15 pixels montados uma vez por arena a partir de um atlas por material, conforme os vizinhos. Na Cachoeira Sagrada, a água é animada em pixels inteiros. As flechas são folhas de 64 direções desenhadas pixel a pixel em [effects.gd](../game/render/effects.gd).

- O ícone vem de [brand/icon-512.png](../archive/unity/brand/icon-512.png). O logo, os retratos dos quatro primeiros personagens, e as imagens de fundo vêm da [pasta de recursos web](https://github.com/LucasOl1337/the-last-arrow-web/tree/11f933a1b7e981e4cccd9e5890f21e1cfd515f58/public/assets).
- As cinco grades vêm de [level.ts](https://github.com/LucasOl1337/the-last-arrow-web/blob/11f933a1b7e981e4cccd9e5890f21e1cfd515f58/src/sim/level.ts). A edição Godot define posições iniciais, materiais e elementos de cenário em [maps.gd](../game/sim/maps.gd) e [landscape.gd](../game/render/landscape.gd). Templo e Cachoeira compartilham a pintura de fundo. A Cachoeira acrescenta quedas d'água em pixels, que caem dos terraços e do totem até o altar sem tocar nas plataformas, cristais e uma paleta azul-violeta. Nas Copas, as pontes e passarelas pintadas no fundo foram apagadas para só a madeira do primeiro plano parecer chão. Desativar os efeitos de movimento congela a água.
- A música `IronDragon1.mp3` e os efeitos de Mizu e Storm vêm do [acervo de áudio](../archive/unity/Assets/ProjectPVP/Resources/ProjectPVP/Audio). Os demais sinais curtos são sintetizados pelo [mixer](../game/audio/mixer.gd).
- O pacote inclui [os avisos de licença](../packaging/licenses) do Godot e das fontes de pixel [Ark Pixel](https://github.com/TakWolf/ark-pixel-font) (menus) e [Micro 5](https://github.com/scfried/soft-type-micro) (textos na arena), ambas OFL 1.1. Eles acompanham o executável. A origem em um repositório anterior documenta a procedência técnica. Antes do lançamento comercial, confira a autorização de distribuição dos arquivos de música, sons, ilustrações, modelos e animações.

## Projetos anteriores

O [acervo Unity](../archive/README.md) tem uma cópia dos arquivos originais, com branch e tag de retorno. O jogo web, as salas por convite e o serviço de produção continuam independentes. Os robôs deste pacote tomam decisões localmente. O broker experimental e os agentes por modelo de linguagem permanecem disponíveis junto da versão Unity.
