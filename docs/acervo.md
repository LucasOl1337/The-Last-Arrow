# Origem dos personagens e dos recursos

## Personagens

O jogo distribui quatro folhas de animação com 322 poses em [game/art/cast](../game/art/cast). A tabela [cast_atlas.gd](../game/render/cast_atlas.gd) define o recorte e a posição dos pés de cada pose. As cores de cada jogador entram como contorno durante a partida.

- **Mizu e Storm Dragon** usam os sprites de [Characters](../archive/unity/Assets/ProjectPVP/Characters) do projeto Unity. A passada de Mizu fornece a pose de salto. O fim da mira dos dois personagens dá a transição de volta após disparar. Corte do Eco e Descarga retomam os poderes dessas versões com tempos ajustados à simulação de 120 Hz.
- **Kaze e Akane** usam os modelos e clipes da [edição web](https://github.com/LucasOl1337/the-last-arrow-web/tree/11f933a1b7e981e4cccd9e5890f21e1cfd515f58/public/assets/models). O conversor amostra as animações de perfil, prepara a iluminação, reduz a paleta e desenha as silhuetas. A edição nativa acrescenta a Rajada de Kaze e o Selo de Fogo de Akane como poderes distintos. A esquiva continua disponível para todos.

O jogo e o exportador funcionam diretamente com as folhas versionadas. Para refazê-las, mantenha a edição web ao lado deste projeto na revisão indicada, instale as dependências dela com `npm ci` e, na raiz deste repositório, execute

```bash
node tools/cast.mjs ../the-last-arrow-web
godot --headless --path game --import
godot --headless --path game --script res://tests/cast.gd
```

## Som, marca e cenários

- O ícone vem de [brand/icon-512.png](../archive/unity/brand/icon-512.png). O logo, os retratos, as imagens de fundo e a textura de pedra vêm da [pasta de recursos web](https://github.com/LucasOl1337/the-last-arrow-web/tree/11f933a1b7e981e4cccd9e5890f21e1cfd515f58/public/assets).
- As cinco grades vêm de [level.ts](https://github.com/LucasOl1337/the-last-arrow-web/blob/11f933a1b7e981e4cccd9e5890f21e1cfd515f58/src/sim/level.ts). A edição Godot define posições iniciais, materiais e elementos de cenário em [maps.gd](../game/sim/maps.gd) e [landscape.gd](../game/render/landscape.gd). Templo e Cachoeira compartilham a pintura de fundo. A Cachoeira acrescenta cortinas de água, névoa, cristais e uma paleta azul-violeta. Desativar os efeitos de movimento congela a água.
- A música `IronDragon1.mp3` e os efeitos de Mizu e Storm vêm do [acervo de áudio](../archive/unity/Assets/ProjectPVP/Resources/ProjectPVP/Audio). Os demais sinais curtos são sintetizados pelo [mixer](../game/audio/mixer.gd).
- O pacote inclui [os avisos de licença](../packaging/licenses) do Godot e das fontes Barlow e Cinzel. Eles acompanham o executável. A origem em um repositório anterior documenta a procedência técnica. Antes do lançamento comercial, confira a autorização de distribuição dos arquivos de música, sons, ilustrações, modelos e animações.

## Projetos anteriores

O [acervo Unity](../archive/README.md) tem uma cópia dos arquivos originais, com branch e tag de retorno. O jogo web, as salas por convite e o serviço de produção continuam independentes. Os robôs deste pacote tomam decisões localmente. O broker experimental e os agentes por modelo de linguagem permanecem disponíveis junto da versão Unity.
