# Linux e Steam

## Exportação

O jogo usa o renderizador de compatibilidade do Godot e um PCK separado. O preset [Linux](../game/export_presets.cfg) exporta as cenas e recursos de `game/`, excluindo os testes. O arquivo executável usa o modelo oficial Linux x86-64. Veja a [documentação de exportação para Linux do Godot](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_linux.html).

Para compilar localmente, instale Godot **4.7.2 stable**, Python 3, Bash, GNU coreutils, GNU tar, gzip, curl e unzip. Use `GODOT=/caminho/do/godot` quando necessário. O script procura o modelo de exportação no diretório padrão do editor e depois no cache do usuário. Se precisar baixar os [modelos oficiais](https://github.com/godotengine/godot-builds/releases/tag/4.7.2-stable), a primeira transferência é de aproximadamente 1,28 GB. Os hashes do arquivo e do executável estão no script.

```bash
tools/build-linux.sh
./jogar
(cd build && sha256sum -c TheLastArrow-0.7.1-linux-x86_64.tar.gz.sha256)
```

O diretório `build/linux/` é a raiz do depot. O arquivo `build/TheLastArrow-0.7.1-linux-x86_64.tar.gz` serve para distribuição manual. A exportação executa uma partida sem janela e testa o fluxo do Combo com eventos simulados de PlayStation e Xbox no PCK. Se a partida, a reprise ou os controles falharem, a instalação local mantém a versão anterior.

As preferências ficam em `user://preferencias.cfg`. No Linux, o caminho padrão é `~/.local/share/The Last Arrow/preferencias.cfg`.

Em PCs que costumam jogar juntos, o arquivo opcional `user://duelo.cfg` aceita o endereço do outro PC. Use uma seção `[rede]` e, na linha seguinte, `par="192.168.1.20"` com o IPv4 local ou da rede virtual correspondente. O campo é editável antes de entrar na sala. O jogo não se conecta sozinho e não inclui o endereço no pacote. Remova o arquivo para voltar a começar com o campo vazio.

## Verificações locais

Em um clone novo, rode `godot --headless --path game --import` uma vez. Escolha a verificação correspondente à área que mudou.

| Área | Comando na raiz do projeto |
| --- | --- |
| Fluxo de jogo, controles mistos, foco, preferências e revanche | `tools/test-session.sh` |
| Música e efeitos no mixer virtual | `godot --headless --path game --script res://tests/audio.gd` |
| Colisões, movimentos e poderes | `godot --headless --path game --script res://tests/sim_mechanics.gd` |
| Partidas de bots nas cinco arenas | `godot --headless --path game --script res://tests/sim_matches.gd` |
| Pontuação em posições alternadas | `godot --headless --path game --script res://tests/sim_balance.gd` |
| Poses e animações dos cinco arqueiros | `godot --headless --path game --script res://tests/cast.gd` |
| Teclado, mouse e controles simulados | `godot --headless --path game --script res://tests/controls.gd` |
| Enquadramento e mira com zoom | `godot --headless --path game --script res://tests/framing.gd` |
| Interpolação e janela de reprise | `godot --headless --path game --script res://tests/replay.gd` |
| Mensagens e sincronização da rede | `godot --headless --path game --script res://tests/net_protocol.gd` |
| Sala, comandos e desconexão em loopback | `godot --headless --path game --script res://tests/net_duel.gd` |
| Duas cenas no pacote exportado | `godot --headless --main-pack build/linux/TheLastArrow.pck --script "$PWD/game/tests/net_scene.gd"` |
| Dois processos e dois IPs privados no Linux | `tools/test-network.sh` |
| Executável final sem janela | `./jogar --headless -- --smoke` |

O anfitrião calcula a partida. O convidado envia comandos e recebe estados 30 vezes por segundo. O cliente interpola as posições. Para uma prova com duas janelas no mesmo PC, inicie cada uma com `./jogar -- --loopback`. Crie a sala na primeira e entre com `127.0.0.1` na segunda. O anfitrião se limita à interface local nesse modo. A sala normal é para redes locais de confiança. Evite expor a porta à internet.

O teste `tools/test-network.sh` carrega o mesmo `TheLastArrow.pck` em dois processos Godot com redes temporárias isoladas. O Linux precisa permitir espaços de nomes de usuário e de rede sem privilégios, interfaces `veth` e `netem`. Instale `util-linux` e `iproute2`. O teste acrescenta 12 ms em cada direção. O convidado move o segundo arqueiro e dispara pela borda da arena usando eventos de teclado. As duas cenas precisam registrar o ponto e ter uma reprise. A saída do convidado precisa levar o anfitrião de volta à tela de rede. As interfaces desaparecem ao final.

## Teste em runtime Steam

Passe o diretório do runtime instalado pela Steam. O script confere o SHA-256, descompacta o jogo em um caminho com espaços, compara o conteúdo com o depot e executa a partida de verificação dentro do ambiente da Valve.

```bash
tools/test-runtime.sh "$STEAM_COMMON/SteamLinuxRuntime_sniper"
tools/test-runtime.sh "$STEAM_COMMON/SteamLinuxRuntime_4"
```

Defina `STEAM_COMMON` como a pasta `steamapps/common` da biblioteca que contém os runtimes. Em instalações com uma biblioteca personalizada, use o caminho real. A aprovação no teste sem janela verifica a inicialização, a simulação e a leitura do pacote. Para fechar a validação, teste também o depot instalado pelo cliente Steam em hardware de destino, com áudio, tela cheia, controles físicos, retomada de foco e duas máquinas na rede. Inclua o Steam Deck se houver intenção de anunciar suporte ao aparelho.

## Página da loja

O [texto em português](../packaging/steam/loja-pt-BR.md) é um rascunho para os campos de [descrição curta e Sobre o jogo](https://partner.steamgames.com/doc/store/page/description). Na seleção de imagens, use pelo menos cinco capturas de partidas reais em formato 16∶9, com no mínimo 1920 × 1080 pixels, conforme as [especificações de recursos da loja](https://partner.steamgames.com/doc/store/assets/standard). Deixe títulos e chamadas promocionais para as áreas próprias. Planeje as cápsulas da página separadamente das capturas.

Depois de exportar, execute `tools/steam-page.sh` em uma sessão gráfica com espaço para uma janela de 1920 × 1080. O script usa Godot, `zip` e `unzip`. Ele abre o PCK exportado, põe os bots para jogar e salva um quadro por arena com o placar normal. [As sementes e os instantes de captura](../tools/store-shots.gd) estão no repositório. O resultado fica em `build/steam/screenshots/` e no arquivo `build/TheLastArrow-0.7.1-Steam-pt-BR.zip`, junto com a descrição. O conteúdo do depot permanece separado.

### Partida com som

Para gravar uma demonstração de Versus em Copas Altas, use [match-video.gd](../tools/match-video.gd) com o gravador do Godot. Os quatro bots jogam até alguém somar três pontos. A gravação inclui o menu, o resultado e a reprise. Deixe a janela em foco até aparecer `TLA_MOVIE_END` e o processo terminar. O FFmpeg converte a gravação em um MP4 para compartilhar com a equipe.

```bash
godot --main-pack "$PWD/build/linux/TheLastArrow.pck" \
  --resolution 1280x720 --write-movie "$PWD/build/partida.avi" --fixed-fps 30 \
  --script "$PWD/tools/match-video.gd"
ffmpeg -i build/partida.avi -c:v libx264 -crf 16 -pix_fmt yuv420p \
  -c:a aac -b:a 192k -movflags +faststart build/TheLastArrow-0.7.1-partida.mp4
```

## Preparação do SteamPipe

Os [parâmetros do SteamPipe](https://partner.steamgames.com/doc/sdk/uploading) permitem validar os mapeamentos em modo `Preview`. O utilitário deste projeto apenas grava arquivos locais. Ele não inicia o SteamCMD e não contém senha, AppID de outro jogo ou uma regra de publicação automática.

1. No Steamworks, configure o depot Linux x86-64 e defina `TheLastArrow.x86_64` como executável da opção de inicialização Linux, na raiz e sem argumentos. Selecione o runtime que será validado no ramo de teste conforme o [guia de Linux da Valve](https://partner.steamgames.com/doc/store/application/platforms/linux).
2. Rode `python3 packaging/steam/prepare.py --check`. O depot deve conter o executável, o PCK e as quatro licenças. Não coloque credenciais ou `steam_appid.txt` nessa pasta.
3. Com os IDs fornecidos pela Valve em `TLA_APP_ID` e `TLA_DEPOT_ID` no ambiente, rode `python3 packaging/steam/prepare.py`. O arquivo `build/steam/app_build_preview.vdf` usa `Preview 1`. Em uma sessão autenticada do SteamCMD da conta de build, use `run_app_build` com o caminho absoluto desse arquivo. Confira os relatórios.
4. Para preparar o envio privado, `python3 packaging/steam/prepare.py --upload-manifest` gera `build/steam/app_build_upload.vdf`. Executar esse segundo arquivo com `run_app_build` envia a build para o Steamworks. O manifesto não escolhe um ramo ativo. Faça a distribuição inicial em um ramo de teste pelo painel.
5. Antes de disponibilizar o jogo ao público, confirme os direitos comerciais sobre os recursos, teste a instalação pelo cliente, preencha os formulários e conclua as revisões de loja e build descritas no [processo de lançamento da Valve](https://partner.steamgames.com/doc/store/releasing).

O código atual funciona sem o SDK Steamworks. Convites por amizade, salas Steam, conquistas e sincronização na nuvem ainda não estão integrados.
