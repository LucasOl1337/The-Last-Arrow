# The Last Arrow v0.9.4 (17/12/2026)

Atualização principal da versão Godot 4.7.2: **Cidade do Eclipse** estreia como arena oficial no Versus e LAN em 4K, o **Modo Dev** ganha o **Laboratório de SFX** com 4 kits estéreo padrão League of Legends para a Mizu, a **Cidadela do Zênite** (7 fases rotativas) e os novos arquétipos jogáveis (**Vyra**, **Cavaleiro Negro** em 4 pipelines, **Regente** e **Sol**) com comparador sincronizado de animações.

## Novidades

- **Cidade do Eclipse no Versus e LAN oficiais** — As quatro fases de Eclipse (Muralhas, Rosácea, Abismo e Eclipse) saem do laboratório para o mapa-múndi oficial, com rotação automática por rodada e renderização em 4K nativo quando disponíveis no monitor.
- **Laboratório de SFX e 4 kits estéreo para a Mizu (Modo Dev)** — Mesa de som interativa acessível pela Pausa e em Testes rápidos, além de troca instantânea no meio da partida (`View/Share` no controle ou teclas `8`/`9`) entre quatro variações estéreo full-spectrum (`LoL · Lâmina & Vento`, `LoL · Maré & Aço`, `LoL · Sombra & Precisão` e `LoL · Impacto Pesado`) comparáveis lado a lado com o áudio original.
- **Novos arquétipos jogáveis no Modo Dev** — **Vyra** (Caçadora de Jade), **Cavaleiro Negro** (Ferro Negro, Breu, Guts e Kai'Sa em alta definição 4×), **Regente** (máscara dourada e arco flutuante) e **Sol** (Eclipse Dourado, com 11 clipes animados básicos) entram isolados no Modo Dev sem alterar o elenco oficial (Mizu e Storm Dragon).
- **Cidadela do Zênite (7 fases) e seis arenas em teste** — A Cidadela do Zênite (7 fases rotativas acessíveis também pela tecla `Z`), seis novas arenas de playtest (Porto das Lanternas, Biblioteca Invertida, Deserto de Sal, Torre do Relógio, Minas de Vidro e Cemitério de Navios) e um comparador sincronizado quadro a quadro chegam ao Modo Dev.

## Melhorias

- **Modo Dev unificado ao fluxo do Versus** — Seleção individual de personagem por assento, atalhos ao vivo na arena (`L3` alterna personagem, `R3` alterna mapa, `View/Share` alterna kit de SFX) e painel de **Testes rápidos** na pausa.
- **Remakes visuais calibrados na escala real** — Storm Dragon, Vyra, Guts, Ferro Negro e Breu foram recalibrados em proporção, passada de corrida e transparência nativa.
- **Diferenciação sonora por arma** — Katana da Mizu, golpes elétricos do Storm Dragon, adagas de jade da Vyra e espada colossal/besta do Cavaleiro Negro passaram a ter timbres distintos no mixer.
- **Esquiva direcional e movimentação refinada** — Dash em oito direções com rastro colorido por herói, acorde de gatilhos, ações liberadas durante a esquiva e queda intencional de plataformas.

## Correções

- **Atalho R3 sem duplo avanço no controle** — Proteção contra repique mecânico garante que cada aperto no R3 avance exatamente um mapa por vez.
- **Colisão na coluna de gelo e explosões** — Flechas especiais e bombas agora respeitam corretamente os blocos de gelo e o alcance do primeiro quadro de contato no corpo a corpo.
- **Elenco experimental enxuto no Modo Dev** — Quinze protótipos rejeitados foram removidos do seletor para deixar apenas os personagens ativos em validação.

## Sistemas

- **Protocolo LAN atualizado** — O handshake de rede foi versionado para incluir as quatro fases oficiais da Cidade do Eclipse entre anfitrião e convidado (clientes anteriores precisam atualizar para jogar LAN nesta arena).
- **Isolamento de testes gráficos e áudio** — Regras operacionais do repositório passam a exigir `--audio-driver Dummy` em execuções headless e bancada dedicada em testes gráficos para não vazar áudio na sessão do usuário.

---

### Download e instalação (Linux x86_64)

Baixe `TheLastArrow-0.9.4-linux-x86_64.tar.gz` nos assets abaixo, confira o checksum em `TheLastArrow-0.9.4-linux-x86_64.tar.gz.sha256` e execute `TheLastArrow/TheLastArrow.x86_64`.
