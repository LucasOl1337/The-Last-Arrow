"""Conectores externos fail-soft com cache em disco para o Painel de ROI — The Last Arrow.

Fontes suportadas (todas somente leitura externa, segredos apenas por env):
1. tokens.symbiose.si/api/overview: consumo de LLM/tokens do desenvolvimento
   (`Projects/The-Last-Arrow*` e `Projects/the-last-arrow-web`), separando:
   - Custo API pago (chaves de router com cobrança em USD)
   - Tokens em assinatura fixa (CLIs diretos agy/claude-code/codex) — nunca misturado ao caixa real
2. Meta Ads Graph API (META_ADS_ACCESS_TOKEN + META_AD_ACCOUNT_ID): spend real diário
3. metricas.symbiose.si/api/dashboard (slugs `arrow,the-last-arrow`): visitas/sessões
   da demo web arrow.symbiose.si (24h / 7d / 30d)
"""
from __future__ import annotations

import datetime as dt
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

FUSO_OFFSET = dt.timezone(dt.timedelta(hours=-3))
TOKENS_CACHE_TTL_S = 300
METRICAS_CACHE_TTL_S = 300
META_CACHE_TTL_S = 900
META_DIA_FECHADO_S = 3600

TOKENS_PROJETO_PADRAO = ("the-last-arrow", "the last arrow")
METRICAS_SLUGS_PADRAO = ("arrow", "the-last-arrow")


class FonteFora(Exception):
    """Falha externa não-fatal (rede, credencial ausente ou status HTTP inválido)."""


def _fuso():
    try:
        from zoneinfo import ZoneInfo
        return ZoneInfo("America/Sao_Paulo")
    except Exception:
        return FUSO_OFFSET


def _http_json(url: str, headers: dict[str, str] | None = None, timeout: int = 12) -> dict[str, Any]:
    req_headers = {"Accept": "application/json", "User-Agent": "painel-roi-the-last-arrow/1.0"}
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, headers=req_headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            data = json.loads(raw or "{}")
            return data if isinstance(data, dict) else {"data": data}
    except urllib.error.HTTPError as exc:
        body = ""
        try:
            body = exc.read().decode("utf-8", errors="replace")[:200]
        except Exception:
            pass
        raise FonteFora(f"HTTP {exc.code}: {body or exc.reason}") from None
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
        raise FonteFora(f"indisponível ({exc.__class__.__name__})") from None


def _ler_cache(caminho: Path) -> dict[str, Any]:
    try:
        dados = json.loads(caminho.read_text(encoding="utf-8"))
        return dados if isinstance(dados, dict) else {}
    except (OSError, ValueError):
        return {}


