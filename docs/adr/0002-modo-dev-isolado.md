# 0002 — Isolar protótipos jogáveis no Modo Dev

Novos mapas, estilos visuais e arqueiros em validação (como o duelo A/B de renderização e o Cavaleiro Negro) ficam isolados em `game/dev/` e acessíveis apenas pelo **Modo Dev** na tela inicial, em vez de alterar assets oficiais do Versus/Co-op ou exigir builds paralelas. Assim o jogo instalado no atalho principal segue sempre jogável sem regressões enquanto as novidades são comparadas em tempo real na TV.

## Considered Options

- **Branches/atalhos paralelos**: quebram a regra de ter sempre uma única build atualizada no atalho e forçam alternar binários para comparar antes e depois.
- **Alterar assets oficiais diretamente**: mistura trabalho experimental com o núcleo validado e dificulta o comparativo direto lado a lado.

## Consequences

- O elenco e os mapas oficiais do Versus, LAN e Co-op permanecem inalterados até promoção explícita após validação.
- O Modo Dev compartilha o núcleo de simulação para que física, controles e hitboxes reflitam exatamente a partida real, com alternância imediata de estilo e pipeline visual.
