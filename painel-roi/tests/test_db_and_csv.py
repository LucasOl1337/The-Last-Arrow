"""Testes de SQLite WAL, CRUD completo, importação Steamworks CSV e exportação CSV."""
from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import db as db_mod


class TestDbECsv(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.banco = db_mod.BancoROI(Path(self.tmp.name) / "roi.sqlite3")

    def tearDown(self):
        self.tmp.cleanup()

    def test_crud_custos_e_conversao_usd(self):
        # Criação em USD sem valor BRL explícito converte pela cotação configurada (5.80)
        c1 = self.banco.criar_custo({
            "data": "2026-12-01",
            "categoria": "compra_inicial",
            "fornecedor": "Valve",
            "descricao": "Taxa Steam Direct",
            "moedaOriginal": "USD",
            "valorOriginal": 100.0,
        })
        self.assertEqual(c1["valor"], 580.0)
        self.assertEqual(c1["valorCentavos"], 58000)

        # Atualização
        c1_ed = self.banco.atualizar_custo(c1["id"], {
            "data": "2026-12-01",
            "categoria": "compra_inicial",
            "fornecedor": "Valve",
            "descricao": "Taxa Steam Direct (com IOF)",
            "valor": 605.50,
            "moedaOriginal": "USD",
            "valorOriginal": 100.0,
            "cambioBrl": 6.055,
        })
        self.assertEqual(c1_ed["valor"], 605.5)
        self.assertEqual(len(self.banco.listar_custos(busca="IOF")), 1)

        # Exclusão
        self.assertTrue(self.banco.excluir_custo(c1["id"]))
        self.assertEqual(len(self.banco.listar_custos()), 0)

    def test_crud_receitas_taxa_automatica_steam_e_itch(self):
        r_steam = self.banco.criar_receita({
            "data": "2026-12-15",
            "canal": "steam",
            "cliente": "Jogador1",
            "descricao": "The Last Arrow",
            "valorBruto": 100.0,
        })
        self.assertEqual(r_steam["taxa"], 30.0)
        self.assertEqual(r_steam["valorLiquido"], 70.0)

        r_itch = self.banco.criar_receita({
            "data": "2026-12-16",
            "canal": "itch",
            "cliente": "Jogador2",
            "valorBruto": 50.0,
        })
        self.assertEqual(r_itch["taxa"], 5.0)
        self.assertEqual(r_itch["valorLiquido"], 45.0)

        r_upd = self.banco.atualizar_receita(r_itch["id"], {
            "data": "2026-12-16",
            "canal": "itch",
            "cliente": "Jogador2",
            "valorBruto": 50.0,
            "simulado": True,
        })
        self.assertTrue(r_upd["simulado"])
        self.assertEqual(len(self.banco.listar_receitas(incluir_excluidos=False)), 1)
        self.assertTrue(self.banco.excluir_receita(r_itch["id"]))

    def test_importacao_csv_steamworks_deduplicada_e_exportacao(self):
        csv_steam = (
            "Date,Product,Country,Net Units Sold,Gross Steam Sales (USD),Net Steam Sales (USD)\n"
            "2026-12-10,The Last Arrow,BR,5,50.00,35.00\n"
            "2026-12-11,The Last Arrow OST,US,2,10.00,7.00\n"
        )
        r1 = self.banco.importar_csv_vendas(csv_steam, canal_padrao="steam")
        self.assertEqual(r1["importadas"], 2)
        self.assertEqual(r1["duplicadasIgnoradas"], 0)
        self.assertEqual(r1["erros"], [])

        # Reimportar o mesmo CSV não duplica
        r2 = self.banco.importar_csv_vendas(csv_steam, canal_padrao="steam")
        self.assertEqual(r2["importadas"], 0)
        self.assertEqual(r2["duplicadasIgnoradas"], 2)

        itens = self.banco.listar_receitas()
        self.assertEqual(len(itens), 2)
        # 50 USD * 5.80 = 290 bruto, 35 USD * 5.80 = 203 líquido
        br = [x for x in itens if x["data"] == "2026-12-10"][0]
        self.assertEqual(br["valorBruto"], 290.0)
        self.assertEqual(br["valorLiquido"], 203.0)
        self.assertEqual(br["unidades"], 5)

        csv_out = self.banco.exportar_csv("receitas")
        self.assertIn("The Last Arrow", csv_out)
        self.assertIn("203,00", csv_out)

    def test_funil_e_config(self):
        self.banco.registrar_funil("2026-12-18", "wishlists", "organico", 17)
        self.banco.registrar_funil("2026-12-18", "wishlists", "organico", 25)
        rows = self.banco.listar_funil("2026-12-18", "2026-12-18")
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["contagem"], 25)

        cfg = self.banco.atualizar_config({"meta_roi": 2.5, "usd_brl": 6.0})
        self.assertEqual(cfg["meta_roi"], 2.5)
        self.assertEqual(cfg["usd_brl"], 6.0)


if __name__ == "__main__":
    unittest.main()