def _gravar_cache(caminho: Path, dados: dict[str, Any]) -> None:
    try:
        caminho.parent.mkdir(parents=True, exist_ok=True)
        tmp = caminho.with_suffix(caminho.suffix + ".tmp")
        tmp.write_text(json.dumps(dados, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(caminho)
    except OSError:
        pass


def _combina_projeto_tla(texto: str, filtros: tuple[str, ...]) -> bool:
    baixo = str(texto or "").lower()
    return any(f in baixo for f in filtros)


# ---------- 1. Conector tokens.symbiose.si ----------


class ConectorTokens:
    """Lê https://tokens.symbiose.si/api/overview para os períodos today, 7d, 30d e all."""

    def __init__(
        self,
        cache_dir: Path,
        base_url: str | None = None,
        filtros: tuple[str, ...] | None = None,
        fetcher=_http_json,
    ):
        self.cache_arq = Path(cache_dir) / "tokens-symbiose.json"
        self.base_url = (base_url or os.environ.get("TOKENS_API_URL") or "https://tokens.symbiose.si/api/overview").rstrip("/")
        env_filtros = os.environ.get("TOKENS_PROJECT_MATCH", "").strip()
        if filtros is not None:
            self.filtros = tuple(f.lower() for f in filtros if f)
        elif env_filtros:
            self.filtros = tuple(x.strip().lower() for x in env_filtros.split(",") if x.strip())
        else:
            self.filtros = TOKENS_PROJETO_PADRAO
        self.fetcher = fetcher

    def _extrair(self, bruto: dict[str, Any], periodo_pedido: str) -> dict[str, Any]:
        periodo_retornado = str(bruto.get("period") or periodo_pedido)
        diretos = []
        tokens_assinatura = {
            "prompt": 0,
            "cached": 0,
            "uncached": 0,
            "completion": 0,
            "total": 0,
            "sessoes": 0,
            "turnos": 0,
        }
        for item in bruto.get("direct_projects") or []:
            alvo = f"{item.get('project', '')} {item.get('cwd', '')}"
            if not _combina_projeto_tla(alvo, self.filtros):
                continue
            diretos.append({
                "projeto": item.get("project") or "",
                "cwd": item.get("cwd") or "",
                "cli": item.get("cli_label") or item.get("cli") or "",
                "maquina": item.get("machine_label") or item.get("machine") or "",
                "sessoes": int(item.get("sessions") or 0),
                "turnos": int(item.get("turns") or 0),
                "promptTokens": int(item.get("prompt_tokens") or 0),
                "cachedTokens": int(item.get("cached_tokens") or 0),
                "uncachedTokens": int(item.get("uncached_tokens") or 0),
                "completionTokens": int(item.get("completion_tokens") or 0),
                "totalTokens": int(item.get("total_tokens") or 0),
                "cachePct": item.get("cache_pct"),
                "ultimoBrt": item.get("last_brt") or "",
                "ultimoTs": item.get("last_ts"),
            })
            tokens_assinatura["prompt"] += int(item.get("prompt_tokens") or 0)
            tokens_assinatura["cached"] += int(item.get("cached_tokens") or 0)
            tokens_assinatura["uncached"] += int(item.get("uncached_tokens") or 0)
            tokens_assinatura["completion"] += int(item.get("completion_tokens") or 0)
            tokens_assinatura["total"] += int(item.get("total_tokens") or 0)
            tokens_assinatura["sessoes"] += int(item.get("sessions") or 0)
            tokens_assinatura["turnos"] += int(item.get("turns") or 0)

        api_consumidores = []
        api_custo_usd = 0.0
        api_tokens = 0
        api_requisicoes = 0
        for c in bruto.get("consumers") or []:
            alvo = f"{c.get('name', '')} {c.get('label', '')} {c.get('description', '')}"
            if not _combina_projeto_tla(alvo, self.filtros):
                continue
            custo_usd = float(c.get("cost") or 0.0)
            api_custo_usd += custo_usd
            api_tokens += int(c.get("total_tokens") or 0)
            api_requisicoes += int(c.get("requests") or 0)
            api_consumidores.append({
                "nome": c.get("label") or c.get("name") or "",
                "roteador": c.get("router") or "",
                "requisicoes": int(c.get("requests") or 0),
                "totalTokens": int(c.get("total_tokens") or 0),
                "custoUsd": round(custo_usd, 4),
            })

        # Referência estimada (NUNCA entra no caixa real): ~US$ 3/1M uncached input, ~US$ 0.30/1M cached, ~US$ 15/1M output
        eq_usd = (
            (tokens_assinatura["uncached"] / 1_000_000) * 3.0
            + (tokens_assinatura["cached"] / 1_000_000) * 0.30
            + (tokens_assinatura["completion"] / 1_000_000) * 15.0
        )

        nota_periodo = None
        if periodo_pedido == "all" and periodo_retornado != "all":
            nota_periodo = f"Endpoint tokens.symbiose.si devolveu janela '{periodo_retornado}' (janela 'all' ainda não exposta pela API)."

        return {
            "periodoPedido": periodo_pedido,
            "periodoRetornado": periodo_retornado,
            "notaPeriodo": nota_periodo,
            "geradoBrt": bruto.get("generated_brt"),
            "apiPaga": {
                "custoUsd": round(api_custo_usd, 4),
                "tokens": api_tokens,
                "requisicoes": api_requisicoes,
                "consumidores": api_consumidores,
            },
            "assinaturaFixa": {
                **tokens_assinatura,
                "equivalenteApiUsdEstimado": round(eq_usd, 2),
                "projetos": diretos,
            },
        }

    def consultar(self, periodo: str = "30d", forcar: bool = False, agora: float | None = None) -> dict[str, Any]:
        agora = time.time() if agora is None else agora
        if periodo not in ("today", "7d", "30d", "all"):
            periodo = "30d"
        cache = _ler_cache(self.cache_arq)
        entry = (cache.get("periodos") or {}).get(periodo)
        if not forcar and entry and (agora - float(entry.get("atualizadoEm") or 0)) < TOKENS_CACHE_TTL_S:
            return {**entry["dados"], "status": "ok", "cache": True, "atualizadoEm": entry["atualizadoEm"], "erro": None}

        try:
            url = f"{self.base_url}?{urllib.parse.urlencode({'period': periodo})}"
            bruto = self.fetcher(url)
            # Se pediu 'all' mas o servidor remoto caiu para 'today', buscamos '30d' (maior janela real disponível)
            if periodo == "all" and str(bruto.get("period") or "") == "today":
                bruto = self.fetcher(f"{self.base_url}?period=30d")
            dados = self._extrair(bruto, periodo)
            cache.setdefault("periodos", {})[periodo] = {"atualizadoEm": agora, "dados": dados}
            cache["ultimaSincronizacao"] = agora
            cache["ultimoErro"] = None
            _gravar_cache(self.cache_arq, cache)
            return {**dados, "status": "ok", "cache": False, "atualizadoEm": agora, "erro": None}
        except FonteFora as exc:
            cache["ultimoErro"] = str(exc)
            _gravar_cache(self.cache_arq, cache)
            if entry:
                return {**entry["dados"], "status": "cache_antigo", "cache": True,
                        "atualizadoEm": entry["atualizadoEm"], "erro": str(exc)}
            return {
                "periodoPedido": periodo,
                "periodoRetornado": None,
                "notaPeriodo": None,
                "geradoBrt": None,
                "apiPaga": None,
                "assinaturaFixa": None,
                "status": "erro",
                "cache": False,
                "atualizadoEm": None,
                "erro": str(exc),
            }

    def status_resumo(self) -> dict[str, Any]:
        cache = _ler_cache(self.cache_arq)
        periodos = cache.get("periodos") or {}
        d30 = (periodos.get("30d") or {}).get("dados")
        return {
            "id": "tokens_symbiose",
            "nome": "Tokens & LLM (tokens.symbiose.si)",
            "configurado": True,
            "status": "ok" if periodos and not cache.get("ultimoErro") else ("cache_antigo" if periodos else ("erro" if cache.get("ultimoErro") else "aguardando")),
            "url": self.base_url,
            "filtros": list(self.filtros),
            "ultimaSincronizacao": cache.get("ultimaSincronizacao"),
            "erro": cache.get("ultimoErro"),
            "resumo30d": {
                "tokensAssinatura": (d30.get("assinaturaFixa") or {}).get("total") if d30 else None,
                "custoApiUsd": (d30.get("apiPaga") or {}).get("custoUsd") if d30 else None,
            } if d30 else None,
            "observacao": "Separa custo API pago (caixa real) de tokens em assinatura fixa (CLIs diretos, fora do gasto real).",
        }


# ---------- 2. Conector Meta Ads Graph API ----------


class ConectorMetaAds:
    """Spend real por dia na Meta Ads Graph API (somente leitura, fail-soft, cache em disco)."""

    def __init__(self, cache_dir: Path, fetcher=_http_json):
        self.cache_arq = Path(cache_dir) / "meta-ads.json"
        self.fetcher = fetcher

    def _credenciais(self) -> tuple[str, str, str, str]:
        token = os.environ.get("META_ADS_ACCESS_TOKEN", "").strip()
        conta = os.environ.get("META_AD_ACCOUNT_ID", "").strip()
        if conta and not conta.startswith("act_"):
            conta = f"act_{conta}"
        versao = os.environ.get("META_ADS_API_VERSION", "v21.0").strip() or "v21.0"
        filtro = os.environ.get("META_ADS_CAMPAIGN_FILTER", "").strip()
        return token, conta, versao, filtro

    def configurado(self) -> bool:
        token, conta, _, _ = self._credenciais()
        return bool(token and conta)

    def _buscar_rede(self, de: str, ate: str) -> dict[str, dict[str, Any]]:
        token, conta, versao, filtro = self._credenciais()
        if not token or not conta:
            raise FonteFora("META_ADS_ACCESS_TOKEN ou META_AD_ACCOUNT_ID não configurado")
        base = os.environ.get("META_ADS_GRAPH_BASE", "https://graph.facebook.com").rstrip("/")
        params = {
            "level": "campaign" if filtro else "account",
            "time_increment": "1",
            "fields": "campaign_name,date_start,spend,impressions,clicks",
            "time_range": json.dumps({"since": de, "until": ate}),
            "limit": "500",
        }
        url = f"{base}/{versao}/{conta}/insights?{urllib.parse.urlencode(params)}"
        filtro_re = re.compile(filtro, re.I) if filtro else None
        por_dia: dict[str, dict[str, Any]] = {}
        while url:
            corpo = self.fetcher(url, {"Authorization": f"Bearer {token}"})
            for linha in corpo.get("data") or []:
                nome = str(linha.get("campaign_name") or "")
                if filtro_re and not filtro_re.search(nome):
                    continue
                dia = str(linha.get("date_start") or "")
                if not dia:
                    continue
                acc = por_dia.setdefault(dia, {"brl": 0.0, "impressoes": 0, "cliques": 0})
                acc["brl"] = round(acc["brl"] + float(linha.get("spend") or 0.0), 2)
                acc["impressoes"] += int(float(linha.get("impressions") or 0))
                acc["cliques"] += int(float(linha.get("clicks") or 0))
            url = ((corpo.get("paging") or {}).get("next")) or ""
        return por_dia

    def consultar(self, de: str, ate: str, forcar: bool = False, agora: float | None = None) -> dict[str, Any]:
        agora = time.time() if agora is None else agora
        if not self.configurado():
            return {
                "configurado": False,
                "status": "nao_configurado",
                "brl": None,
                "cliques": None,
                "impressoes": None,
                "porDia": [],
                "faltamDias": [],
                "atualizadoEm": None,
                "erro": "META_ADS_ACCESS_TOKEN e META_AD_ACCOUNT_ID não definidos no ambiente",
            }

        fuso = _fuso()
        cache = _ler_cache(self.cache_arq)
        dias_cache: dict[str, Any] = cache.setdefault("dias", {})
        d0, d1 = dt.date.fromisoformat(de), dt.date.fromisoformat(ate)
        pedidos = []
        cur = d0
        while cur <= d1:
            iso = cur.isoformat()
            c = dias_cache.get(iso)
            fim_dia = dt.datetime.combine(cur + dt.timedelta(days=1), dt.time.min, tzinfo=fuso).timestamp()
            ini_dia = dt.datetime.combine(cur, dt.time.min, tzinfo=fuso).timestamp()
            fechado = c and float(c.get("em") or 0) >= fim_dia + META_DIA_FECHADO_S
            fresco = c and (agora - float(c.get("em") or 0)) < META_CACHE_TTL_S
            if ini_dia <= agora and (forcar or (not fechado and not fresco)):
                pedidos.append(iso)
            cur += dt.timedelta(days=1)

        erro = None
        if pedidos:
            try:
                novos = self._buscar_rede(pedidos[0], pedidos[-1])
                for iso in pedidos:
                    v = novos.get(iso, {"brl": 0.0, "impressoes": 0, "cliques": 0})
                    dias_cache[iso] = {
                        "brl": round(float(v["brl"]), 2),
                        "impressoes": int(v["impressoes"]),
                        "cliques": int(v["cliques"]),
                        "em": agora,
                    }
                cache["ultimaSincronizacao"] = agora
                cache["ultimoErro"] = None
                _gravar_cache(self.cache_arq, cache)
            except FonteFora as exc:
                erro = str(exc)
                cache["ultimoErro"] = erro
                _gravar_cache(self.cache_arq, cache)

        por_dia, faltam = [], []
        cur = d0
        while cur <= d1:
            iso = cur.isoformat()
            c = dias_cache.get(iso)
            ini_dia = dt.datetime.combine(cur, dt.time.min, tzinfo=fuso).timestamp()
            if c:
                por_dia.append({"dia": iso, "brl": c["brl"], "impressoes": c["impressoes"], "cliques": c["cliques"], "em": c["em"]})
            elif ini_dia <= agora:
                faltam.append(iso)
            cur += dt.timedelta(days=1)

        if faltam or (erro and not por_dia):
            return {
                "configurado": True,
                "status": "erro",
                "brl": None,
                "cliques": None,
                "impressoes": None,
                "porDia": por_dia,
                "faltamDias": faltam,
                "atualizadoEm": cache.get("ultimaSincronizacao"),
                "erro": erro or "sem dado para todos os dias do período",
            }
        return {
            "configurado": True,
            "status": "ok" if not erro else "cache_antigo",
            "brl": round(sum(x["brl"] for x in por_dia), 2),
            "cliques": sum(x["cliques"] for x in por_dia),
            "impressoes": sum(x["impressoes"] for x in por_dia),
            "porDia": por_dia,
            "faltamDias": [],
            "atualizadoEm": min((x["em"] for x in por_dia), default=cache.get("ultimaSincronizacao")),
            "erro": erro,
        }

    def status_resumo(self) -> dict[str, Any]:
        cfg = self.configurado()
        cache = _ler_cache(self.cache_arq)
        _, conta, _, filtro = self._credenciais()
        return {
            "id": "meta_ads",
            "nome": "Meta Ads (Graph API)",
            "configurado": cfg,
            "status": "nao_configurado" if not cfg else ("erro" if cache.get("ultimoErro") else ("ok" if cache.get("ultimaSincronizacao") else "aguardando")),
            "contaMascarada": (conta[:7] + "…" + conta[-3:]) if len(conta) > 10 else (conta if cfg else None),
            "filtroCampanha": filtro or None,
            "ultimaSincronizacao": cache.get("ultimaSincronizacao"),
            "erro": cache.get("ultimoErro") if cfg else "Defina META_ADS_ACCESS_TOKEN e META_AD_ACCOUNT_ID no .env para sincronizar spend real.",
            "observacao": "Sem Meta Ads ligada, o painel usa anúncios lançados na Tabela Geral ou exibe 'sem dado' (nunca inventa zero).",
        }


# ---------- 3. Conector metricas.symbiose.si ----------


class ConectorMetricas:
    """Lê visitas e sessões da demo web (arrow.symbiose.si) em https://metricas.symbiose.si/api/dashboard."""

    def __init__(self, cache_dir: Path, url: str | None = None, slugs: tuple[str, ...] | None = None, fetcher=_http_json):
        self.cache_arq = Path(cache_dir) / "metricas-symbiose.json"
        self.url = (url or os.environ.get("METRICAS_API_URL") or "https://metricas.symbiose.si/api/dashboard").strip()
        env_slugs = os.environ.get("METRICAS_PRODUCT_SLUGS", "").strip()
        if slugs is not None:
            self.slugs = tuple(s.lower() for s in slugs if s)
        elif env_slugs:
            self.slugs = tuple(x.strip().lower() for x in env_slugs.split(",") if x.strip())
        else:
            self.slugs = METRICAS_SLUGS_PADRAO
        self.fetcher = fetcher

    def _extrair(self, bruto: dict[str, Any]) -> dict[str, Any]:
        produtos = bruto.get("products") or []
        achado = None
        for slug in self.slugs:
            achado = next((p for p in produtos if str(p.get("slug") or "").lower() == slug), None)
            if achado:
                break
        if not achado:
            return {
                "encontrado": False,
                "slug": None,
                "nome": None,
                "url": None,
                "geradoBrt": bruto.get("generated_at_brt"),
                "janelas": {},
                "posthogOk": bool((bruto.get("sources") or {}).get("posthog_ok")),
            }
        janelas = {}
        for k in ("24h", "7d", "30d"):
            w = (achado.get("windows") or {}).get(k) or {}
            janelas[k] = {
                "pageviews": int(w.get("pageviews") or 0),
                "sessions": int(w.get("sessions") or 0),
                "errors": int(w.get("errors") or 0),
                "refs": w.get("refs") or {},
            }
        return {
            "encontrado": True,
            "slug": achado.get("slug"),
            "nome": achado.get("name"),
            "url": achado.get("url"),
            "geradoBrt": bruto.get("generated_at_brt"),
            "janelas": janelas,
            "posthogOk": bool((bruto.get("sources") or {}).get("posthog_ok")),
        }

    def consultar(self, forcar: bool = False, agora: float | None = None) -> dict[str, Any]:
        agora = time.time() if agora is None else agora
        cache = _ler_cache(self.cache_arq)
        if not forcar and cache.get("dados") and (agora - float(cache.get("ultimaSincronizacao") or 0)) < METRICAS_CACHE_TTL_S:
            return {**cache["dados"], "status": "ok", "cache": True, "atualizadoEm": cache["ultimaSincronizacao"], "erro": None}
        try:
            bruto = self.fetcher(self.url)
            dados = self._extrair(bruto)
            cache["dados"] = dados
            cache["ultimaSincronizacao"] = agora
            cache["ultimoErro"] = None
            _gravar_cache(self.cache_arq, cache)
            return {**dados, "status": "ok", "cache": False, "atualizadoEm": agora, "erro": None}
        except FonteFora as exc:
            cache["ultimoErro"] = str(exc)
            _gravar_cache(self.cache_arq, cache)
            if cache.get("dados"):
                return {**cache["dados"], "status": "cache_antigo", "cache": True,
                        "atualizadoEm": cache.get("ultimaSincronizacao"), "erro": str(exc)}
            return {
                "encontrado": False,
                "slug": None,
                "nome": None,
                "url": None,
                "geradoBrt": None,
                "janelas": {},
                "posthogOk": False,
                "status": "erro",
                "cache": False,
                "atualizadoEm": None,
                "erro": str(exc),
            }

    def status_resumo(self) -> dict[str, Any]:
        cache = _ler_cache(self.cache_arq)
        dados = cache.get("dados") or {}
        return {
            "id": "metricas_symbiose",
            "nome": "Métricas Web / PostHog (metricas.symbiose.si)",
            "configurado": True,
            "status": "ok" if dados.get("encontrado") and not cache.get("ultimoErro") else ("cache_antigo" if dados.get("encontrado") else ("erro" if cache.get("ultimoErro") else "aguardando")),
            "url": self.url,
            "slugEncontrado": dados.get("slug"),
            "slugsBuscados": list(self.slugs),
            "siteMonitorado": dados.get("url"),
            "ultimaSincronizacao": cache.get("ultimaSincronizacao"),
            "erro": cache.get("ultimoErro"),
            "janelas": dados.get("janelas") or {},
            "observacao": "Alimenta visitantes/sessões da demo web (arrow.symbiose.si) nas janelas Hoje, 7d e 30d quando não há lançamento manual do funil.",
        }
