"""Testes integrados das rotas HTTP, CSRF, X-Robots-Tag e HTTP Basic opcional."""
from __future__ import annotations

import base64
import json
import os
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import app as app_mod
import connectors
import db as db_mod


def _fake_tokens(url, headers=None):
    return {"period": "30d", "generated_brt": "18/12 12:00", "direct_projects": [], "consumers": []}


def _fake_metricas(url, headers=None):
    return {
        "generated_at_brt": "18/12/2026 12:00 BRT",
        "sources": {"posthog_ok": True},
        "products": [
            {"slug": "arrow", "name": "arrow.symbiose.si", "url": "https://arrow.symbiose.si",
             "windows": {"24h": {"pageviews": 5, "sessions": 5}, "7d": {"pageviews": 25, "sessions": 22}, "30d": {"pageviews": 60, "sessions": 55}}}
        ],
    }


class TestHttpApi(unittest.TestCase):
    def setUp(self):
        os.environ["PAINEL_SILENCIOSO"] = "1"
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        banco = db_mod.BancoROI(root / "roi.sqlite3")
        ctx = app_mod.ContextoApp(
            banco=banco,
            cache_dir=root / "cache",
            tokens=connectors.ConectorTokens(root / "cache", fetcher=_fake_tokens),
            meta_ads=connectors.ConectorMetaAds(root / "cache"),
            metricas=connectors.ConectorMetricas(root / "cache", fetcher=_fake_metricas),
        )
        self.srv = app_mod.criar_servidor("127.0.0.1", 0, ctx)
        self.porta = self.srv.server_address[1]
        self.base = f"http://127.0.0.1:{self.porta}"
        self.th = threading.Thread(target=self.srv.serve_forever, daemon=True)
        self.th.start()

    def tearDown(self):
        self.srv.shutdown()
        self.srv.server_close()
        self.th.join(timeout=2)
        self.tmp.cleanup()

    def _req(self, method: str, path: str, body=None, headers=None):
        h = {"Accept": "application/json"}
        if headers:
            h.update(headers)
        data = None
        if body is not None:
            data = json.dumps(body).encode("utf-8")
            h["Content-Type"] = "application/json"
        req = urllib.request.Request(self.base + path, data=data, method=method, headers=h)
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, dict(r.headers), r.read()
        except urllib.error.HTTPError as e:
            try:
                return e.code, dict(e.headers), e.read()
            finally:
                e.close()

    def test_health_index_e_noindex(self):
        st, hdrs, raw = self._req("GET", "/health")
        self.assertEqual(st, 200)
        self.assertIn("noindex", hdrs.get("X-Robots-Tag", ""))
        self.assertTrue(json.loads(raw)["ok"])

        st2, hdrs2, html = self._req("GET", "/")
        self.assertEqual(st2, 200)
        self.assertIn("noindex", hdrs2.get("X-Robots-Tag", ""))
        self.assertIn(b"The Last Arrow", html)

    def test_csrf_bloqueia_sem_cabecalho(self):
        st, _, _ = self._req("POST", "/api/lancamentos", {
            "data": "2026-12-18", "categoria": "fixo", "descricao": "VPS", "valor": 40.0,
        })
        self.assertEqual(st, 403)

    def test_fluxo_completo_crud_resumo_integracoes_csv(self):
        csrf = {"X-Painel-ROI": "1"}

        # 1. Cria custo
        st, _, raw = self._req("POST", "/api/lancamentos", {
            "data": "2026-12-18", "categoria": "compra_inicial", "fornecedor": "Valve",
            "descricao": "Steam Direct", "valor": 580.0,
        }, headers=csrf)
        self.assertEqual(st, 201)
        custo_id = json.loads(raw)["id"]

        # 2. Edita custo
        st, _, raw = self._req("PUT", f"/api/lancamentos/{custo_id}", {
            "data": "2026-12-18", "categoria": "compra_inicial", "fornecedor": "Valve",
            "descricao": "Steam Direct oficial", "valor": 600.0,
        }, headers=csrf)
        self.assertEqual(st, 200)
        self.assertEqual(json.loads(raw)["valor"], 600.0)

        # 3. Cria receita real + receita simulada
        st, _, raw = self._req("POST", "/api/receitas", {
            "data": "2026-12-18", "canal": "steam", "cliente": "PlayerOne",
            "descricao": "The Last Arrow", "valorBruto": 200.0,
        }, headers=csrf)
        self.assertEqual(st, 201)
        rec = json.loads(raw)
        self.assertEqual(rec["valorLiquido"], 140.0)  # 30% Steam

        st, _, _ = self._req("POST", "/api/receitas", {
            "data": "2026-12-18", "canal": "steam", "cliente": "Teste",
            "descricao": "Venda simulada", "valorBruto": 5000.0, "simulado": True,
        }, headers=csrf)
        self.assertEqual(st, 201)

        # 4. Atualiza funil
        st, _, _ = self._req("POST", "/api/funil", {
            "dia": "2026-12-18", "etapa": "wishlists", "canal": "organico", "contagem": 120,
        }, headers=csrf)
        self.assertEqual(st, 200)

        # 5. Consulta /api/resumo
        st, _, raw = self._req("GET", "/api/resumo?periodo=30d")
        self.assertEqual(st, 200)
        res = json.loads(raw)
        self.assertEqual(res["kpis"]["gastoTotal"], 600.0)
        self.assertEqual(res["kpis"]["retornoLiquido"], 140.0)  # simulada excluída!
        self.assertEqual(res["kpis"]["lucroLiquido"], -460.0)
        self.assertEqual(res["funil"]["etapas"][0]["n"], 55)  # metricas.symbiose.si 30d!
        self.assertEqual(res["funil"]["etapas"][2]["n"], 120)  # wishlists manuais!
        self.assertEqual(res["funil"]["etapas"][4]["n"], 1)  # compradores reais!

        # 6. Importa CSV de vendas e exporta CSV de custos
        csv_txt = "Date,Product,Net Units Sold,Gross Steam Sales (USD),Net Steam Sales (USD)\n2026-12-17,The Last Arrow,2,20.00,14.00\n"
        st, _, raw = self._req("POST", "/api/importar/vendas", {"csv": csv_txt, "canal": "steam"}, headers=csrf)
        self.assertEqual(st, 200)
        self.assertEqual(json.loads(raw)["importadas"], 1)

        st, hdrs, raw_csv = self._req("GET", "/api/exportar.csv?tipo=custos")
        self.assertEqual(st, 200)
        self.assertIn("text/csv", hdrs.get("Content-Type", ""))
        self.assertIn("Steam Direct oficial", raw_csv.decode("utf-8"))

        # 7. Integrações e sincronizar (sem vazar segredos)
        with mock.patch.dict(os.environ, {"META_ADS_ACCESS_TOKEN": "SUPER_SECRET_TOKEN_XYZ"}, clear=False):
            st, _, raw = self._req("GET", "/api/integracoes")
            self.assertEqual(st, 200)
            self.assertNotIn(b"SUPER_SECRET_TOKEN_XYZ", raw)

            st, _, raw = self._req("POST", "/api/sincronizar", {}, headers=csrf)
            self.assertEqual(st, 200)
            self.assertTrue(json.loads(raw)["ok"])

        # 8. Deleta custo e receita
        st, _, _ = self._req("DELETE", f"/api/lancamentos/{custo_id}", headers=csrf)
        self.assertEqual(st, 200)
        st, _, _ = self._req("DELETE", f"/api/receitas/{rec['id']}", headers=csrf)
        self.assertEqual(st, 200)

    def test_http_basic_opcional(self):
        with mock.patch.dict(os.environ, {"PAINEL_SENHA": "segredo123", "PAINEL_USUARIO": "lucas"}, clear=False):
            st, _, _ = self._req("GET", "/api/config")
            self.assertEqual(st, 401)
            tok = base64.b64encode(b"lucas:segredo123").decode("ascii")
            st2, _, _ = self._req("GET", "/api/config", headers={"Authorization": f"Basic {tok}"})
            self.assertEqual(st2, 200)


if __name__ == "__main__":
    unittest.main()
