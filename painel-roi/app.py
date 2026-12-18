#!/usr/bin/env python3
"""Servidor HTTP (stdlib puro) do Painel de ROI — The Last Arrow.

Uso:
    python3 app.py [--host 127.0.0.1] [--porta 8843] [--db roi.sqlite3]

Segurança:
- X-Robots-Tag: noindex, nofollow em todas as respostas
- Validação CSRF obrigatória (`X-Painel-ROI: 1`) em POST / PUT / DELETE
- Autenticação HTTP Basic opcional se `PAINEL_SENHA` estiver definida no ambiente
- Segredos (tokens Meta Ads, senha) nunca saem no HTML ou JSON
"""
from __future__ import annotations

import argparse
import base64
import hmac
import json
import os
import re
import sqlite3
import sys
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

RAIZ = Path(__file__).resolve().parent
if str(RAIZ) not in sys.path:
    sys.path.insert(0, str(RAIZ))

import connectors  # noqa: E402
import db as db_mod  # noqa: E402
import metrics  # noqa: E402

INDEX_HTML = RAIZ / "static" / "index.html"
CORPO_MAX_BYTES = 4 * 1024 * 1024  # 4 MB (CSV Steamworks grande)


def carregar_env(caminho: Path) -> None:
    """Carrega variáveis de um arquivo .env sem sobrescrever o ambiente existente."""
    if not caminho.is_file():
        return
    try:
        for linha in caminho.read_text(encoding="utf-8").splitlines():
            s = linha.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            k, v = s.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k and k not in os.environ:
                os.environ[k] = v
    except OSError:
        pass


