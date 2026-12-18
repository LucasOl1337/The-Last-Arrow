"""Testes dos conectores fail-soft (tokens.symbiose.si, Meta Ads, metricas.symbiose.si)."""
from __future__ import annotations

import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import connectors


class TestConectores(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.cache = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_conector_tokens_filtra_tla_e_trata_fallback_all_para_30d(self):
        chamadas = []

        def fake_fetch(url, headers=None):
            chamadas.append(url)
            if "period=all" in url:
                return {"period": "today", "direct_projects": [], "consumers": []}
            return {
                "period": "30d",
                "generated_brt": "18/12 12:50",
                "direct_projects": [
                    {"project": "Projects/The-Last-Arrow", "cwd": "/home/lho/Projects/The-Last-Arrow",
                     "cli_label": "agy", "machine_label": "PC lol", "sessions": 3, "turns": 50,
                     "prompt_tokens": 1_000_000, "cached_tokens": 900_000, "uncached_tokens": 100_000,
                     "completion_tokens": 20_000, "total_tokens": 1_020_000, "cache_pct": 90.0},
                    {"project": "Projects/the-last-arrow-web", "cwd": "/home/lho/Projects/the-last-arrow-web",
                     "cli_label": "claude", "machine_label": "PC lol", "sessions": 1, "turns": 10,
                     "prompt_tokens": 500_000, "cached_tokens": 400_000, "uncached_tokens": 100_000,
                     "completion_tokens": 10_000, "total_tokens": 510_000, "cache_pct": 80.0},
                    {"project": "Projects/Combo", "cwd": "/home/lho/Projects/Combo",
                     "cli_label": "agy", "sessions": 9, "turns": 99, "total_tokens": 99_000_000},
                ],
                "consumers": [
                    {"name": "tla:api", "label": "The Last Arrow API", "router": "railway", "requests": 10,
                     "total_tokens": 50_000, "cost": 1.25},
                    {"name": "outro", "label": "Outro", "router": "railway", "requests": 99,
                     "total_tokens": 999_999, "cost": 500.0},
                ],
            }

        c = connectors.ConectorTokens(self.cache, fetcher=fake_fetch)
        res = c.consultar("all", forcar=True, agora=1000.0)
        self.assertEqual(res["status"], "ok")
        self.assertEqual(res["periodoRetornado"], "30d")
        self.assertIsNotNone(res["notaPeriodo"])
        self.assertEqual(res["assinaturaFixa"]["total"], 1_530_000)
        self.assertEqual(len(res["assinaturaFixa"]["projetos"]), 2)
        self.assertEqual(res["apiPaga"]["custoUsd"], 1.25)
        self.assertEqual(len(chamadas), 2)  # tentou all -> caiu em today -> buscou 30d

        # Falha posterior usa cache em disco sem quebrar
        def fake_fail(url, headers=None):
            raise connectors.FonteFora("timeout")

        c.fetcher = fake_fail
        res_cache = c.consultar("all", forcar=True, agora=2000.0)
        self.assertEqual(res_cache["status"], "cache_antigo")
        self.assertEqual(res_cache["assinaturaFixa"]["total"], 1_530_000)

    def test_conector_meta_ads_nao_configurado_e_mock_rede(self):
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("META_ADS_ACCESS_TOKEN", None)
            os.environ.pop("META_AD_ACCOUNT_ID", None)
            m = connectors.ConectorMetaAds(self.cache)
            r = m.consultar("2026-12-10", "2026-12-11")
            self.assertFalse(r["configurado"])
            self.assertIsNone(r["brl"])

        def fake_meta(url, headers=None):
            self.assertIn("Authorization", headers)
            return {
                "data": [
                    {"campaign_name": "The Last Arrow — Demo", "date_start": "2026-12-10", "spend": "42.50", "impressions": "1200", "clicks": "35"},
                    {"campaign_name": "Outro Produto", "date_start": "2026-12-10", "spend": "999.00", "impressions": "9000", "clicks": "100"},
                ]
            }

        env = {
            "META_ADS_ACCESS_TOKEN": "SEGREDO_META_NAO_VAZAR_12345",
            "META_AD_ACCOUNT_ID": "1234567890123",
            "META_ADS_CAMPAIGN_FILTER": "last arrow",
        }
        with mock.patch.dict(os.environ, env, clear=False):
            m = connectors.ConectorMetaAds(self.cache, fetcher=fake_meta)
            r = m.consultar("2026-12-10", "2026-12-10", forcar=True, agora=1797600000.0)
            self.assertEqual(r["status"], "ok")
            self.assertEqual(r["brl"], 42.5)
            self.assertEqual(r["cliques"], 35)
            st = m.status_resumo()
            self.assertNotIn("SEGREDO_META_NAO_VAZAR_12345", str(st))

    def test_conector_metricas_extrai_slug_arrow(self):
        def fake_met(url, headers=None):
            return {
                "generated_at_brt": "18/12/2026 12:50 BRT",
                "sources": {"posthog_ok": True},
                "products": [
                    {"slug": "arrow", "name": "arrow.symbiose.si", "url": "https://arrow.symbiose.si",
                     "windows": {"24h": {"pageviews": 4, "sessions": 4}, "7d": {"pageviews": 20, "sessions": 18}, "30d": {"pageviews": 56, "sessions": 52}}}
                ],
            }
        cm = connectors.ConectorMetricas(self.cache, fetcher=fake_met)
        r = cm.consultar(forcar=True, agora=1000.0)
        self.assertTrue(r["encontrado"])
        self.assertEqual(r["slug"], "arrow")
        self.assertEqual(r["janelas"]["30d"]["sessions"], 52)


if __name__ == "__main__":
    unittest.main()
