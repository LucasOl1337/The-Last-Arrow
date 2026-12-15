# Placar Final de Paridade REA — The Last Arrow v1.0.0 vs TowerFall Ascension (+ Dark World)

**Status:** **100% ALCANÇADO — Release v1.0.0**
**Motor:** Godot 4.7.2 · Simulação determinística 120 Hz · Arte pixel-art autoral 960×540
**Regra de autoria:** 100% de código GDScript, sprites, retratos, mapas, efeitos e áudio autorais (zero código ou recurso importado).

---

## Placar Consolidado por Pacote

| Frente | Domínio | Meta REA | Entregue em The Last Arrow v1.0.0 | Paridade | Validação |
| --- | --- | --- | --- | :---: | --- |
| **B1** | Elenco & Habilidades Autorais | 4 arqueiros distintos no sofá/rede | **4 arqueiros**: *Mizu* (Corte do Eco), *Storm Dragon* (Descarga), *Kazan* (Salto da Fênix), *Nyx* (Fenda Astral) + sprites, retratos 2× e SFX próprios | **100%** | `novos_personagens.gd`, `cast.gd` |
| **B2** | Arsenal: Flechas, Equipamentos, Orbes & Física | 11 flechas, 4 gear, 5 orbes, baús e física de precisão | **11 flechas** (*Normal, Bomba, Super Bomba, Laser, Espinheiro, Broca, Raio, Pena, Gatilho, Prisma, Brinquedo*), **4 gear** (*Escudo, Asas, Botas, Espelho*), **5 orbes** (*Trevas, Tempo, Lava, Vazio, Caos*), 4 baús + ledge-grab/boost/catch | **100%** | `arsenal_rea.gd`, `sim_mechanics.gd`, `sim_combat.gd` |
| **B3** | Modos Versus, Modificadores, Provas & Arquivos | 5 modos, 89 variantes, 48 Provas, 72 prêmios + Arquivos | **5 modos** (*Versus, Última Flecha, Caçada, Equipes, Cálice*), **89 Modificadores** (7 categorias, presets, global + por jogador), **48 Provas** (3 tiers, 4 medalhas), **72 Prêmios** + Arquivos persistentes | **100%** | `variants_rea.gd`, `trials_rea.gd`, `modes_awards_rea.gd` |
| **B4** | Arenas 960×540 & Gimmicks Interativos | 11 arenas + gimmicks + Cataclismo procedural | **11 arenas** (*Musgo, Totem, Copas, Cachoeira, Raízes, Gelo, Forja, Corte, Observatório Lunar, Navio dos Ventos, Abismo do Cataclismo procedural*), **23 gimmicks**, fundos 960×540 + cards 320×156 | **100%** | `arenas_gimmicks_rea.gd`, `sim_terrain.gd` |
| **B5** | Bestiário, 5 Chefes, 12 Fendas, Gauntlets & Mundo das Fendas | 13 famílias, 5 chefes, 12 Fendas, 2 Gauntlets, Dark World + Boss Rush, 3 dificuldades | **13 famílias / 45 subtipos**, **5 Chefes multifase** (+ *Rainha de Geada*), **12 Fendas**, **2 Gauntlets** (6 ondas), **Mundo das Fendas** (5 campanhas incl. **Provação dos Chefes / Boss Rush**), **Normal / Hardcore / Lendário**, TeamReviver | **100%** | `bestiary_bosses_rea.gd`, `swarm.gd`, `campaign.gd`, `encounters.gd` |
| **C1** | UI, Menus, HUD, UX Controle/Teclado, LAN & Release | 100% jogável pelo Menu (PS/Xbox/Combo + Teclado) e Duelo LAN | Acesso total pelo Menu + HUD adaptativo (12 Fendas, Gauntlets, Dark World, Boss Rush, Lendário, 89 Mods, 48 Provas com restart instantâneo, Arquivos 4 abas), Duelo LAN (4 heróis × 11 arenas), `tools/desenvolver.sh testar` unificado e v1.0.0 | **100%** | `menu_v1_rea.gd`, `session.gd`, `pad_session.gd`, `net_protocol.gd` |

---

## Detalhamento de Cobertura (v1.0.0)