class ContextoApp:
    """Dependências injetáveis do servidor (facilita testes isolados sem rede)."""

    def __init__(
        self,
        banco: db_mod.BancoROI,
        cache_dir: Path,
        tokens: connectors.ConectorTokens | None = None,
        meta_ads: connectors.ConectorMetaAds | None = None,
        metricas: connectors.ConectorMetricas | None = None,
        agora=time.time,
    ):
        self.banco = banco
        self.cache_dir = Path(cache_dir)
        self.tokens = tokens or connectors.ConectorTokens(self.cache_dir)
        self.meta_ads = meta_ads or connectors.ConectorMetaAds(self.cache_dir)
        self.metricas = metricas or connectors.ConectorMetricas(self.cache_dir)
        self.agora = agora

    def coletar_resumo(
        self,
        periodo: str = "30d",
        de: str | None = None,
        ate: str | None = None,
        mes: str | None = None,
    ) -> dict[str, Any]:
        ts = self.agora()
        cfg = self.banco.obter_config()
        custos = self.banco.listar_custos()
        receitas = self.banco.listar_receitas()
        funil = self.banco.listar_funil()
        primeira = self.banco.primeira_data_historica()

        janela = metrics.resolver_periodo(periodo, de, ate, mes, primeira, ts)

        # Tokens: consulta em cache (fail-soft) para os horizontes do pulso + período atual
        tokens_map = {
            "today": self.tokens.consultar("today", forcar=False, agora=ts),
            "7d": self.tokens.consultar("7d", forcar=False, agora=ts),
            "30d": self.tokens.consultar("30d", forcar=False, agora=ts),
            "all": self.tokens.consultar("all", forcar=False, agora=ts),
        }

        # Meta Ads: só consulta se configurado (evita trabalho desnecessário)
        meta_map: dict[str, dict[str, Any]] = {}
        if self.meta_ads.configurado():
            meta_map["atual"] = self.meta_ads.consultar(janela["de"], janela["ate"], agora=ts)
            for h in ("hoje", "7d", "30d", "total"):
                jh = metrics.resolver_periodo(h, None, None, None, primeira, ts)
                meta_map[h] = self.meta_ads.consultar(jh["de"], jh["ate"], agora=ts)
        else:
            st = self.meta_ads.consultar(janela["de"], janela["ate"], agora=ts)
            meta_map = {"atual": st, "hoje": st, "7d": st, "30d": st, "total": st}

        metricas_web = self.metricas.consultar(forcar=False, agora=ts)

        return metrics.montar_resumo(
            custos_todos=custos,
            receitas_todas=receitas,
            funil_rows=funil,
            config=cfg,
            periodo=periodo,
            de=de,
            ate=ate,
            mes=mes,
            primeira_data=primeira,
            meta_ads_por_horizonte=meta_map,
            tokens_por_horizonte=tokens_map,
            metricas_web=metricas_web,
            agora=ts,
        )

    def status_integracoes(self) -> dict[str, Any]:
        return {
            "geradoEm": self.agora(),
            "fontes": [
                self.tokens.status_resumo(),
                self.meta_ads.status_resumo(),
                self.metricas.status_resumo(),
                {
                    "id": "steamworks_csv",
                    "nome": "Steamworks / itch.io (Importação CSV)",
                    "configurado": True,
                    "status": "ok",
                    "ultimaSincronizacao": None,
                    "erro": None,
                    "observacao": "Aceita relatórios CSV do Steamworks (USD convertidos pela cotação do painel) ou CSV genérico em BRL, com deduplicação automática.",
                },
            ],
            "variaveisAmbiente": [
                {"nome": "META_ADS_ACCESS_TOKEN", "definida": bool(os.environ.get("META_ADS_ACCESS_TOKEN")), "obrigatoria": False, "uso": "Spend real da Meta Ads Graph API"},
                {"nome": "META_AD_ACCOUNT_ID", "definida": bool(os.environ.get("META_AD_ACCOUNT_ID")), "obrigatoria": False, "uso": "ID da conta de anúncios Meta (act_...)"},
                {"nome": "META_ADS_CAMPAIGN_FILTER", "definida": bool(os.environ.get("META_ADS_CAMPAIGN_FILTER")), "obrigatoria": False, "uso": "Regex opcional para filtrar campanhas do The Last Arrow"},
                {"nome": "TOKENS_API_URL", "definida": bool(os.environ.get("TOKENS_API_URL")), "obrigatoria": False, "uso": "Override da URL de tokens.symbiose.si"},
                {"nome": "METRICAS_API_URL", "definida": bool(os.environ.get("METRICAS_API_URL")), "obrigatoria": False, "uso": "Override da URL de metricas.symbiose.si"},
                {"nome": "PAINEL_SENHA", "definida": bool(os.environ.get("PAINEL_SENHA")), "obrigatoria": False, "uso": "Ativa HTTP Basic Auth (para exposição fora da tailnet)"},
            ],
        }

    def sincronizar_tudo(self) -> dict[str, Any]:
        ts = self.agora()
        resultados: dict[str, Any] = {}
        for p in ("today", "7d", "30d", "all"):
            r = self.tokens.consultar(p, forcar=True, agora=ts)
            resultados[f"tokens_{p}"] = {"status": r.get("status"), "erro": r.get("erro")}
        m = self.metricas.consultar(forcar=True, agora=ts)
        resultados["metricas"] = {"status": m.get("status"), "slug": m.get("slug"), "erro": m.get("erro")}
        if self.meta_ads.configurado():
            j = metrics.resolver_periodo("30d", agora=ts)
            ma = self.meta_ads.consultar(j["de"], j["ate"], forcar=True, agora=ts)
            resultados["meta_ads"] = {"status": ma.get("status"), "brl30d": ma.get("brl"), "erro": ma.get("erro")}
        else:
            resultados["meta_ads"] = {"status": "nao_configurado", "erro": None}
        return {"ok": True, "sincronizadoEm": ts, "resultados": resultados, "integracoes": self.status_integracoes()}


