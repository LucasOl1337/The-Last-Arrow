# Acervo do The Last Arrow

O projeto Unity original está em [unity](unity) e pode ser aberto pelo Unity Hub a partir dessa pasta. O código, as cenas, a documentação, os robôs de teste e os recursos foram movidos juntos, sem conversão. O ponto de retorno na raiz antiga é a tag `archive/unity-v0.3-20260703`, commit `5b0e2ee9c157b11e333cc13bad951effe4a6bd06`.

Para abrir o estado antigo em paralelo, use `git worktree add --detach ../TLA-Unity archive/unity-v0.3-20260703`.

Para conferir se os 1.166 arquivos e seus modos continuam idênticos aos do projeto original, execute na raiz do repositório

```bash
git diff --exit-code 'archive/unity-v0.3-20260703^{tree}' HEAD:archive/unity
```

A árvore original tem o identificador `491978d99359950bcc6243eaa36e43d1e39d42e5`. Ela inclui o `.gitattributes` da época, mesmo se as regras na raiz do projeto atual mudarem.

A [edição para navegador](https://github.com/LucasOl1337/the-last-arrow-web/tree/11f933a1b7e981e4cccd9e5890f21e1cfd515f58) foi mantida em seu repositório de origem. O histórico do jogo, das salas na internet e dos experimentos continua disponível lá. O projeto nativo é independente desse serviço.

O exportador de Linux só empacota o conteúdo de `game/`. Nada neste acervo é importado pelo Godot.
