# O que o REA verificou

A análise separa três perguntas. O que foi distribuído para Linux? O que conseguimos reaproveitar de nossos projetos? Como sabemos que a nova versão funciona?

## Empacotamento

O REA 7.0.0 leu a identidade dos executáveis da instalação local de TowerFall Ascension. O arquivo de entrada Linux é ELF x86-64. Há também um módulo PE/CLI com referências declaradas a FNA 20.12.0.0 e Steamworks.NET 7.0.0.0. A análise se limitou a metadados, sem executar o título, descompilar métodos ou extrair recursos.

| Executável Linux analisado | Arquitetura | Entradas `DT_NEEDED` | Versão mais alta de símbolo da glibc |
| --- | --- | ---: | --- |
| TowerFall Ascension | x86-64 | 7 | `GLIBC_2.15` |
| The Last Arrow 0.4.0 | x86-64 | 6 | `GLIBC_2.28` |

O REA encontrou o mesmo interpretador ELF, `/lib64/ld-linux-x86-64.so.2`. A tabela descreve apenas as dependências diretas declaradas nos dois executáveis. Bibliotecas carregadas depois, drivers e componentes da plataforma têm requisitos próprios. Por isso a decisão de compatibilidade usa testes do nosso pacote em cada runtime da Steam.

O [site do jogo](https://www.towerfall-game.com/) e a [página na Steam](https://store.steampowered.com/app/251470/TowerFall_Ascension/) dão contexto para as mecânicas de arena, como disputar flechas recuperáveis, jogar no sofá e rever um lance. Tempos de esquiva, trajetórias, personagens, cenários, animações e colisões desta versão vêm do nosso trabalho. Os metadados do executável não medem resposta dos controles, latência ou equilíbrio de combate.

## Campanha 0.9.1: comparação estática e teste próprio

Em uma inspeção separada com `rea inspect-managed-members`, o módulo gerenciado local de TowerFall Ascension (SHA-256 `70bea4801b08d3d44242b109d7baf8fc451afbd3f2d150ff22a01f023d5e030e`) apresentou 1.251 tipos, 9.810 métodos, 8.676 campos e 63.162 relações estáticas de chamada. Os números abaixo descrevem vínculos entre tipos, não chamadas por quadro. Não executamos o jogo de referência nessa inspeção nem importamos fases, arte ou código dele.

| Relação estática observada | Solução própria em The Last Arrow |
| --- | --- |
| QuestControl → Level (16) | `campaign.gd` define encontros, portais e reservas; `arena.gd` conduz as transições de onda e fase. |
| Enemy → WrapMath (21), Player (16), Arrow (7) | `swarm.gd` atualiza ameaças e padrões de ataque. `combat.gd` arbitra golpes, flechas e dano aos jogadores. |
| Explosion → WrapMath (12) | `maps.gd` mede distâncias através das bordas e registra blocos rompidos para a reprise. |
| TreasureSpawner → TreasureChest (6) | A arena escolhe o local do baú; abertura, queda do item e coleta são etapas separadas do combate. |

O teste `godot --headless --path game --script res://tests/campaign.gd` inclui um piloto solo por comandos, transições controladas nas oito combinações de dificuldade e tamanho de equipe e uma medição de carga. No pacote integrado 0.9.2, 3.600 passos da rainha Hardcore, com quatro jogadores protegidos e gravação da reprise, levaram em média **0,217 ms por passo** (pico de 26 projéteis hostis simultâneos). A simulação roda a 120 Hz, com 8,33 ms disponíveis por passo. A média exclui desenho e áudio: não é uma medida de FPS nem uma comparação de velocidade entre os dois jogos.

Para comparar candidatos, repetimos as poses no mesmo cenário e as aberturas de `res://tests/encounters.gd` (cinco fases × três ondas × quatro tamanhos de equipe × duas dificuldades, sem comandos). Da 0.9.0 à integração, as aberturas com baú em linha livre a até 250 unidades passaram de 34 para 120. Nos primeiros dois segundos, as aberturas com três ou mais avisos simultâneos caíram de 37 para zero e as com morte, de sete para zero.

O teste isolado de mudança de fase não detectava que uma equipe rápida podia matar a rainha sem enfrentar o mergulho ou a espiral. Sobrepusemos o aviso à proteção da transformação e medimos a luta de ponta a ponta. No Normal integrado, com semente 75, Storm Dragon solo e uma equipe de quatro alternando Storm Dragon e Mizu completaram as 15 ondas. Ambos enfrentaram o mergulho e a espiral; o ataque em espiral ficou ativo por 192 e 122 passos, respectivamente. No Hardcore, o piloto solo perdeu na segunda onda e o grupo venceu. Uma semente e uma política de comandos não estimam dificuldade ou diversão para jogadores humanos.

## Materiais do The Last Arrow

- **Unity** preserva as animações de Mizu e Storm Dragon, sons, marca e a primeira implementação das habilidades. O [acervo](../archive/) inclui o laboratório de agentes da versão anterior.
- **Web** forneceu as cinco grades de plataformas, modelos de personagens que não fazem mais parte do jogo, retratos, logo, texturas e fundos. O REA analisou a estrutura do HTML e do JavaScript compilado da [revisão 11f933a](https://github.com/LucasOl1337/the-last-arrow-web/tree/11f933a1b7e981e4cccd9e5890f21e1cfd515f58). Houve um arquivo JavaScript analisado, 211.491 nós percorridos e zero falhas de leitura sintática. Consultamos diretamente as fontes dos nossos dois projetos para conferir regras e autoria dos arquivos. A análise estática do pacote web é parcial.
- **Godot** executa uma nova simulação de arena em GDScript. O binário oficial 4.7.2 é ELF x86-64, com símbolos requeridos de glibc até `GLIBC_2.28` segundo o REA. O conteúdo fica separado em `TheLastArrow.pck`. Uma alteração em um mapa pode mudar o PCK sem mudar o executável. As bibliotecas abertas dinamicamente e o funcionamento da GPU precisam de testes reais.

Para reproduzir a leitura do nosso executável depois de exportar, rode na raiz do repositório

```bash
rea inspect-elf-notes build/linux/TheLastArrow.x86_64 --max-file-bytes 80000000 --json
rea inspect-elf-dependencies build/linux/TheLastArrow.x86_64 --max-file-bytes 80000000 --detail complete --json
sha256sum build/linux/TheLastArrow.{x86_64,pck}
```

## Evidências da análise local

Os identificadores abaixo permitem confrontar os registros da análise original. Os relatórios brutos contêm caminhos da máquina e ficam fora do Git.

| Operação | Identificador do registro de origem |
| --- | --- |
| Identidade ELF da referência | `ev_37969ffa442ff4f87d9f38960dc5b3be5ee8e2f237983740ef374d91dc0afe52` |
| Dependências ELF da referência | `ev_2766a8a38961aa28eb8e176c457acb3bb5c55bc68e04e6ca648cbbcc2b3267a5` |
| Identidade CLI da referência | `ev_3ad2f468e16b1f31eddeb8914834ef5ef4d321942acdf0e56f854ff485f744b1` |
| Estrutura web do The Last Arrow | `ev_863837bd698fe03d96b36e189b8fd96eb967c31f47b30cb142e42da1b788aeff` |
| Identidade ELF do The Last Arrow | `ev_03720c3fc2a768759089523823a655f56864bc3a569b9786dc6c056e38701cff` |
| Dependências ELF do The Last Arrow | `ev_365ad4492d18732429946f8f4ffd02d9f94c79e688865d24fa20e46c1c89837f` |

## Execução

O teste `--smoke` usa a simulação completa, com quatro bots e uma semente fixa. A execução termina ao obter um vencedor e uma reprise disponível. Na partida de referência em Ruínas do Musgo, Linux local, Steam Linux Runtime 3 e Steam Linux Runtime 4 produziram 7 rodadas, 10.855 passos de física e vitória do quarto jogador. Esse teste roda sem janela e sem áudio. Controles, áudio, renderização e rede têm verificações separadas no [guia de Linux e Steam](linux-steam.md).

Na versão 0.4.0, duas instâncias do executável abriram janelas X11 independentes com renderização por software. O anfitrião criou a sala no endereço local `127.0.0.1` e o convidado entrou pelo menu. O movimento do segundo jogador apareceu nas duas telas. Quando o convidado saiu, o anfitrião recebeu o aviso de desconexão. Os dois processos fecharam e liberaram a porta. Repetimos o duelo com o anfitrião no Steam Linux Runtime 3 e o convidado no Steam Linux Runtime 4, ambos com o renderizador por software Mesa llvmpipe.

A partida reproduzível em Copas Altas pode ser aberta pelo comando `./jogar -- --demo --map=canopy --mode=versus --seed=21`. No Runtime 4, com o elenco da época, o mesmo bot venceu as três rodadas. Como o elenco mudou, a mesma semente hoje produz outra partida. Selecionamos **Rever último lance**, pausamos com **Espaço** e conferimos que dois quadros consecutivos da pausa mantiveram a mesma imagem, a barra de progresso e os comandos. Ao retomar, a reprise terminou no placar original.

O [teste com dois IPs](../tools/test-network.sh) carregou o PCK em dois processos Godot, com redes virtuais isoladas e atraso de 12 ms por sentido. As duas cenas registraram 0 a 1 para o convidado e ofereceram a reprise. Ainda falta validar o jogo em dois computadores físicos, com controles reais e áudio em alto-falantes.

## Versão 1.0.0: Auditoria REA TowerFall Ascension 100%

Na release **1.0.0**, consolidamos a paridade funcional completa inspirada na auditoria estática REA do ecossistema TowerFall Ascension + Dark World, mantendo **100% de código GDScript, arte pixel-art 960×540, áudio e design autorais** (zero assets, fases ou código importados do jogo de referência). Cada pacote foi verificado por uma suíte automatizada dedicada e integrada ao comando único `tools/desenvolver.sh testar`:

| Pacote | Escopo implementado em The Last Arrow 1.0.0 | Suíte REA automatizada |
| --- | --- | --- |
| **B1 · Elenco 4 Arqueiros** | *Mizu* (Corte do Eco), *Storm Dragon* (Descarga), *Kazan* (Salto da Fênix) e *Nyx* (Fenda Astral) com sprites, retratos HD pixelados e SFX exclusivos. | `novos_personagens.gd`, `cast.gd` |
| **B2 · Arsenal & Física** | **11 tipos de flechas** (*Normal*, *Bomba*, *Super Bomba*, *Laser*, *Espinheiro*, *Broca*, *Raio*, *Pena*, *Gatilho*, *Prisma*, *Brinquedo*), **4 equipamentos** (*Escudo*, *Asas*, *Botas Velozes*, *Espelho*), **5 orbes de arena** (*Trevas*, *Tempo*, *Lava*, *Vazio*, *Caos*), 4 tipos de baú e física de beiradas/esquiva/captura a 120 Hz. | `arsenal_rea.gd`, `sim_mechanics.gd`, `sim_combat.gd` |
| **B3 · Modos, Variantes, Provas & Arquivos** | **5 modos Versus** (*Versus*, *Última Flecha*, *Caçada*, *Equipes* com TeamReviver, *Cálice/Warlord*), **89 Modificadores** em 7 categorias com presets e handicap por jogador, **48 Provas de Precisão** (16 torres × 3 tiers, 4 medalhas) e **72 Prêmios** + Arquivos persistentes. | `variants_rea.gd`, `trials_rea.gd`, `modes_awards_rea.gd` |
| **B4 · Arenas & Gimmicks** | **11 arenas autorais 960×540** (6 clássicas + *Forja das Engrenagens*, *Corte das Sombras*, *Observatório Lunar*, *Navio dos Ventos*, *Abismo do Cataclismo* procedural determinístico), cards de prévia 320×156 e **23 gimmicks interativos**. | `arenas_gimmicks_rea.gd`, `sim_terrain.gd` |
| **B5 · Bestiário, 5 Chefes & Mundo das Fendas** | **13 famílias / 45 subtipos** de inimigos, **5 Chefes multifase** (*Rei Ceifador*, *Capitão Espectral*, *Hidra das Raízes*, *Colosso de Pedra*, *Núcleo do Cataclismo*, além da *Rainha de Geada*), **12 Fendas**, **2 Gauntlets** (6 ondas), **Mundo das Fendas** (5 campanhas incl. **Provação dos Chefes / Boss Rush**), **3 dificuldades** (*Normal*, *Hardcore*, *Lendário*) e TeamReviver cooperativo. Benchmark misto 13 famílias + Núcleo do Cataclismo: **0,184 ms/passo** (folga de 45× sobre o orçamento de 8,33 ms a 120 Hz). | `bestiary_bosses_rea.gd`, `swarm.gd`, `campaign.gd`, `encounters.gd` |
| **C1 · UI, Menus, UX Controle/Teclado & Release 1.0.0** | Acesso completo pelo Menu Principal e Submenus (Controle PS/Xbox/Combo + Teclado/Mouse) a todos os modos, 11 arenas com cards 960×540/320×156, 4 heróis, 89 Modificadores, 12 Fendas + 2 Gauntlets + Mundo das Fendas/Boss Rush + 3 dificuldades, 48 Provas com reinício instantâneo, Arquivos (4 abas) e Duelo LAN (4 heróis × 11 arenas). | `menu_v1_rea.gd`, `session.gd`, `pad_session.gd`, `net_protocol.gd` |

Veja o placar detalhado item a item em [PLACAR-TOWERFALL.md](rea-towerfall/PLACAR-TOWERFALL.md).