def criar_handler(ctx: ContextoApp):
    """Cria a classe HTTPRequestHandler ligada ao ContextoApp."""

    class PainelHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt: str, *args) -> None:  # pragma: no cover
            if os.environ.get("PAINEL_SILENCIOSO") == "1":
                return
            sys.stderr.write(f"[painel-roi] {self.address_string()} - {fmt % args}\n")

        def _headers_seguranca(self) -> None:
            self.send_header("X-Robots-Tag", "noindex, nofollow")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Referrer-Policy", "same-origin")
            self.send_header("Cache-Control", "no-store")

        def _enviar_bytes(self, status: int, corpo: bytes, tipo: str, extras: dict[str, str] | None = None) -> None:
            self.send_response(status)
            self._headers_seguranca()
            self.send_header("Content-Type", tipo)
            self.send_header("Content-Length", str(len(corpo)))
            for k, v in (extras or {}).items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(corpo)

        def _json(self, status: int, payload: Any) -> None:
            corpo = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self._enviar_bytes(status, corpo, "application/json; charset=utf-8")

        def _checar_auth(self) -> bool:
            senha = os.environ.get("PAINEL_SENHA", "")
            if not senha:
                return True
            usuario_esp = os.environ.get("PAINEL_USUARIO", "")
            auth = self.headers.get("Authorization") or ""
            if auth.startswith("Basic "):
                try:
                    dec = base64.b64decode(auth[6:]).decode("utf-8")
                    u, p = dec.split(":", 1)
                    u_ok = (not usuario_esp) or hmac.compare_digest(u, usuario_esp)
                    if u_ok and hmac.compare_digest(p, senha):
                        return True
                except Exception:
                    pass
            self._enviar_bytes(
                401,
                b'{"erro":"autenticacao obrigatoria"}',
                "application/json; charset=utf-8",
                {"WWW-Authenticate": 'Basic realm="Painel ROI The Last Arrow"'},
            )
            return False

        def _checar_csrf(self) -> bool:
            if (self.headers.get("X-Painel-ROI") or "").strip() != "1":
                self._json(403, {"erro": "cabeçalho CSRF X-Painel-ROI: 1 obrigatório para escrita"})
                return False
            return True

        def _ler_json(self) -> dict[str, Any]:
            try:
                tam = int(self.headers.get("Content-Length") or "0")
            except ValueError:
                raise db_mod.ValidacaoErro("Content-Length inválido") from None
            if tam < 0 or tam > CORPO_MAX_BYTES:
                raise db_mod.ValidacaoErro("corpo excede o limite permitido")
            bruto = self.rfile.read(tam) if tam else b"{}"
            try:
                dados = json.loads(bruto.decode("utf-8"))
            except (UnicodeDecodeError, ValueError):
                raise db_mod.ValidacaoErro("JSON inválido") from None
            if not isinstance(dados, dict):
                raise db_mod.ValidacaoErro("esperado objeto JSON")
            return dados

        def _query(self) -> tuple[str, dict[str, str]]:
            parsed = urllib.parse.urlsplit(self.path)
            qs = {k: v[0] for k, v in urllib.parse.parse_qs(parsed.query, keep_blank_values=True).items() if v}
            return parsed.path, qs

        # ---------- GET ----------

        def do_GET(self) -> None:
            rota, qs = self._query()
            if rota == "/health":
                ver_arq = Path(__file__).resolve().parent / "VERSION"
                revisao = ver_arq.read_text(encoding="utf-8").strip() if ver_arq.exists() else "local"
                self._json(200, {
                    "ok": True,
                    "produto": "The Last Arrow",
                    "revisao": revisao,
                    "fuso": "America/Sao_Paulo",
                    "db": ctx.banco.caminho.exists(),
                    "hora": ctx.agora(),
                })
                return

            if not self._checar_auth():
                return

            try:
                if rota in ("/", "/index.html"):
                    html = INDEX_HTML.read_bytes()
                    self._enviar_bytes(200, html, "text/html; charset=utf-8")
                    return

                if rota == "/api/resumo":
                    res = ctx.coletar_resumo(
                        periodo=qs.get("periodo", "30d"),
                        de=qs.get("de") or None,
                        ate=qs.get("ate") or None,
                        mes=qs.get("mes") or None,
                    )
                    self._json(200, res)
                    return

                if rota == "/api/lancamentos":
                    itens = ctx.banco.listar_custos(
                        de=qs.get("de") or None,
                        ate=qs.get("ate") or None,
                        categoria=qs.get("categoria") or None,
                        busca=qs.get("busca") or None,
                    )
                    ativos = [x for x in itens if x["status"] != "estornado"]
                    self._json(200, {
                        "itens": itens,
                        "totalBrl": round(sum(x["valor"] for x in ativos), 2) if ativos else None,
                        "quantidade": len(itens),
                        "categorias": [{"chave": k, "rotulo": db_mod.ROTULOS_CATEGORIA[k]} for k in db_mod.CATEGORIAS_CUSTO],
                        "modelosRapidos": db_mod.MODELOS_RAPIDOS_CUSTO,
                    })
                    return

                if rota == "/api/receitas":
                    itens = ctx.banco.listar_receitas(
                        de=qs.get("de") or None,
                        ate=qs.get("ate") or None,
                        canal=qs.get("canal") or None,
                    )
                    validas, excl = metrics.receitas_validas(itens)
                    self._json(200, {
                        "itens": itens,
                        "brutoBrl": round(sum(x["valorBruto"] for x in validas), 2),
                        "taxasBrl": round(sum(x["taxa"] for x in validas), 2),
                        "liquidoBrl": round(sum(x["valorLiquido"] for x in validas), 2),
                        "validas": len(validas),
                        "excluidos": excl,
                        "canais": [{"chave": k, "rotulo": db_mod.ROTULOS_CANAL[k], "taxaPadrao": db_mod.TAXAS_PADRAO_CANAL[k]} for k in db_mod.CANAIS_RECEITA],
                        "tipos": list(db_mod.TIPOS_RECEITA),
                    })
                    return

                if rota == "/api/funil":
                    itens = ctx.banco.listar_funil(de=qs.get("de") or None, ate=qs.get("ate") or None)
                    self._json(200, {
                        "itens": itens,
                        "etapas": [{"chave": k, "rotulo": r} for k, r in db_mod.ETAPAS_FUNIL],
                    })
                    return

                if rota == "/api/config":
                    self._json(200, ctx.banco.obter_config())
                    return

                if rota == "/api/integracoes":
                    self._json(200, ctx.status_integracoes())
                    return

                if rota == "/api/exportar.csv":
                    tipo = "receitas" if qs.get("tipo") == "receitas" else "custos"
                    conteudo = ctx.banco.exportar_csv(tipo=tipo, de=qs.get("de") or None, ate=qs.get("ate") or None)
                    nome_arq = f"the-last-arrow-{tipo}.csv"
                    self._enviar_bytes(
                        200,
                        conteudo.encode("utf-8"),
                        "text/csv; charset=utf-8",
                        {"Content-Disposition": f'attachment; filename="{nome_arq}"'},
                    )
                    return

                self._json(404, {"erro": "rota não encontrada"})
            except db_mod.ValidacaoErro as exc:
                self._json(400, {"erro": str(exc)})
            except Exception as exc:
                self._json(500, {"erro": f"erro interno ({exc.__class__.__name__})"})

        # ---------- POST ----------

        def do_POST(self) -> None:
            if not self._checar_auth() or not self._checar_csrf():
                return
            rota, _ = self._query()
            try:
                dados = self._ler_json()
                if rota == "/api/lancamentos":
                    criado = ctx.banco.criar_custo(dados)
                    self._json(201, criado)
                    return

                if rota == "/api/receitas":
                    criado = ctx.banco.criar_receita(dados)
                    self._json(201, criado)
                    return

                if rota == "/api/funil":
                    itens = dados.get("itens") if isinstance(dados.get("itens"), list) else [dados]
                    salvos = []
                    for it in itens:
                        salvos.append(ctx.banco.registrar_funil(
                            dia=it.get("dia"),
                            etapa=it.get("etapa"),
                            canal=it.get("canal") or "organico",
                            contagem=int(it.get("contagem")),
                            origem=it.get("origem") or "manual",
                        ))
                    self._json(200, {"salvos": salvos})
                    return

                if rota == "/api/config":
                    novo = ctx.banco.atualizar_config(dados)
                    self._json(200, novo)
                    return

                if rota == "/api/sincronizar":
                    res = ctx.sincronizar_tudo()
                    self._json(200, res)
                    return

                if rota == "/api/importar/vendas":
                    taxa_raw = dados.get("taxaPct")
                    taxa_f = float(taxa_raw) if taxa_raw not in (None, "") else None
                    res = ctx.banco.importar_csv_vendas(
                        texto_csv=str(dados.get("csv") or ""),
                        canal_padrao=str(dados.get("canal") or "steam"),
                        taxa_pct_padrao=taxa_f,
                    )
                    self._json(200, res)
                    return

                self._json(404, {"erro": "rota não encontrada"})
            except db_mod.ValidacaoErro as exc:
                self._json(400, {"erro": str(exc)})
            except sqlite3.IntegrityError:
                self._json(409, {"erro": "registro duplicado (referenciaExterna já existente)"})
            except Exception as exc:
                self._json(500, {"erro": f"erro interno ({exc.__class__.__name__})"})

        # ---------- PUT ----------

        def do_PUT(self) -> None:
            if not self._checar_auth() or not self._checar_csrf():
                return
            rota, _ = self._query()
            try:
                m_custo = re.fullmatch(r"/api/lancamentos/(\d+)", rota)
                m_rec = re.fullmatch(r"/api/receitas/(\d+)", rota)
                dados = self._ler_json()
                if m_custo:
                    atual = ctx.banco.atualizar_custo(int(m_custo.group(1)), dados)
                    if not atual:
                        self._json(404, {"erro": "lançamento não encontrado"})
                        return
                    self._json(200, atual)
                    return
                if m_rec:
                    atual = ctx.banco.atualizar_receita(int(m_rec.group(1)), dados)
                    if not atual:
                        self._json(404, {"erro": "receita não encontrada"})
                        return
                    self._json(200, atual)
                    return
                self._json(404, {"erro": "rota não encontrada"})
            except db_mod.ValidacaoErro as exc:
                self._json(400, {"erro": str(exc)})
            except Exception as exc:
                self._json(500, {"erro": f"erro interno ({exc.__class__.__name__})"})

        # ---------- DELETE ----------

        def do_DELETE(self) -> None:
            if not self._checar_auth() or not self._checar_csrf():
                return
            rota, _ = self._query()
            m_custo = re.fullmatch(r"/api/lancamentos/(\d+)", rota)
            m_rec = re.fullmatch(r"/api/receitas/(\d+)", rota)
            if m_custo:
                ok = ctx.banco.excluir_custo(int(m_custo.group(1)))
                self._json(200 if ok else 404, {"ok": ok} if ok else {"erro": "lançamento não encontrado"})
                return
            if m_rec:
                ok = ctx.banco.excluir_receita(int(m_rec.group(1)))
                self._json(200 if ok else 404, {"ok": ok} if ok else {"erro": "receita não encontrada"})
                return
            self._json(404, {"erro": "rota não encontrada"})

    return PainelHandler