### 1. Combate & Arsenal (B1 + B2)
- [x] **4 arqueiros** com poderes únicos e recarga visual na joia do placar (*Mizu*, *Storm Dragon*, *Kazan*, *Nyx*).
- [x] **11 tipos de flechas**: Normal, Bomba, Super Bomba, Laser (ricochete), Espinheiro (vinhas), Broca (perfuração), Raio (atravessa paredes + arco elétrico), Pena (sem gravidade), Gatilho (detonação remota), Prisma (prisão de cristal) e Brinquedo (empurrão/derrubada).
- [x] **4 equipamentos**: Escudo, Asas (pulos extras), Botas Velozes e Espelho (camuflagem).
- [x] **5 orbes**: Trevas, Tempo (0,5×), Lava (maré de magma), Vazio (scroll espacial) e Caos.
- [x] **Física 120 Hz**: esquiva com hiper-impulso, captura aérea de flechas, aparo corpo a corpo, agarrar beiradas, pisão e bordas toroidais (wrap-around).

### 2. Arenas & Mecânicas (B4)
- [x] **11 arenas autorais 960×540**: Ruínas do Musgo, Templo do Totem, Copas Altas, Cachoeira Sagrada, Raízes Antigas, Fortaleza de Gelo (7 layouts), Forja das Engrenagens, Corte das Sombras, Observatório Lunar, Navio dos Ventos e Abismo do Cataclismo (gerador procedural determinístico).
- [x] **23 gimmicks interativos** (molas, pêndulos, blocos alternáveis, sensores, espinhos, lanternas explosivas, correntes de vento, lama, comportas, gelo liso/rachado, estalactites, plataformas móveis, esferas de espinhos, baixa gravidade lunar, prismas, portais, entre outros).
- [x] **Cards de prévia 320×156 e fundos 960×540** pré-assados em `game/art/ui/px/` para todas as 11 arenas.

### 3. Modos Versus, Modificadores, Provas & Arquivos (B3)
- [x] **5 modos Versus**: *Versus*, *Última Flecha*, *Caçada*, *Equipes* (Azul vs Rubro com TeamReviver) e *Cálice* (*Warlord* com altar de 2,25 s e Espíritos do Cálice).
- [x] **89 Modificadores (Variantes)** em 7 categorias, exclusão mútua automática, 5 presets (*Padrão*, *Torneio 1v1*, *Torneio 2v2*, *Caos Aleatório*, *Limpar Tudo*), toggle Global e por jogador (P1–P4).
- [x] **48 Provas de Precisão (Trials)** (16 torres × 3 tiers), cronômetro em ms, 4 medalhas (*Bronze*, *Ouro*, *Diamante*, *Mestre*), reinício instantâneo (`R` / `Share` / `View`) e persistência em `user://trials.json`.
- [x] **72 Prêmios Pós-Partida** e **Arquivos** completos em 4 abas (*Resumo*, *Prêmios*, *Provas & Fendas*, *Histórico*) salvos em `user://stats.json`.

### 4. Campanha, Bestiário & Mundo das Fendas (B5)
- [x] **13 famílias / 45 subtipos** de inimigos com IA, telegrafia justa e render pixel-art dedicado.
- [x] **12 Fendas** progressivas (3 ondas cada) culminando no *Rei Ceifador* (preservando 100% a fidelidade das 5 Fendas clássicas e da *Rainha de Geada*).
- [x] **2 Gauntlets** de 6 ondas (*Horda das Sombras* e *Horda dos Arqueiros*) com TeamReviver.
- [x] **Mundo das Fendas (Dark World)**: 4 campanhas multi-sala (*A Caravela Fantasma*, *Bosque das Raízes*, *Fortaleza do Colosso*, *Núcleo do Cataclismo*) + 5ª campanha **Provação dos Chefes (Boss Rush)** contra todos os **5 chefes multifase** em sequência.
- [x] **3 dificuldades**: *Normal*, *Hardcore* e *Lendário*, com progresso persistido em `user://fendas.cfg`.

### 5. Interface, Controle/Teclado, Rede & Qualidade (C1)
- [x] **100% acessível pelo Menu Principal** com Controle (PS / Xbox / modo Combo) e Teclado/Mouse.
- [x] **Duelo em Rede (LAN UDP 27947)**: suporte completo aos **4 arqueiros** e às **11 arenas** com protocolo binário validado.
- [x] **Comando único de validação**: `tools/desenvolver.sh testar` executa todas as 20 suítes automatizadas + validação de poses + `--smoke` com **100% PASS**.
