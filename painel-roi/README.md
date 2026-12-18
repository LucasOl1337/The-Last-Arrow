# Painel de ROI — The Last Arrow

Painel web leve (Python 3 stdlib + SQLite WAL + HTML/CSS/JS single-file sem CDN) para acompanhar o retorno financeiro do **The Last Arrow** (edição nativa Godot Linux/Steam + demo web `arrow.symbiose.si`) em múltiplos horizontes: **Hoje**, **Ontem**, **7 dias**, **30 dias**, **Mês atual**, **Total acumulado (Payback)** e **Período livre**, sempre no fuso `America/Sao_Paulo`.

## Como iniciar localmente

```bash
cd /home/lho/Projects/The-Last-Arrow/painel-roi
./rodar.sh
```

Abra `http://127.0.0.1:8843`.

Para alterar porta ou banco:

```bash
python3 app.py --host 127.0.0.1 --porta 8843 --db ./roi.sqlite3
```

## O que o painel acompanha

- **Visão geral:** 4 KPIs no topo (**ROI** com barra até a meta `2,0x`, **Lucro líquido**, **CAC** com teto `LTV ÷ meta`, **LTV & Permanência** com trava de 30 dias), **Pulso multiescala** (`Hoje · 7 dias · 30 dias · Total acumulado` + barra de **Payback / Breakeven**), **Funil do The Last Arrow** (`Visitantes → Jogadores da demo → Wishlists Steam → Checkout/Loja → Compradores`) com custo por etapa, **Resumo automático** e **Como contamos**.
- **Gasto & Tabela Geral:** gráfico SVG Gasto × Retorno (diário nos períodos curtos, mensal no longo prazo), breakdown por categoria (`anuncio`, `llm`, `variavel`, `fixo`, `compra_inicial`), **modelos rápidos de 1 clique** (Taxa Steam Direct US$ 100, Hospedagem demo web, Domínio, Assets, Trailer/Cápsula, Campanha, API LLM) sem valores fictícios pré-lançados, CRUD completo na UI e exportação CSV.
- **Retorno & Receitas:** bruto × taxa × líquido (Steam 30%, itch.io 10%, venda direta 4,99%, bundle, DLC/trilha sonora), exclusão automática de testes/simulados/equipe/estornos, importação de CSV Steamworks/itch.io com deduplicação e exportação CSV.
- **Integrações & Fontes:**
  - `https://tokens.symbiose.si/api/overview` (ativo por padrão): filtra `Projects/The-Last-Arrow*` e `Projects/the-last-arrow-web`, separando estritamente **custo API pago** (caixa real) de **tokens em assinatura fixa** (CLIs diretos, exibidos à parte e nunca somados ao caixa).
  - `https://metricas.symbiose.si/api/dashboard` (ativo por padrão): lê visitas/sessões da demo web (`arrow.symbiose.si`, slugs `arrow,the-last-arrow`).
  - **Meta Ads Graph API** (opcional): ative definindo `META_ADS_ACCESS_TOKEN` e `META_AD_ACCOUNT_ID` no `.env`.
  - **Steamworks / itch.io CSV** (ativo): importe relatórios direto pela aba **Retorno & Receitas** ou `POST /api/importar/vendas`.

## Regras de integridade

1. **Nunca finge zero quando falta dado:** sem registro ou sem resposta de API, devolve `null` e exibe `"sem dado"`.
2. **Estimativas explícitas:** valores estimados ou tokens em assinatura fixa carregam selo próprio e nunca se misturam ao caixa real.
3. **Exclusão de simulados/equipe:** receitas marcadas como `simulado`, `equipe`, `pendente` ou `estornado` ficam fora de retorno, CAC, LTV e permanência.
4. **Segurança:** cabeçalho `X-Robots-Tag: noindex, nofollow` em todas as rotas, validação CSRF `X-Painel-ROI: 1` em escritas (`POST`/`PUT`/`DELETE`), segredos só por ambiente e suporte a HTTP Basic Auth (`PAINEL_SENHA`).

## Testes automatizados

```bash
cd /home/lho/Projects/The-Last-Arrow/painel-roi
python3 -m unittest discover -s tests -v
```

## Deploy (systemd + nginx tailnet-only)

Modelos prontos em:
- `deploy/painel-roi-the-last-arrow.service`
- `deploy/nginx-roi-the-last-arrow.conf`
