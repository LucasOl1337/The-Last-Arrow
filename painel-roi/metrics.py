"""Motor de cálculo de ROI — The Last Arrow (contrato Sherlocker).

Regras inegociáveis:
1. Nunca fingir zero quando falta dado: parcela ausente retorna None ("sem dado").
2. Estimativas sempre marcadas explicitamente (`estimado: true`), nunca misturadas ao caixa real.
3. Exclusão estrita de receitas simuladas, da equipe, pendentes ou estornadas.
4. Fuso horário consistente: America/Sao_Paulo (Brasília).
5. LTV e Permanência (com trava de 30 dias) usam todo o histórico, nunca o filtro de período.
"""
from __future__ import annotations

import datetime as dt
import time
from typing import Any

from db import (
    CANAIS_RECEITA,
    CATEGORIAS_CUSTO,
    ETAPAS_FUNIL,
    ROTULOS_CANAL,
    ROTULOS_CATEGORIA,
)

FUSO_FALLBACK = dt.timezone(dt.timedelta(hours=-3))
MESES_PT = (
    "", "jan", "fev", "mar", "abr", "mai", "jun",
    "jul", "ago", "set", "out", "nov", "dez",
)


def fuso_brt():
    try:
        from zoneinfo import ZoneInfo
        return ZoneInfo("America/Sao_Paulo")
    except Exception:
        return FUSO_FALLBACK


def hoje_brt(agora: float | None = None) -> dt.date:
    ts = time.time() if agora is None else agora
    return dt.datetime.fromtimestamp(ts, fuso_brt()).date()


def resolver_periodo(
    periodo: str | None,
    de: str | None = None,
    ate: str | None = None,
    mes: str | None = None,
    primeira_data: str | None = None,
    agora: float | None = None,
) -> dict[str, str]:
    """Resolve o horizonte em datas ISO (Brasília) e define granularidade (dia vs mes)."""
    hoje = hoje_brt(agora)
    p = (periodo or "30d").strip().lower()

    if p == "hoje":
        d0 = d1 = hoje
    elif p == "ontem":
        d0 = d1 = hoje - dt.timedelta(days=1)
    elif p == "7d":
        d0 = hoje - dt.timedelta(days=6)
        d1 = hoje
    elif p == "30d":
        d0 = hoje - dt.timedelta(days=29)
        d1 = hoje
    elif p == "mes":
        if mes and len(mes) == 7 and mes[4] == "-":
            ano, m = int(mes[:4]), int(mes[5:7])
            d0 = dt.date(ano, m, 1)
            prox = dt.date(ano + (1 if m == 12 else 0), 1 if m == 12 else m + 1, 1)
            d1 = prox - dt.timedelta(days=1)
            if d1 > hoje:
                d1 = hoje
        else:
            d0 = hoje.replace(day=1)
            d1 = hoje
    elif p == "total":
        d0 = dt.date.fromisoformat(primeira_data) if primeira_data else hoje
        if d0 > hoje:
            d0 = hoje
        d1 = hoje
    elif p == "livre":
        d0 = dt.date.fromisoformat(de) if de else (hoje - dt.timedelta(days=29))
        d1 = dt.date.fromisoformat(ate) if ate else hoje
        if d0 > d1:
            d0, d1 = d1, d0
    else:
        p = "30d"
        d0 = hoje - dt.timedelta(days=29)
        d1 = hoje

    dias_total = (d1 - d0).days + 1
    granularidade = "mes" if (p == "total" and dias_total > 45) or dias_total > 62 else "dia"
    return {
        "periodo": p,
        "de": d0.isoformat(),
        "ate": d1.isoformat(),
        "dias": str(dias_total),
        "granularidade": granularidade,
    }


def _mediana(valores: list[float]) -> float | None:
    if not valores:
        return None
    s = sorted(valores)
    n = len(s)
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2.0


def _div(num: float | None, den: float | None, casas: int = 2) -> float | None:
    if num is None or den is None or den == 0:
        return None
    return round(num / den, casas)


def _pct(n: float | None, base: float | None, casas: int = 1) -> float | None:
    if n is None or base is None or base <= 0:
        return None
    return round(100.0 * n / base, casas)


def _fmt_brl(v: float | None) -> str:
    if v is None:
        return "sem dado"
    sinal = "-" if v < 0 else ""
    abs_v = abs(v)
    inteiro, frac = f"{abs_v:,.2f}".split(".")
    inteiro = inteiro.replace(",", ".")
    return f"{sinal}R$ {inteiro},{frac}"


def _fmt_roi(v: float | None) -> str:
    if v is None:
        return "sem dado"
    return f"{v:.2f}".replace(".", ",") + "x"