def criar_servidor(host: str, porta: int, ctx: ContextoApp) -> ThreadingHTTPServer:
    ThreadingHTTPServer.allow_reuse_address = True
    return ThreadingHTTPServer((host, porta), criar_handler(ctx))


def main(argv: list[str] | None = None) -> int:
    carregar_env(RAIZ / ".env")
    parser = argparse.ArgumentParser(description="Painel de ROI — The Last Arrow")
    parser.add_argument("--host", default=os.environ.get("PAINEL_HOST", "127.0.0.1"))
    parser.add_argument("--porta", type=int, default=int(os.environ.get("PAINEL_PORTA", "8843")))
    parser.add_argument("--db", default=os.environ.get("PAINEL_DB", str(RAIZ / "roi.sqlite3")))
    parser.add_argument("--cache-dir", default=os.environ.get("PAINEL_CACHE_DIR", str(RAIZ / "cache")))
    args = parser.parse_args(argv)

    banco = db_mod.BancoROI(Path(args.db))
    ctx = ContextoApp(banco=banco, cache_dir=Path(args.cache_dir))
    srv = criar_servidor(args.host, args.porta, ctx)
    print(f"Painel de ROI — The Last Arrow ouvindo em http://{args.host}:{args.porta} (db: {args.db})", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        srv.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
