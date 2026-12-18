"""Testes do motor de cálculo de ROI (contrato Sherlocker + The Last Arrow)."""
from __future__ import annotations

import datetime as dt
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import db as db_mod
import metrics


def _ts_brt(ano: int, mes: int, dia: int, hora: int = 12) -> float:
    return dt.datetime(ano, mes, dia, hora, 0, tzinfo=metrics.fuso_brt()).timestamp()


class TestMetricsContrato(unittest.TestCase):
    def setUp(self):
        self.cfg = dict(db_mod.CONFIG_PADRAO)
        self.agora = _ts_brt(2026, 12, 18, 15)  # 2026-12-18 15:00 BRT

    def test_sem_dado_nunca_zero_falso(self):
        res = metrics.montar_resumo(
            custos_todos=[],
            receitas_todas=[],
            funil_rows=[],
            config=self.cfg,
            periodo="30d",
            agora=self.agora,
        )
        self.assertIsNone(res["kpis"]["gastoTotal"])
        self.assertIsNone(res["kpis"]["lucroLiquido"])
        self.assertIsNone(res["kpis"]["roi"]["valor"])
        self.assertIsNone(res["kpis"]["cac"])
        self.assertIsNone(res["kpis"]["ltv"]["brl"])
        self.assertIsNone(res["kpis"]["tetoCac"])
        self.assertIsNone(res["kpis"]["permanencia"]["medianaDias"])
        self.assertIsNone(res["payback"]["gastoTotal"])
        self.assertFalse(res["gasto"]["completo"])
        for cat in db_mod.CATEGORIAS_CUSTO:
            self.assertIsNone(res["gasto"]["categorias"][cat]["brl"])

    def test_roi_cac_ltv_teto_e_exclusao_simulados_equipe(self):
        custos = [
            {"id": 1, "data": "2026-12-10", "categoria": "anuncio", "valor": 100.0, "origem": "manual", "status": "confirmado"},
            {"id": 2, "data": "2026-12-11", "categoria": "fixo", "valor": 50.0, "origem": "manual", "status": "confirmado"},
            {"id": 3, "data": "2026-12-12", "categoria": "fixo", "valor": 999.0, "origem": "manual", "status": "estornado"},
        ]
        receitas = [
            # 2 compradores novos no período (100% líquidos: 210 + 140 = 350 -> ROI = 350/150 = 2.33x)
            {"id": 1, "data": "2026-12-12", "canal": "steam", "cliente": "Alice", "tipo": "loja", "unidades": 1,
             "valorBruto": 300.0, "taxa": 90.0, "valorLiquido": 210.0, "status": "confirmado", "simulado": False, "equipe": False},
            {"id": 2, "data": "2026-12-15", "canal": "itch", "cliente": "Bob", "tipo": "loja", "unidades": 1,
             "valorBruto": 155.56, "taxa": 15.56, "valorLiquido": 140.0, "status": "confirmado", "simulado": False, "equipe": False},
            # Recompra de Alice no período (não conta como novo cliente!)
            {"id": 3, "data": "2026-12-16", "canal": "dlc_ost", "cliente": "alice", "tipo": "dlc_ost", "unidades": 1,
             "valorBruto": 50.0, "taxa": 15.0, "valorLiquido": 35.0, "status": "confirmado", "simulado": False, "equipe": False},
            # Excluídos: simulado, equipe, estornado, pendente
            {"id": 4, "data": "2026-12-16", "canal": "steam", "cliente": "Teste", "tipo": "loja", "unidades": 1,
             "valorBruto": 500.0, "taxa": 150.0, "valorLiquido": 350.0, "status": "confirmado", "simulado": True, "equipe": False},
            {"id": 5, "data": "2026-12-16", "canal": "steam", "cliente": "Lucas", "tipo": "loja", "unidades": 1,
             "valorBruto": 500.0, "taxa": 150.0, "valorLiquido": 350.0, "status": "confirmado", "simulado": False, "equipe": True},
            {"id": 6, "data": "2026-12-16", "canal": "steam", "cliente": "Refund", "tipo": "loja", "unidades": 1,
             "valorBruto": 100.0, "taxa": 30.0, "valorLiquido": 70.0, "status": "estornado", "simulado": False, "equipe": False},
        ]
        res = metrics.montar_resumo(
            custos_todos=custos,
            receitas_todas=receitas,
            funil_rows=[],
            config=self.cfg,
            periodo="30d",
            primeira_data="2026-12-10",
            agora=self.agora,
        )
        # Gasto = 100 + 50 = 150 (estornado 999 ignorado)
        self.assertEqual(res["kpis"]["gastoTotal"], 150.0)
        # Retorno líquido = 210 + 140 + 35 = 385
        self.assertEqual(res["kpis"]["retornoLiquido"], 385.0)
        self.assertEqual(res["retorno"]["excluidos"]["simulado"], 1)
        self.assertEqual(res["retorno"]["excluidos"]["equipe"], 1)
        self.assertEqual(res["retorno"]["excluidos"]["estornado"], 1)
        # Lucro = 385 - 150 = 235
        self.assertEqual(res["kpis"]["lucroLiquido"], 235.0)
        # ROI = 385 / 150 = 2.57x (>= 2.0 meta)
        self.assertEqual(res["kpis"]["roi"]["valor"], 2.57)
        self.assertTrue(res["kpis"]["roi"]["bateu"])
        self.assertEqual(res["kpis"]["roi"]["progressoPct"], 100)
        # Novos clientes = 2 (Alice + Bob; recompra de alice não duplica)
        self.assertEqual(res["kpis"]["novosClientes"], 2)
        self.assertEqual(res["kpis"]["cac"], 75.0)
        # LTV = 385 / 2 = 192.50, teto CAC = 192.50 / 2.0 = 96.25
        self.assertEqual(res["kpis"]["ltv"]["brl"], 192.5)
        self.assertEqual(res["kpis"]["ltv"]["recompras"], 1)
        self.assertEqual(res["kpis"]["tetoCac"], 96.25)

    def test_trava_permanencia_30_dias_e_ltv_ignora_filtro(self):
        # 1ª compra há apenas 10 dias -> permanência travada (None), prontaEm = +30 dias
        rec_recente = [
            {"id": 1, "data": "2026-12-08", "canal": "steam", "cliente": "C1", "tipo": "loja", "unidades": 1,
             "valorBruto": 100.0, "taxa": 30.0, "valorLiquido": 70.0, "status": "confirmado", "simulado": False, "equipe": False},
            {"id": 2, "data": "2026-12-15", "canal": "steam", "cliente": "C1", "tipo": "dlc_ost", "unidades": 1,
             "valorBruto": 50.0, "taxa": 15.0, "valorLiquido": 35.0, "status": "confirmado", "simulado": False, "equipe": False},
        ]
        res1 = metrics.montar_resumo([], rec_recente, [], self.cfg, periodo="hoje", agora=self.agora)
        self.assertIsNone(res1["kpis"]["permanencia"]["medianaDias"])
        self.assertEqual(res1["kpis"]["permanencia"]["prontaEm"], "2027-01-07")
        self.assertFalse(res1["kpis"]["permanencia"]["pronta"])
        # Mesmo filtrando 'hoje' (sem vendas hoje), LTV olha o histórico completo!
        self.assertEqual(res1["kpis"]["retornoLiquido"], 0.0)
        self.assertEqual(res1["kpis"]["ltv"]["brl"], 105.0)

        # 1ª compra há 40 dias (2026-11-08) -> trava liberada!
        rec_antigo = [
            {"id": 1, "data": "2026-11-08", "canal": "steam", "cliente": "C1", "tipo": "loja", "unidades": 1,
             "valorBruto": 100.0, "taxa": 30.0, "valorLiquido": 70.0, "status": "confirmado", "simulado": False, "equipe": False},
            {"id": 2, "data": "2026-11-28", "canal": "steam", "cliente": "C1", "tipo": "dlc_ost", "unidades": 1,
             "valorBruto": 50.0, "taxa": 15.0, "valorLiquido": 35.0, "status": "confirmado", "simulado": False, "equipe": False},
            {"id": 3, "data": "2026-11-10", "canal": "itch", "cliente": "C2", "tipo": "loja", "unidades": 1,
             "valorBruto": 100.0, "taxa": 10.0, "valorLiquido": 90.0, "status": "confirmado", "simulado": False, "equipe": False},
        ]
        res2 = metrics.montar_resumo([], rec_antigo, [], self.cfg, periodo="hoje", agora=self.agora)
        self.assertTrue(res2["kpis"]["permanencia"]["pronta"])
        # C1 ficou 20 dias, C2 ficou 0 dias -> mediana = 10.0 dias
        self.assertEqual(res2["kpis"]["permanencia"]["medianaDias"], 10.0)
        self.assertEqual(res2["kpis"]["permanencia"]["voltaram"], 1)

    def test_horizontes_e_granularidade_longo_prazo_e_payback(self):
        custos = [
            {"id": 1, "data": "2026-08-05", "categoria": "compra_inicial", "valor": 580.0, "origem": "manual", "status": "confirmado"},
            {"id": 2, "data": "2026-12-18", "categoria": "anuncio", "valor": 20.0, "origem": "manual", "status": "confirmado"},
        ]
        receitas = [
            {"id": 1, "data": "2026-12-18", "canal": "steam", "cliente": "J1", "tipo": "loja", "unidades": 1,
             "valorBruto": 400.0, "taxa": 120.0, "valorLiquido": 280.0, "status": "confirmado", "simulado": False, "equipe": False},
        ]
        res_total = metrics.montar_resumo(
            custos, receitas, [], self.cfg, periodo="total", primeira_data="2026-08-05", agora=self.agora
        )
        self.assertEqual(res_total["periodo"]["granularidade"], "mes")
        self.assertEqual([p["chave"] for p in res_total["serie"]], ["2026-08", "2026-09", "2026-10", "2026-11", "2026-12"])
        # Payback: gasto 600, retorno 280 -> saldo -320, recuperado 46.7%, falta 320
        self.assertEqual(res_total["payback"]["gastoTotal"], 600.0)
        self.assertEqual(res_total["payback"]["comprasIniciais"], 580.0)
        self.assertEqual(res_total["payback"]["saldo"], -320.0)
        self.assertEqual(res_total["payback"]["recuperadoPct"], 46.7)
        self.assertEqual(res_total["payback"]["faltaParaBreakeven"], 320.0)
        self.assertFalse(res_total["payback"]["pagouSe"])
        # Pulso tem os 4 horizontes obrigatórios
        self.assertEqual([p["id"] for p in res_total["pulso"]], ["hoje", "7d", "30d", "total"])
        hoje_card = res_total["pulso"][0]
        self.assertEqual(hoje_card["gasto"], 20.0)
        self.assertEqual(hoje_card["retornoLiquido"], 280.0)
        self.assertEqual(hoje_card["roi"], 14.0)

        # Testa ontem, mes, livre
        j_ontem = metrics.resolver_periodo("ontem", agora=self.agora)
        self.assertEqual((j_ontem["de"], j_ontem["ate"]), ("2026-12-17", "2026-12-17"))
        j_mes = metrics.resolver_periodo("mes", mes="2026-11", agora=self.agora)
        self.assertEqual((j_mes["de"], j_mes["ate"]), ("2026-11-01", "2026-11-30"))
        j_livre = metrics.resolver_periodo("livre", de="2026-12-10", ate="2026-12-01", agora=self.agora)
        self.assertEqual((j_livre["de"], j_livre["ate"]), ("2026-12-01", "2026-12-10"))

    def test_tokens_assinatura_fixa_nunca_entra_no_gasto_real(self):
        tokens_30d = {
            "periodoPedido": "30d",
            "periodoRetornado": "30d",
            "status": "ok",
            "apiPaga": {"custoUsd": 0.0, "tokens": 0, "requisicoes": 0, "consumidores": []},
            "assinaturaFixa": {"total": 49_378_823, "equivalenteApiUsdEstimado": 32.50, "sessoes": 9, "turnos": 251, "projetos": []},
        }
        res = metrics.montar_resumo(
            [], [], [], self.cfg, periodo="30d", tokens_por_horizonte={"30d": tokens_30d}, agora=self.agora
        )
        # Mesmo com 49M tokens em assinatura fixa, gasto real continua None (não mistura no caixa!)
        self.assertIsNone(res["gasto"]["categorias"]["llm"]["brl"])
        self.assertIsNone(res["kpis"]["gastoTotal"])
        self.assertEqual(res["gasto"]["categorias"]["llm"]["assinaturaFixa"]["total"], 49_378_823)

        # Se houver API paga (custoUsd > 0), aí sim entra em llm.brl (marcado estimado pelo câmbio)
        tokens_pago = {
            "periodoPedido": "30d",
            "periodoRetornado": "30d",
            "status": "ok",
            "apiPaga": {"custoUsd": 10.0, "tokens": 100000, "requisicoes": 5, "consumidores": []},
            "assinaturaFixa": {"total": 0, "equivalenteApiUsdEstimado": 0.0, "projetos": []},
        }
        res2 = metrics.montar_resumo(
            [], [], [], self.cfg, periodo="30d", tokens_por_horizonte={"30d": tokens_pago}, agora=self.agora
        )
        self.assertEqual(res2["gasto"]["categorias"]["llm"]["brl"], 58.0)  # 10 USD * 5.80
        self.assertTrue(res2["gasto"]["categorias"]["llm"]["estimado"])


if __name__ == "__main__":
    unittest.main()