def _fmt_data_br(iso: str | None) -> str:
    if not iso or len(iso) < 10:
        return "—"
    return f"{iso[8:10]}/{iso[5:7]}/{iso[0:4]}"


def _chave_cliente(r: dict[str, Any]) -> str:
    cli = str(r.get("cliente") or "").strip().lower()
    if cli:
        return cli
    return f"venda:{r.get('id')}"


def receitas_validas(receitas: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], dict[str, int]]:
    """Filtra receitas confirmadas reais e contabiliza excluídos (simulado, equipe, estornado, pendente)."""
    validas = []
    excluidos = {"simulado": 0, "equipe": 0, "estornado": 0, "pendente": 0}
    for r in receitas:
        if r.get("simulado"):
            excluidos["simulado"] += 1
        elif r.get("equipe"):
            excluidos["equipe"] += 1
        elif r.get("status") == "estornado":
            excluidos["estornado"] += 1
        elif r.get("status") == "pendente":
            excluidos["pendente"] += 1
        else:
            validas.append(r)
    return validas, excluidos


def calcular_gasto_periodo(
    custos_todos: list[dict[str, Any]],
    de: str,
    ate: str,
    config: dict[str, Any],
    meta_ads: dict[str, Any] | None = None,
    tokens_info: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Calcula o gasto do período por categoria sem inventar zeros quando falta fonte."""
    no_periodo = [
        c for c in custos_todos
        if c.get("status") != "estornado" and de <= c["data"] <= ate
    ]
    por_cat_manual: dict[str, list[dict[str, Any]]] = {k: [] for k in CATEGORIAS_CUSTO}
    for c in no_periodo:
        cat = c.get("categoria")
        if cat in por_cat_manual:
            por_cat_manual[cat].append(c)

    usd_brl = float(config.get("usd_brl") or 5.80)
    pendencias: list[str] = []
    tem_estimativa = False
    categorias: dict[str, dict[str, Any]] = {}

    # 1. Anúncios (Meta Ads real + lançamentos manuais de anúncios)
    an_manuais = por_cat_manual["anuncio"]
    an_manual_brl = round(sum(c["valor"] for c in an_manuais), 2) if an_manuais else None
    meta_brl = meta_ads.get("brl") if (meta_ads and meta_ads.get("configurado")) else None
    meta_erro = meta_ads.get("erro") if meta_ads else None

    if meta_ads and meta_ads.get("configurado") and meta_brl is None:
        pendencias.append(f"Meta Ads falhou ({meta_erro or 'sem resposta'})")
    elif not (meta_ads and meta_ads.get("configurado")) and not an_manuais:
        pendencias.append("Meta Ads não conectada e nenhum anúncio lançado no período")

    if meta_brl is not None and an_manual_brl is not None:
        an_total = round(meta_brl + an_manual_brl, 2)
        an_origem = "api+manual"
    elif meta_brl is not None:
        an_total = round(meta_brl, 2)
        an_origem = "api"
    elif an_manual_brl is not None:
        an_total = an_manual_brl
        an_origem = "manual"
    else:
        an_total = None
        an_origem = "sem_dado"

    an_estimado = any(c.get("origem") == "estimado" for c in an_manuais)
    if an_estimado:
        tem_estimativa = True
    categorias["anuncio"] = {
        "chave": "anuncio",
        "rotulo": ROTULOS_CATEGORIA["anuncio"],
        "brl": an_total,
        "manualBrl": an_manual_brl,
        "metaBrl": meta_brl,
        "itens": len(an_manuais),
        "origem": an_origem,
        "estimado": an_estimado,
        "cliquesMeta": meta_ads.get("cliques") if meta_ads else None,
        "impressoesMeta": meta_ads.get("impressoes") if meta_ads else None,
    }

    # 2. LLM & IA (separa estritamente API paga de tokens em assinatura fixa)
    llm_manuais = por_cat_manual["llm"]
    llm_manual_brl = round(sum(c["valor"] for c in llm_manuais), 2) if llm_manuais else None
    api_paga = (tokens_info or {}).get("apiPaga")
    api_usd = float(api_paga.get("custoUsd") or 0.0) if isinstance(api_paga, dict) else 0.0
    api_brl = round(api_usd * usd_brl, 2) if api_usd > 0 else None

    if tokens_info and tokens_info.get("status") == "erro":
        pendencias.append(f"tokens.symbiose.si indisponível ({tokens_info.get('erro')})")

    llm_estimado = any(c.get("origem") == "estimado" for c in llm_manuais) or (api_brl is not None)
    if llm_estimado:
        tem_estimativa = True

    if api_brl is not None and llm_manual_brl is not None:
        llm_total = round(api_brl + llm_manual_brl, 2)
        llm_origem = "api+manual"
    elif api_brl is not None:
        llm_total = api_brl
        llm_origem = "api"
    elif llm_manual_brl is not None:
        llm_total = llm_manual_brl
        llm_origem = "manual"
    else:
        llm_total = None
        llm_origem = "sem_dado"

    assinatura_fixa = (tokens_info or {}).get("assinaturaFixa")
    categorias["llm"] = {
        "chave": "llm",
        "rotulo": ROTULOS_CATEGORIA["llm"],
        "brl": llm_total,
        "manualBrl": llm_manual_brl,
        "apiPagaUsd": round(api_usd, 4) if api_paga is not None else None,
        "apiPagaBrl": api_brl,
        "itens": len(llm_manuais),
        "origem": llm_origem,
        "estimado": llm_estimado,
        "assinaturaFixa": assinatura_fixa,
        "tokensPeriodo": (tokens_info or {}).get("periodoRetornado"),
        "tokensNota": (tokens_info or {}).get("notaPeriodo"),
    }

    # 3. Demais categorias (variavel, fixo, compra_inicial)
    for cat in ("variavel", "fixo", "compra_inicial"):
        itens = por_cat_manual[cat]
        val = round(sum(c["valor"] for c in itens), 2) if itens else None
        est = any(c.get("origem") == "estimado" for c in itens)
        if est:
            tem_estimativa = True
        categorias[cat] = {
            "chave": cat,
            "rotulo": ROTULOS_CATEGORIA[cat],
            "brl": val,
            "itens": len(itens),
            "origem": "manual" if itens else "sem_dado",
            "estimado": est,
        }

    parcelas_todas = [categorias[k]["brl"] for k in CATEGORIAS_CUSTO if categorias[k]["brl"] is not None]
    parcelas_op = [categorias[k]["brl"] for k in ("anuncio", "llm", "variavel", "fixo") if categorias[k]["brl"] is not None]

    total = round(sum(parcelas_todas), 2) if parcelas_todas else None
    operacional = round(sum(parcelas_op), 2) if parcelas_op else None
    compras_iniciais = categorias["compra_inicial"]["brl"]
    completo = (total is not None) and (len(pendencias) == 0)

    return {
        "total": total,
        "operacional": operacional,
        "comprasIniciais": compras_iniciais,
        "completo": completo,
        "temEstimativa": tem_estimativa,
        "pendencias": pendencias,
        "itensNoPeriodo": len(no_periodo),
        "categorias": categorias,
    }


def calcular_retorno_periodo(
    receitas_todas: list[dict[str, Any]],
    de: str,
    ate: str,
) -> dict[str, Any]:
    """Calcula receita bruta, taxas, líquida e quebras por canal e tipo (excluindo simulados/equipe/estornados)."""
    no_periodo = [r for r in receitas_todas if de <= r["data"] <= ate]
    validas, excluidos = receitas_validas(no_periodo)

    bruto = round(sum(r["valorBruto"] for r in validas), 2)
    taxas = round(sum(r["taxa"] for r in validas), 2)
    liquido = round(sum(r["valorLiquido"] for r in validas), 2)
    vendas = len(validas)
    unidades = sum(int(r.get("unidades") or 1) for r in validas)

    por_canal = {}
    for c in CANAIS_RECEITA:
        sub = [r for r in validas if r["canal"] == c]
        b = round(sum(r["valorBruto"] for r in sub), 2)
        t = round(sum(r["taxa"] for r in sub), 2)
        l = round(sum(r["valorLiquido"] for r in sub), 2)
        por_canal[c] = {
            "canal": c,
            "rotulo": ROTULOS_CANAL.get(c, c),
            "vendas": len(sub),
            "unidades": sum(int(r.get("unidades") or 1) for r in sub),
            "bruto": b,
            "taxas": t,
            "liquido": l,
            "taxaEfetivaPct": _pct(t, b, 1),
        }

    por_tipo: dict[str, dict[str, Any]] = {}
    for r in validas:
        tp = r.get("tipo") or "loja"
        acc = por_tipo.setdefault(tp, {"tipo": tp, "vendas": 0, "unidades": 0, "bruto": 0.0, "taxas": 0.0, "liquido": 0.0})
        acc["vendas"] += 1
        acc["unidades"] += int(r.get("unidades") or 1)
        acc["bruto"] = round(acc["bruto"] + r["valorBruto"], 2)
        acc["taxas"] = round(acc["taxas"] + r["taxa"], 2)
        acc["liquido"] = round(acc["liquido"] + r["valorLiquido"], 2)

    return {
        "bruto": bruto,
        "taxas": taxas,
        "liquido": liquido,
        "vendas": vendas,
        "unidades": unidades,
        "tiqueteMedio": _div(liquido, vendas, 2) if vendas else None,
        "tiqueteMedioBruto": _div(bruto, vendas, 2) if vendas else None,
        "taxaEfetivaPct": _pct(taxas, bruto, 1),
        "porCanal": por_canal,
        "porTipo": list(por_tipo.values()),
        "excluidos": excluidos,
    }


def calcular_clientes_historico(
    receitas_todas: list[dict[str, Any]],
    de: str,
    ate: str,
    config: dict[str, Any],
    agora: float | None = None,
) -> dict[str, Any]:
    """LTV, novos clientes no período e permanência (com trava de 30 dias)."""
    validas, _ = receitas_validas(receitas_todas)
    hoje = hoje_brt(agora)
    minimo_dias = int(config.get("permanencia_dias") or 30)

    clientes: dict[str, list[tuple[str, float]]] = {}
    for r in validas:
        chave = _chave_cliente(r)
        clientes.setdefault(chave, []).append((r["data"], r["valorLiquido"]))

    primeiras = {k: min(d for d, _ in compras) for k, compras in clientes.items()}
    novos_no_periodo = sum(1 for d in primeiras.values() if de <= d <= ate)
    compradores_no_periodo = len({
        _chave_cliente(r) for r in validas if de <= r["data"] <= ate
    })

    total_clientes = len(clientes)
    pago_historico = round(sum(v for compras in clientes.values() for _, v in compras), 2)
    recompras = sum(1 for compras in clientes.values() if len(compras) > 1)
    desde = min(primeiras.values(), default=None)
    historico_dias = (hoje - dt.date.fromisoformat(desde)).days if desde else None

    ltv = {
        "brl": _div(pago_historico, total_clientes, 2) if total_clientes else None,
        "clientes": total_clientes,
        "pago": pago_historico,
        "recompras": recompras,
        "desde": desde,
        "historicoDias": historico_dias,
    }

    spans = []
    for k, compras in clientes.items():
        d0 = dt.date.fromisoformat(primeiras[k])
        d1 = dt.date.fromisoformat(max(d for d, _ in compras))
        spans.append(float((d1 - d0).days))

    pronta_em = (dt.date.fromisoformat(desde) + dt.timedelta(days=minimo_dias)).isoformat() if desde else None
    pronta = bool(pronta_em and hoje >= dt.date.fromisoformat(pronta_em))
    mediana_raw = _mediana(spans)
    permanencia = {
        "medianaDias": round(mediana_raw, 1) if (mediana_raw is not None and pronta) else None,
        "provisoriaDias": round(mediana_raw, 1) if mediana_raw is not None else None,
        "clientes": total_clientes,
        "voltaram": sum(1 for d in spans if d >= 1.0),
        "prontaEm": pronta_em,
        "pronta": pronta,
        "minimoDias": minimo_dias,
    }

    return {
        "novosNoPeriodo": novos_no_periodo,
        "compradoresNoPeriodo": compradores_no_periodo,
        "ltv": ltv,
        "permanencia": permanencia,
    }


def calcular_funil(
    funil_rows: list[dict[str, Any]],
    de: str,
    ate: str,
    periodo: str,
    gasto: dict[str, Any],
    compradores_reais: int,
    cac: float | None,
    metricas_web: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Funil de 5 etapas do The Last Arrow com custo por etapa e transparência de origem."""
    no_periodo = [f for f in funil_rows if de <= f["dia"] <= ate]
    por_etapa: dict[str, int] = {}
    origens: dict[str, str] = {}
    por_canal_funil: dict[str, dict[str, int]] = {"anuncio": {}, "organico": {}}

    for row in no_periodo:
        et = row["etapa"]
        cnt = int(row.get("contagem") or 0)
        por_etapa[et] = por_etapa.get(et, 0) + cnt
        origens[et] = row.get("origem") or "manual"
        canal = row.get("canal") or "organico"
        if canal in por_canal_funil:
            por_canal_funil[canal][et] = por_canal_funil[canal].get(et, 0) + cnt

    # Se não há lançamento manual de visitantes e metricas.symbiose.si tem a janela correspondente, usa arrow.symbiose.si
    janela_map = {"hoje": "24h", "7d": "7d", "30d": "30d"}
    if "visitantes" not in por_etapa and periodo in janela_map and metricas_web and metricas_web.get("encontrado"):
        w = (metricas_web.get("janelas") or {}).get(janela_map[periodo])
        if w is not None:
            por_etapa["visitantes"] = int(w.get("sessions") or w.get("pageviews") or 0)
            origens["visitantes"] = f"metricas.symbiose.si ({metricas_web.get('slug')})"

    # Compradores vem das receitas confirmadas reais (se houver), ou do funil manual
    if compradores_reais > 0:
        por_etapa["compradores"] = compradores_reais
        origens["compradores"] = "receitas"
    elif "compradores" not in por_etapa and any(k in por_etapa for k in ("visitantes", "demo_partidas", "wishlists", "checkout_loja")):
        por_etapa["compradores"] = 0
        origens["compradores"] = "receitas"

    anuncio_brl = (gasto["categorias"]["anuncio"] or {}).get("brl")
    topo_base = por_etapa.get("visitantes")
    anterior = None
    etapas_out = []

    formulas = {
        "visitantes": "anúncio ÷ visitantes",
        "demo_partidas": "anúncio ÷ jogadores da demo",
        "wishlists": "anúncio ÷ wishlists Steam",
        "checkout_loja": "anúncio ÷ cliques/checkout",
        "compradores": "CAC · gasto operacional ÷ novos clientes",
    }

    for chave, rotulo in ETAPAS_FUNIL:
        n = por_etapa.get(chave)
        if chave == "compradores":
            custo_etapa = cac
        else:
            custo_etapa = _div(anuncio_brl, n, 2) if (anuncio_brl is not None and n and n > 0) else None
        pct_inicio = _pct(n, topo_base, 1) if (n is not None and topo_base and topo_base > 0) else None
        pct_ant = _pct(n, anterior, 1) if (n is not None and anterior is not None and anterior > 0) else None
        etapas_out.append({
            "etapa": chave,
            "rotulo": rotulo,
            "n": n,
            "origem": origens.get(chave, "sem_dado"),
            "pctInicio": pct_inicio,
            "pctAnterior": pct_ant,
            "custo": custo_etapa,
            "formulaCusto": formulas[chave],
        })
        if n is not None:
            anterior = n

    return {
        "etapas": etapas_out,
        "temDados": any(e["n"] is not None for e in etapas_out),
        "porCanal": por_canal_funil,
    }


def calcular_serie(
    custos_todos: list[dict[str, Any]],
    receitas_todas: list[dict[str, Any]],
    de: str,
    ate: str,
    granularidade: str,
    meta_ads: dict[str, Any] | None = None,
) -> list[dict[str, Any]]:
    """Série cronológica (esquerda -> direita) por dia ou por mês (longo prazo)."""
    d0, d1 = dt.date.fromisoformat(de), dt.date.fromisoformat(ate)
    custos_ativos = [c for c in custos_todos if c.get("status") != "estornado" and de <= c["data"] <= ate]
    rec_validas, _ = receitas_validas([r for r in receitas_todas if de <= r["data"] <= ate])
    meta_por_dia = {x["dia"]: x["brl"] for x in (meta_ads or {}).get("porDia") or []}
    tem_algum_custo = bool(custos_ativos) or (meta_ads is not None and meta_ads.get("brl") is not None)

    buckets: list[tuple[str, str]] = []
    if granularidade == "mes":
        ano, mes = d0.year, d0.month
        while (ano, mes) <= (d1.year, d1.month):
            chave = f"{ano:04d}-{mes:02d}"
            rotulo = f"{MESES_PT[mes]}/{str(ano)[2:]}"
            buckets.append((chave, rotulo))
            if mes == 12:
                ano, mes = ano + 1, 1
            else:
                mes += 1
    else:
        cur = d0
        while cur <= d1:
            iso = cur.isoformat()
            buckets.append((iso, f"{iso[8:10]}/{iso[5:7]}"))
            cur += dt.timedelta(days=1)

    custo_map: dict[str, dict[str, float]] = {}
    for c in custos_ativos:
        k = c["data"][:7] if granularidade == "mes" else c["data"]
        acc = custo_map.setdefault(k, {cat: 0.0 for cat in CATEGORIAS_CUSTO})
        if c["categoria"] in acc:
            acc[c["categoria"]] = round(acc[c["categoria"]] + c["valor"], 2)

    for dia_m, brl_m in meta_por_dia.items():
        if de <= dia_m <= ate:
            k = dia_m[:7] if granularidade == "mes" else dia_m
            acc = custo_map.setdefault(k, {cat: 0.0 for cat in CATEGORIAS_CUSTO})
            acc["anuncio"] = round(acc["anuncio"] + float(brl_m or 0.0), 2)

    rec_map: dict[str, dict[str, Any]] = {}
    for r in rec_validas:
        k = r["data"][:7] if granularidade == "mes" else r["data"]
        acc = rec_map.setdefault(k, {"liquido": 0.0, "bruto": 0.0, "vendas": 0})
        acc["liquido"] = round(acc["liquido"] + r["valorLiquido"], 2)
        acc["bruto"] = round(acc["bruto"] + r["valorBruto"], 2)
        acc["vendas"] += 1

    saida = []
    for chave, rotulo in buckets:
        cm = custo_map.get(chave)
        rm = rec_map.get(chave, {"liquido": 0.0, "bruto": 0.0, "vendas": 0})
        if tem_algum_custo:
            an = cm["anuncio"] if cm else 0.0
            llm = cm["llm"] if cm else 0.0
            var = cm["variavel"] if cm else 0.0
            fix = cm["fixo"] if cm else 0.0
            ini = cm["compra_inicial"] if cm else 0.0
            gasto_tot = round(an + llm + var + fix + ini, 2)
            lucro = round(rm["liquido"] - gasto_tot, 2)
        else:
            an = llm = var = fix = ini = gasto_tot = lucro = None
        saida.append({
            "chave": chave,
            "rotulo": rotulo,
            "gasto": gasto_tot,
            "anuncio": an,
            "llm": llm,
            "variavel": var,
            "fixo": fix,
            "compraInicial": ini,
            "retornoLiquido": rm["liquido"],
            "retornoBruto": rm["bruto"],
            "vendas": rm["vendas"],
            "lucro": lucro,
        })
    return saida


def calcular_payback(
    custos_todos: list[dict[str, Any]],
    receitas_todas: list[dict[str, Any]],
    config: dict[str, Any],
    primeira_data: str | None,
    meta_ads_total: dict[str, Any] | None = None,
    tokens_total: dict[str, Any] | None = None,
    agora: float | None = None,
) -> dict[str, Any]:
    """Payback / Breakeven acumulado de todo o histórico (inclui compras iniciais)."""
    hoje_iso = hoje_brt(agora).isoformat()
    de_hist = primeira_data or hoje_iso
    gasto = calcular_gasto_periodo(custos_todos, de_hist, hoje_iso, config, meta_ads_total, tokens_total)
    ret = calcular_retorno_periodo(receitas_todas, de_hist, hoje_iso)
    g_tot = gasto["total"]
    saldo = round(ret["liquido"] - g_tot, 2) if g_tot is not None else None
    rec_pct = _pct(ret["liquido"], g_tot, 1) if (g_tot is not None and g_tot > 0) else None
    falta = round(max(0.0, g_tot - ret["liquido"]), 2) if g_tot is not None else None
    pagou_se = (saldo >= 0) if (saldo is not None and g_tot and g_tot > 0) else None
    roi_tot = _div(ret["liquido"], g_tot, 2) if (g_tot is not None and g_tot > 0) else None

    return {
        "desde": primeira_data,
        "ate": hoje_iso,
        "gastoTotal": g_tot,
        "comprasIniciais": gasto["comprasIniciais"],
        "gastoOperacional": gasto["operacional"],
        "retornoBruto": ret["bruto"],
        "retornoLiquido": ret["liquido"],
        "vendas": ret["vendas"],
        "saldo": saldo,
        "roi": roi_tot,
        "recuperadoPct": rec_pct,
        "faltaParaBreakeven": falta,
        "pagouSe": pagou_se,
    }


def montar_frases_resumo(
    gasto: dict[str, Any],
    retorno: dict[str, Any],
    roi: dict[str, Any],
    cac: float | None,
    teto_cac: float | None,
    novos_clientes: int,
    ltv: dict[str, Any],
    payback: dict[str, Any],
    periodo_rotulo: str,
) -> list[str]:
    """4 a 6 frases curtas determinísticas, omitindo parcelas sem dado."""
    frases: list[str] = []

    if gasto["total"] is None:
        frases.append(
            f"Em {periodo_rotulo}, ainda não há gasto registrado no painel (sem dado para calcular ROI)."
        )
    else:
        partes = []
        for cat in CATEGORIAS_CUSTO:
            c = gasto["categorias"][cat]
            if c["brl"] is not None and c["brl"] > 0:
                sel = " (estimado)" if c["estimado"] else ""
                partes.append(f"{_fmt_brl(c['brl'])} em {c['rotulo'].lower()}{sel}")
        detalhe = f" ({', '.join(partes)})" if partes else ""
        frases.append(f"Gasto confirmado de **{_fmt_brl(gasto['total'])}** em {periodo_rotulo}{detalhe}.")

    if retorno["vendas"] > 0:
        taxa_txt = f", já descontando {_fmt_brl(retorno['taxas'])} de taxas de loja/gateway" if retorno["taxas"] > 0 else ""
        frases.append(
            f"**{retorno['vendas']}** {'venda confirmada' if retorno['vendas'] == 1 else 'vendas confirmadas'} "
            f"({retorno['unidades']} {'cópia' if retorno['unidades'] == 1 else 'cópias'}) somando "
            f"**{_fmt_brl(retorno['liquido'])}** líquidos{taxa_txt} (tíquete médio {_fmt_brl(retorno['tiqueteMedio'])})."
        )
    else:
        frases.append(f"Nenhuma venda confirmada em {periodo_rotulo} (receita líquida R$ 0,00).")

    if roi["valor"] is not None:
        teto_txt = f" Teto saudável de CAC: **{_fmt_brl(teto_cac)}**." if teto_cac is not None else ""
        status_meta = "acima da meta" if roi["bateu"] else "abaixo da meta"
        frases.append(
            f"ROI de **{_fmt_roi(roi['valor'])}** ({status_meta} {_fmt_roi(roi['meta'])}): "
            f"cada R$ 1 gasto voltou **{_fmt_brl(roi['valor'])}** líquidos.{teto_txt}"
        )

    if novos_clientes > 0 and cac is not None:
        frases.append(
            f"**{novos_clientes}** {'novo comprador' if novos_clientes == 1 else 'novos compradores'} no período, "
            f"com CAC de **{_fmt_brl(cac)}**."
        )
    elif ltv["brl"] is not None:
        frases.append(
            f"No histórico completo ({ltv['clientes']} {'comprador' if ltv['clientes'] == 1 else 'compradores'}), "
            f"o LTV médio é de **{_fmt_brl(ltv['brl'])}** ({ltv['recompras']} {'recompra' if ltv['recompras'] == 1 else 'recompras'})."
        )

    llm_ass = (gasto["categorias"]["llm"] or {}).get("assinaturaFixa")
    if isinstance(llm_ass, dict) and (llm_ass.get("total") or 0) > 0:
        milhoes = llm_ass["total"] / 1_000_000
        frases.append(
            f"Desenvolvimento com IA usou **{milhoes:.1f}M tokens** em assinatura fixa "
            f"(CLIs diretos via tokens.symbiose.si — mantido fora do caixa real)."
        )

    if payback["gastoTotal"] is not None and payback["gastoTotal"] > 0:
        if payback["pagouSe"]:
            frases.append(
                f"No acumulado total desde {_fmt_data_br(payback['desde'])}, o projeto **já se pagou** "
                f"com saldo positivo de **{_fmt_brl(payback['saldo'])}** ({payback['recuperadoPct']}% recuperado)."
            )
        else:
            frases.append(
                f"No acumulado total desde {_fmt_data_br(payback['desde'])}, "
                f"**{payback['recuperadoPct'] or 0:.1f}%** do investimento foi recuperado — "
                f"faltam **{_fmt_brl(payback['faltaParaBreakeven'])}** líquidos para empatar."
            )

    return frases[:6]


def montar_resumo(
    custos_todos: list[dict[str, Any]],
    receitas_todas: list[dict[str, Any]],
    funil_rows: list[dict[str, Any]],
    config: dict[str, Any],
    periodo: str = "30d",
    de: str | None = None,
    ate: str | None = None,
    mes: str | None = None,
    primeira_data: str | None = None,
    meta_ads_por_horizonte: dict[str, dict[str, Any]] | None = None,
    tokens_por_horizonte: dict[str, dict[str, Any]] | None = None,
    metricas_web: dict[str, Any] | None = None,
    agora: float | None = None,
) -> dict[str, Any]:
    """Monta o payload completo da API `/api/resumo`."""
    agora = time.time() if agora is None else agora
    meta_map = meta_ads_por_horizonte or {}
    tok_map = tokens_por_horizonte or {}

    janela = resolver_periodo(periodo, de, ate, mes, primeira_data, agora)
    p_id, d0, d1, gran = janela["periodo"], janela["de"], janela["ate"], janela["granularidade"]
    meta_roi = float(config.get("meta_roi") or 2.0)

    # Mapeia qual snapshot de tokens corresponde ao período selecionado
    tok_key = {"hoje": "today", "7d": "7d", "30d": "30d", "mes": "30d", "total": "all", "livre": "all"}.get(p_id)
    tok_atual = tok_map.get(tok_key) if tok_key else None
    meta_atual = meta_map.get("atual")

    gasto = calcular_gasto_periodo(custos_todos, d0, d1, config, meta_atual, tok_atual)
    retorno = calcular_retorno_periodo(receitas_todas, d0, d1)
    cli = calcular_clientes_historico(receitas_todas, d0, d1, config, agora)

    lucro = round(retorno["liquido"] - gasto["total"], 2) if gasto["total"] is not None else None
    roi_val = _div(retorno["liquido"], gasto["total"], 2) if (gasto["total"] is not None and gasto["total"] > 0) else None
    roi = {
        "valor": roi_val,
        "meta": meta_roi,
        "bateu": bool(roi_val is not None and roi_val >= meta_roi),
        "progressoPct": max(0, min(100, round(100 * roi_val / meta_roi))) if (roi_val is not None and meta_roi > 0) else None,
        "retorno": retorno["liquido"],
        "gasto": gasto["total"],
    }

    cac_base = gasto["operacional"] if gasto["operacional"] is not None else gasto["total"]
    cac = _div(cac_base, cli["novosNoPeriodo"], 2) if cli["novosNoPeriodo"] > 0 else None
    cac_com_iniciais = _div(gasto["total"], cli["novosNoPeriodo"], 2) if cli["novosNoPeriodo"] > 0 else None
    teto_cac = _div(cli["ltv"]["brl"], meta_roi, 2) if cli["ltv"]["brl"] is not None else None

    funil = calcular_funil(
        funil_rows, d0, d1, p_id, gasto, cli["compradoresNoPeriodo"], cac, metricas_web
    )
    serie = calcular_serie(custos_todos, receitas_todas, d0, d1, gran, meta_atual)
    payback = calcular_payback(
        custos_todos, receitas_todas, config, primeira_data,
        meta_map.get("total"), tok_map.get("all"), agora,
    )

    # Pulso multiescala: Hoje · 7 dias · 30 dias · Total acumulado
    pulso = []
    for h_id, h_rotulo, tok_h in (
        ("hoje", "Hoje", "today"),
        ("7d", "7 dias", "7d"),
        ("30d", "30 dias", "30d"),
        ("total", "Total acumulado", "all"),
    ):
        jh = resolver_periodo(h_id, None, None, None, primeira_data, agora)
        gh = calcular_gasto_periodo(custos_todos, jh["de"], jh["ate"], config, meta_map.get(h_id), tok_map.get(tok_h))
        rh = calcular_retorno_periodo(receitas_todas, jh["de"], jh["ate"])
        lh = round(rh["liquido"] - gh["total"], 2) if gh["total"] is not None else None
        roih = _div(rh["liquido"], gh["total"], 2) if (gh["total"] is not None and gh["total"] > 0) else None
        pulso.append({
            "id": h_id,
            "rotulo": h_rotulo,
            "de": jh["de"],
            "ate": jh["ate"],
            "gasto": gh["total"],
            "retornoLiquido": rh["liquido"],
            "lucro": lh,
            "roi": roih,
            "bateuMeta": bool(roih is not None and roih >= meta_roi),
            "vendas": rh["vendas"],
            "completo": gh["completo"],
        })

    rotulos_periodo = {
        "hoje": "hoje",
        "ontem": "ontem",
        "7d": "os últimos 7 dias",
        "30d": "os últimos 30 dias",
        "mes": "o mês selecionado",
        "total": "o total acumulado",
        "livre": f"{_fmt_data_br(d0)} a {_fmt_data_br(d1)}",
    }
    frases = montar_frases_resumo(
        gasto, retorno, roi, cac, teto_cac, cli["novosNoPeriodo"], cli["ltv"], payback,
        rotulos_periodo.get(p_id, p_id),
    )

    return {
        "geradoEm": agora,
        "fuso": "America/Sao_Paulo",
        "produto": {
            "nome": config.get("produto_nome") or "The Last Arrow",
            "subtitulo": config.get("produto_subtitulo") or "",
        },
        "periodo": janela,
        "config": config,
        "kpis": {
            "roi": roi,
            "lucroLiquido": lucro,
            "gastoTotal": gasto["total"],
            "retornoLiquido": retorno["liquido"],
            "cac": cac,
            "cacComIniciais": cac_com_iniciais,
            "tetoCac": teto_cac,
            "novosClientes": cli["novosNoPeriodo"],
            "ltv": cli["ltv"],
            "permanencia": cli["permanencia"],
        },
        "pulso": pulso,
        "payback": payback,
        "gasto": gasto,
        "retorno": retorno,
        "funil": funil,
        "serie": serie,
        "resumoFrases": frases,
        "metricasWeb": metricas_web,
        "tokens": tok_atual,
    }
