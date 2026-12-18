"""Camada de persistência SQLite (modo WAL) para o Painel de ROI — The Last Arrow.

Armazena:
- lancamentos_custo: Tabela Geral de custos e compras já feitas até o momento
- lancamentos_receita: vendas confirmadas (Steam, itch.io, venda direta, bundle, DLC/OST),
  com flag de teste/simulado/equipe e status (confirmado/estornado)
- funil_diario: contagens diárias por etapa do funil e canal (anuncio/organico)
- config_produto: meta de ROI, câmbio USD->BRL, taxas padrão das lojas e escopo
"""
from __future__ import annotations

import contextlib
import csv
import datetime as dt
import io
import json
import sqlite3
import threading
import time
from pathlib import Path
from typing import Any

CATEGORIAS_CUSTO = (
    "anuncio",
    "llm",
    "variavel",
    "fixo",
    "compra_inicial",
)

ROTULOS_CATEGORIA = {
    "anuncio": "Anúncios & Aquisição",
    "llm": "LLM & IA (API paga)",
    "variavel": "Variáveis & Taxas",
    "fixo": "Custos fixos",
    "compra_inicial": "Compras iniciais / Pré-lançamento",
}

CANAIS_RECEITA = (
    "steam",
    "itch",
    "venda_direta",
    "bundle",
    "dlc_ost",
    "outro",
)

ROTULOS_CANAL = {
    "steam": "Steam",
    "itch": "itch.io",
    "venda_direta": "Venda direta",
    "bundle": "Bundle / Pacote",
    "dlc_ost": "DLC / Trilha sonora",
    "outro": "Outro canal",
}

TIPOS_RECEITA = (
    "loja",
    "avulso",
    "bundle",
    "dlc_ost",
    "assinatura",
    "outro",
)

TAXAS_PADRAO_CANAL = {
    "steam": 30.0,
    "itch": 10.0,
    "venda_direta": 4.99,
    "bundle": 30.0,
    "dlc_ost": 30.0,
    "outro": 0.0,
}

ETAPAS_FUNIL = (
    ("visitantes", "Visitantes (página / demo web)"),
    ("demo_partidas", "Jogadores da demo / Partidas"),
    ("wishlists", "Wishlists Steam / Interesse"),
    ("checkout_loja", "Checkout / Página da loja"),
    ("compradores", "Compradores"),
)

ETAPAS_CHAVES = tuple(k for k, _ in ETAPAS_FUNIL)

CONFIG_PADRAO: dict[str, Any] = {
    "produto_nome": "The Last Arrow",
    "produto_subtitulo": "Godot Linux/Steam + Demo web arrow.symbiose.si",
    "meta_roi": 2.0,
    "permanencia_dias": 30,
    "usd_brl": 5.80,
    "taxa_steam_pct": 30.0,
    "taxa_itch_pct": 10.0,
    "taxa_direta_pct": 4.99,
    "fuso": "America/Sao_Paulo",
}

MODELOS_RAPIDOS_CUSTO = [
    {
        "id": "steam_direct",
        "titulo": "Taxa Steam Direct (US$ 100)",
        "categoria": "compra_inicial",
        "subcategoria": "Publicação Steam",
        "fornecedor": "Valve / Steamworks",
        "descricao": "Taxa Steam Direct — cadastro do app The Last Arrow",
        "moeda_original": "USD",
        "valor_original": 100.0,
        "recorrente": False,
        "origem": "manual",
    },
    {
        "id": "hospedagem_demo",
        "titulo": "Hospedagem demo web (arrow.symbiose.si)",
        "categoria": "fixo",
        "subcategoria": "Infraestrutura",
        "fornecedor": "Hostinger VPS",
        "descricao": "Rateio mensal da VPS para arrow.symbiose.si",
        "moeda_original": "BRL",
        "valor_original": None,
        "recorrente": True,
        "origem": "manual",
    },
    {
        "id": "dominio_dns",
        "titulo": "Domínio / Registro",
        "categoria": "compra_inicial",
        "subcategoria": "Domínio",
        "fornecedor": "Registrador",
        "descricao": "Registro/renovação de domínio do jogo",
        "moeda_original": "BRL",
        "valor_original": None,
        "recorrente": False,
        "origem": "manual",
    },
    {
        "id": "assets_arte_audio",
        "titulo": "Assets de arte / áudio",
        "categoria": "compra_inicial",
        "subcategoria": "Arte & Som",
        "fornecedor": "",
        "descricao": "Compra de pack de sprites, SFX ou música licenciada",
        "moeda_original": "BRL",
        "valor_original": None,
        "recorrente": False,
        "origem": "manual",
    },
    {
        "id": "trailer_capsula",
        "titulo": "Trailer / Cápsula Steam / Kit loja",
        "categoria": "compra_inicial",
        "subcategoria": "Loja & Marketing",
        "fornecedor": "",
        "descricao": "Arte de cápsula Steam, edição de trailer ou kit promocional",
        "moeda_original": "BRL",
        "valor_original": None,
        "recorrente": False,
        "origem": "manual",
    },
    {
        "id": "anuncio_indie",
        "titulo": "Campanha paga (Meta / Reddit / YouTube / Criador)",
        "categoria": "anuncio",
        "subcategoria": "Aquisição",
        "fornecedor": "Meta Ads / Reddit / Criador",
        "descricao": "Investimento em campanha de divulgação da demo/wishlist",
        "moeda_original": "BRL",
        "valor_original": None,
        "recorrente": False,
        "origem": "manual",
    },
    {
        "id": "llm_api_paga",
        "titulo": "Créditos de API LLM (fora de assinatura fixa)",
        "categoria": "llm",
        "subcategoria": "API de desenvolvimento",
        "fornecedor": "Anthropic / OpenAI / Google",
        "descricao": "Consumo pago por token em API para o projeto The Last Arrow",
        "moeda_original": "USD",
        "valor_original": None,
        "recorrente": False,
        "origem": "manual",
    },
]


class ValidacaoErro(ValueError):
    """Erro de validação de dados enviados ao banco."""


def _validar_data(valor: Any, campo: str = "data") -> str:
    txt = str(valor or "").strip()
    try:
        d = dt.date.fromisoformat(txt)
    except ValueError as exc:
        raise ValidacaoErro(f"{campo} inválida: use AAAA-MM-DD") from exc
    return d.isoformat()


def _para_centavos(valor: Any, campo: str = "valor", permitir_zero: bool = True) -> int:
    if isinstance(valor, bool) or valor is None or valor == "":
        raise ValidacaoErro(f"{campo} é obrigatório")
    if isinstance(valor, int):
        v = float(valor)
    elif isinstance(valor, float):
        v = valor
    else:
        limpo = str(valor).strip().replace("R$", "").replace("US$", "").replace(" ", "")
        if "," in limpo and "." in limpo:
            limpo = limpo.replace(".", "").replace(",", ".")
        elif "," in limpo:
            limpo = limpo.replace(",", ".")
        try:
            v = float(limpo)
        except ValueError as exc:
            raise ValidacaoErro(f"{campo} inválido") from exc
    if v < 0 or (not permitir_zero and v <= 0):
        raise ValidacaoErro(f"{campo} deve ser {'maior que zero' if not permitir_zero else 'não negativo'}")
    return int(round(v * 100))


def _bool_int(valor: Any) -> int:
    if isinstance(valor, bool):
        return 1 if valor else 0
    if isinstance(valor, (int, float)):
        return 1 if valor else 0
    return 1 if str(valor or "").strip().lower() in ("1", "true", "sim", "yes", "on") else 0


SCHEMA_SQL = """
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS lancamentos_custo (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    data TEXT NOT NULL,
    categoria TEXT NOT NULL,
    subcategoria TEXT NOT NULL DEFAULT '',
    fornecedor TEXT NOT NULL DEFAULT '',
    descricao TEXT NOT NULL,
    valor_centavos INTEGER NOT NULL,
    moeda_original TEXT NOT NULL DEFAULT 'BRL',
    valor_original REAL,
    cambio_brl REAL,
    recorrente INTEGER NOT NULL DEFAULT 0,
    origem TEXT NOT NULL DEFAULT 'manual',
    status TEXT NOT NULL DEFAULT 'confirmado',
    observacoes TEXT NOT NULL DEFAULT '',
    referencia_externa TEXT,
    criado_em REAL NOT NULL,
    atualizado_em REAL NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_custos_data ON lancamentos_custo(data);
CREATE INDEX IF NOT EXISTS idx_custos_categoria ON lancamentos_custo(categoria);
CREATE UNIQUE INDEX IF NOT EXISTS idx_custos_ref ON lancamentos_custo(referencia_externa)
    WHERE referencia_externa IS NOT NULL AND referencia_externa != '';

CREATE TABLE IF NOT EXISTS lancamentos_receita (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    data TEXT NOT NULL,
    canal TEXT NOT NULL DEFAULT 'steam',
    cliente TEXT NOT NULL DEFAULT '',
    tipo TEXT NOT NULL DEFAULT 'loja',
    descricao TEXT NOT NULL DEFAULT '',
    unidades INTEGER NOT NULL DEFAULT 1,
    valor_bruto_centavos INTEGER NOT NULL,
    taxa_centavos INTEGER NOT NULL DEFAULT 0,
    valor_liquido_centavos INTEGER NOT NULL,
    moeda_original TEXT NOT NULL DEFAULT 'BRL',
    valor_original REAL,
    cambio_brl REAL,
    origem TEXT NOT NULL DEFAULT 'manual',
    status TEXT NOT NULL DEFAULT 'confirmado',
    novo_cliente INTEGER NOT NULL DEFAULT 1,
    simulado INTEGER NOT NULL DEFAULT 0,
    equipe INTEGER NOT NULL DEFAULT 0,
    referencia_externa TEXT,
    criado_em REAL NOT NULL,
    atualizado_em REAL NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_receitas_data ON lancamentos_receita(data);
CREATE INDEX IF NOT EXISTS idx_receitas_canal ON lancamentos_receita(canal);
CREATE UNIQUE INDEX IF NOT EXISTS idx_receitas_ref ON lancamentos_receita(referencia_externa)
    WHERE referencia_externa IS NOT NULL AND referencia_externa != '';

CREATE TABLE IF NOT EXISTS funil_diario (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    dia TEXT NOT NULL,
    etapa TEXT NOT NULL,
    canal TEXT NOT NULL DEFAULT 'organico',
    contagem INTEGER NOT NULL DEFAULT 0,
    origem TEXT NOT NULL DEFAULT 'manual',
    atualizado_em REAL NOT NULL,
    UNIQUE(dia, etapa, canal)
);

CREATE INDEX IF NOT EXISTS idx_funil_dia ON funil_diario(dia);

CREATE TABLE IF NOT EXISTS config_produto (
    chave TEXT PRIMARY KEY,
    valor_json TEXT NOT NULL,
    atualizado_em REAL NOT NULL
);
"""


class BancoROI:
    """Acesso seguro e thread-safe ao SQLite WAL do painel."""

    def __init__(self, caminho: Path | str):
        self.caminho = Path(caminho)
        self.caminho.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._inicializar()

    @contextlib.contextmanager
    def _conectar(self):
        con = sqlite3.connect(str(self.caminho), timeout=15)
        con.row_factory = sqlite3.Row
        try:
            con.execute("PRAGMA journal_mode = WAL")
            con.execute("PRAGMA synchronous = NORMAL")
            con.execute("PRAGMA foreign_keys = ON")
            with con:
                yield con
        finally:
            con.close()

    def _inicializar(self) -> None:
        with self._lock, self._conectar() as con:
            con.executescript(SCHEMA_SQL)
            agora = time.time()
            for k, v in CONFIG_PADRAO.items():
                con.execute(
                    "INSERT OR IGNORE INTO config_produto(chave, valor_json, atualizado_em) VALUES (?, ?, ?)",
                    (k, json.dumps(v, ensure_ascii=False), agora),
                )

    # ---------- Config ----------

    def obter_config(self) -> dict[str, Any]:
        cfg = dict(CONFIG_PADRAO)
        with self._conectar() as con:
            for row in con.execute("SELECT chave, valor_json FROM config_produto"):
                try:
                    cfg[row["chave"]] = json.loads(row["valor_json"])
                except ValueError:
                    pass
        return cfg

    def atualizar_config(self, mudancas: dict[str, Any]) -> dict[str, Any]:
        if not isinstance(mudancas, dict):
            raise ValidacaoErro("config deve ser um objeto JSON")
        permitidas = {
            "produto_nome": str,
            "produto_subtitulo": str,
            "meta_roi": float,
            "permanencia_dias": int,
            "usd_brl": float,
            "taxa_steam_pct": float,
            "taxa_itch_pct": float,
            "taxa_direta_pct": float,
        }
        agora = time.time()
        with self._lock, self._conectar() as con:
            for chave, val in mudancas.items():
                if chave not in permitidas:
                    continue
                tipo = permitidas[chave]
                try:
                    coerced = tipo(val)
                except (TypeError, ValueError) as exc:
                    raise ValidacaoErro(f"valor inválido para {chave}") from exc
                if chave == "meta_roi" and not (0.1 <= coerced <= 100.0):
                    raise ValidacaoErro("meta_roi deve estar entre 0,1 e 100")
                if chave == "permanencia_dias" and not (1 <= coerced <= 365):
                    raise ValidacaoErro("permanencia_dias deve estar entre 1 e 365")
                if chave == "usd_brl" and not (0.5 <= coerced <= 50.0):
                    raise ValidacaoErro("usd_brl deve estar entre 0,5 e 50")
                if chave.endswith("_pct") and not (0.0 <= coerced <= 100.0):
                    raise ValidacaoErro(f"{chave} deve estar entre 0 e 100")
                con.execute(
                    "INSERT INTO config_produto(chave, valor_json, atualizado_em) VALUES (?, ?, ?) "
                    "ON CONFLICT(chave) DO UPDATE SET valor_json=excluded.valor_json, atualizado_em=excluded.atualizado_em",
                    (chave, json.dumps(coerced, ensure_ascii=False), agora),
                )
        return self.obter_config()

    # ---------- Custos (Tabela Geral) ----------

    def _row_custo(self, row: sqlite3.Row) -> dict[str, Any]:
        return {
            "id": row["id"],
            "data": row["data"],
            "categoria": row["categoria"],
            "categoriaRotulo": ROTULOS_CATEGORIA.get(row["categoria"], row["categoria"]),
            "subcategoria": row["subcategoria"],
            "fornecedor": row["fornecedor"],
            "descricao": row["descricao"],
            "valorCentavos": row["valor_centavos"],
            "valor": round(row["valor_centavos"] / 100, 2),
            "moedaOriginal": row["moeda_original"],
            "valorOriginal": row["valor_original"],
            "cambioBrl": row["cambio_brl"],
            "recorrente": bool(row["recorrente"]),
            "origem": row["origem"],
            "status": row["status"],
            "observacoes": row["observacoes"],
            "referenciaExterna": row["referencia_externa"],
            "criadoEm": row["criado_em"],
            "atualizadoEm": row["atualizado_em"],
        }

    def _validar_custo(self, dados: dict[str, Any]) -> dict[str, Any]:
        if not isinstance(dados, dict):
            raise ValidacaoErro("payload inválido")
        data = _validar_data(dados.get("data"))
        categoria = str(dados.get("categoria") or "").strip().lower()
        if categoria not in CATEGORIAS_CUSTO:
            raise ValidacaoErro(f"categoria inválida; use: {', '.join(CATEGORIAS_CUSTO)}")
        descricao = str(dados.get("descricao") or "").strip()
        if not descricao:
            raise ValidacaoErro("descrição é obrigatória")
        if len(descricao) > 300:
            raise ValidacaoErro("descrição muito longa (máx 300)")
        moeda = str(dados.get("moedaOriginal") or dados.get("moeda_original") or "BRL").strip().upper()
        if moeda not in ("BRL", "USD", "EUR"):
            raise ValidacaoErro("moedaOriginal deve ser BRL, USD ou EUR")
        cfg = self.obter_config()
        cambio = dados.get("cambioBrl", dados.get("cambio_brl"))
        valor_orig = dados.get("valorOriginal", dados.get("valor_original"))

        if "valorCentavos" in dados and dados["valorCentavos"] is not None:
            vc = dados["valorCentavos"]
            if isinstance(vc, bool) or not isinstance(vc, int) or vc < 0:
                raise ValidacaoErro("valorCentavos inválido")
            valor_centavos = vc
            cambio_f = float(cambio) if cambio not in (None, "") else None
            valor_orig_f = float(valor_orig) if valor_orig not in (None, "") else None
        elif moeda != "BRL" and valor_orig not in (None, "") and dados.get("valor") in (None, ""):
            valor_orig_f = _para_centavos(valor_orig, "valorOriginal", permitir_zero=True) / 100.0
            cambio_f = float(cambio) if cambio not in (None, "") else float(cfg.get("usd_brl") or 5.8)
            if cambio_f <= 0:
                raise ValidacaoErro("cambioBrl deve ser positivo")
            valor_centavos = int(round(valor_orig_f * cambio_f * 100))
        else:
            valor_centavos = _para_centavos(dados.get("valor"), "valor", permitir_zero=True)
            valor_orig_f = float(valor_orig) if valor_orig not in (None, "") else (
                round(valor_centavos / 100, 2) if moeda == "BRL" else None
            )
            cambio_f = float(cambio) if cambio not in (None, "") else (1.0 if moeda == "BRL" else None)

        origem = str(dados.get("origem") or "manual").strip().lower()
        if origem not in ("manual", "api", "estimado"):
            raise ValidacaoErro("origem deve ser manual, api ou estimado")
        status = str(dados.get("status") or "confirmado").strip().lower()
        if status not in ("confirmado", "pendente", "estornado"):
            raise ValidacaoErro("status deve ser confirmado, pendente ou estornado")

        return {
            "data": data,
            "categoria": categoria,
            "subcategoria": str(dados.get("subcategoria") or "").strip()[:120],
            "fornecedor": str(dados.get("fornecedor") or "").strip()[:120],
            "descricao": descricao,
            "valor_centavos": valor_centavos,
            "moeda_original": moeda,
            "valor_original": valor_orig_f,
            "cambio_brl": cambio_f,
            "recorrente": _bool_int(dados.get("recorrente")),
            "origem": origem,
            "status": status,
            "observacoes": str(dados.get("observacoes") or "").strip()[:500],
            "referencia_externa": str(dados.get("referenciaExterna") or dados.get("referencia_externa") or "").strip() or None,
        }

    def criar_custo(self, dados: dict[str, Any]) -> dict[str, Any]:
        v = self._validar_custo(dados)
        agora = time.time()
        with self._lock, self._conectar() as con:
            cur = con.execute(
                """
                INSERT INTO lancamentos_custo (
                    data, categoria, subcategoria, fornecedor, descricao, valor_centavos,
                    moeda_original, valor_original, cambio_brl, recorrente, origem, status,
                    observacoes, referencia_externa, criado_em, atualizado_em
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    v["data"], v["categoria"], v["subcategoria"], v["fornecedor"],
                    v["descricao"], v["valor_centavos"], v["moeda_original"],
                    v["valor_original"], v["cambio_brl"], v["recorrente"], v["origem"],
                    v["status"], v["observacoes"], v["referencia_externa"], agora, agora,
                ),
            )
            row = con.execute("SELECT * FROM lancamentos_custo WHERE id = ?", (cur.lastrowid,)).fetchone()
            return self._row_custo(row)

    def atualizar_custo(self, item_id: int, dados: dict[str, Any]) -> dict[str, Any] | None:
        v = self._validar_custo(dados)
        agora = time.time()
        with self._lock, self._conectar() as con:
            cur = con.execute(
                """
                UPDATE lancamentos_custo SET
                    data=?, categoria=?, subcategoria=?, fornecedor=?, descricao=?,
                    valor_centavos=?, moeda_original=?, valor_original=?, cambio_brl=?,
                    recorrente=?, origem=?, status=?, observacoes=?, referencia_externa=?,
                    atualizado_em=?
                WHERE id = ?
                """,
                (
                    v["data"], v["categoria"], v["subcategoria"], v["fornecedor"],
                    v["descricao"], v["valor_centavos"], v["moeda_original"],
                    v["valor_original"], v["cambio_brl"], v["recorrente"], v["origem"],
                    v["status"], v["observacoes"], v["referencia_externa"], agora, item_id,
                ),
            )
            if cur.rowcount == 0:
                return None
            row = con.execute("SELECT * FROM lancamentos_custo WHERE id = ?", (item_id,)).fetchone()
            return self._row_custo(row)

    def excluir_custo(self, item_id: int) -> bool:
        with self._lock, self._conectar() as con:
            cur = con.execute("DELETE FROM lancamentos_custo WHERE id = ?", (item_id,))
            return cur.rowcount > 0

    def listar_custos(
        self,
        de: str | None = None,
        ate: str | None = None,
        categoria: str | None = None,
        busca: str | None = None,
        incluir_estornados: bool = True,
    ) -> list[dict[str, Any]]:
        where, params = [], []
        if de:
            where.append("data >= ?")
            params.append(_validar_data(de, "de"))
        if ate:
            where.append("data <= ?")
            params.append(_validar_data(ate, "ate"))
        if categoria and categoria in CATEGORIAS_CUSTO:
            where.append("categoria = ?")
            params.append(categoria)
        if not incluir_estornados:
            where.append("status != 'estornado'")
        if busca:
            termo = f"%{busca.strip()}%"
            where.append("(descricao LIKE ? OR fornecedor LIKE ? OR subcategoria LIKE ? OR observacoes LIKE ?)")
            params.extend([termo, termo, termo, termo])
        sql = "SELECT * FROM lancamentos_custo"
        if where:
            sql += " WHERE " + " AND ".join(where)
        sql += " ORDER BY data DESC, id DESC"
        with self._conectar() as con:
            return [self._row_custo(r) for r in con.execute(sql, params).fetchall()]

    # ---------- Receitas ----------

    def _row_receita(self, row: sqlite3.Row) -> dict[str, Any]:
        return {
            "id": row["id"],
            "data": row["data"],
            "canal": row["canal"],
            "canalRotulo": ROTULOS_CANAL.get(row["canal"], row["canal"]),
            "cliente": row["cliente"],
            "tipo": row["tipo"],
            "descricao": row["descricao"],
            "unidades": row["unidades"],
            "valorBrutoCentavos": row["valor_bruto_centavos"],
            "valorBruto": round(row["valor_bruto_centavos"] / 100, 2),
            "taxaCentavos": row["taxa_centavos"],
            "taxa": round(row["taxa_centavos"] / 100, 2),
            "valorLiquidoCentavos": row["valor_liquido_centavos"],
            "valorLiquido": round(row["valor_liquido_centavos"] / 100, 2),
            "moedaOriginal": row["moeda_original"],
            "valorOriginal": row["valor_original"],
            "cambioBrl": row["cambio_brl"],
            "origem": row["origem"],
            "status": row["status"],
            "novoCliente": bool(row["novo_cliente"]),
            "simulado": bool(row["simulado"]),
            "equipe": bool(row["equipe"]),
            "referenciaExterna": row["referencia_externa"],
            "criadoEm": row["criado_em"],
            "atualizadoEm": row["atualizado_em"],
        }

    def _validar_receita(self, dados: dict[str, Any]) -> dict[str, Any]:
        if not isinstance(dados, dict):
            raise ValidacaoErro("payload inválido")
        data = _validar_data(dados.get("data"))
        canal = str(dados.get("canal") or "steam").strip().lower()
        if canal not in CANAIS_RECEITA:
            raise ValidacaoErro(f"canal inválido; use: {', '.join(CANAIS_RECEITA)}")
        tipo = str(dados.get("tipo") or "loja").strip().lower()
        if tipo not in TIPOS_RECEITA:
            raise ValidacaoErro(f"tipo inválido; use: {', '.join(TIPOS_RECEITA)}")

        unidades_raw = dados.get("unidades", 1)
        try:
            unidades = int(unidades_raw)
        except (TypeError, ValueError) as exc:
            raise ValidacaoErro("unidades deve ser inteiro positivo") from exc
        if unidades < 1:
            raise ValidacaoErro("unidades deve ser >= 1")

        cfg = self.obter_config()
        moeda = str(dados.get("moedaOriginal") or dados.get("moeda_original") or "BRL").strip().upper()
        if moeda not in ("BRL", "USD", "EUR"):
            raise ValidacaoErro("moedaOriginal deve ser BRL, USD ou EUR")
        cambio = dados.get("cambioBrl", dados.get("cambio_brl"))
        valor_orig = dados.get("valorOriginal", dados.get("valor_original"))

        if "valorBrutoCentavos" in dados and dados["valorBrutoCentavos"] is not None:
            bruto_c = int(dados["valorBrutoCentavos"])
            if bruto_c < 0:
                raise ValidacaoErro("valorBrutoCentavos inválido")
            cambio_f = float(cambio) if cambio not in (None, "") else None
            valor_orig_f = float(valor_orig) if valor_orig not in (None, "") else None
        elif moeda != "BRL" and valor_orig not in (None, "") and dados.get("valorBruto") in (None, ""):
            valor_orig_f = _para_centavos(valor_orig, "valorOriginal", permitir_zero=True) / 100.0
            cambio_f = float(cambio) if cambio not in (None, "") else float(cfg.get("usd_brl") or 5.8)
            bruto_c = int(round(valor_orig_f * cambio_f * 100))
        else:
            bruto_c = _para_centavos(dados.get("valorBruto", dados.get("valor_bruto")), "valorBruto", permitir_zero=True)
            valor_orig_f = float(valor_orig) if valor_orig not in (None, "") else (
                round(bruto_c / 100, 2) if moeda == "BRL" else None
            )
            cambio_f = float(cambio) if cambio not in (None, "") else (1.0 if moeda == "BRL" else None)

        # Taxa e líquido
        taxa_raw = dados.get("taxa", dados.get("taxaCentavos"))
        liq_raw = dados.get("valorLiquido", dados.get("valorLiquidoCentavos"))
        if "taxaCentavos" in dados and dados["taxaCentavos"] is not None:
            taxa_c = int(dados["taxaCentavos"])
            liq_c = int(dados["valorLiquidoCentavos"]) if dados.get("valorLiquidoCentavos") is not None else max(0, bruto_c - taxa_c)
        elif dados.get("taxa") not in (None, ""):
            taxa_c = _para_centavos(dados.get("taxa"), "taxa", permitir_zero=True)
            liq_c = _para_centavos(dados.get("valorLiquido"), "valorLiquido", permitir_zero=True) if dados.get("valorLiquido") not in (None, "") else max(0, bruto_c - taxa_c)
        elif liq_raw not in (None, ""):
            liq_c = int(dados["valorLiquidoCentavos"]) if "valorLiquidoCentavos" in dados and dados["valorLiquidoCentavos"] is not None else _para_centavos(dados.get("valorLiquido"), "valorLiquido", permitir_zero=True)
            taxa_c = max(0, bruto_c - liq_c)
        else:
            pct_map = {
                "steam": float(cfg.get("taxa_steam_pct", 30.0)),
                "itch": float(cfg.get("taxa_itch_pct", 10.0)),
                "venda_direta": float(cfg.get("taxa_direta_pct", 4.99)),
                "bundle": float(cfg.get("taxa_steam_pct", 30.0)),
                "dlc_ost": float(cfg.get("taxa_steam_pct", 30.0)),
                "outro": 0.0,
            }
            pct = float(dados["taxaPct"]) if dados.get("taxaPct") not in (None, "") else pct_map.get(canal, 0.0)
            taxa_c = int(round(bruto_c * (pct / 100.0)))
            liq_c = max(0, bruto_c - taxa_c)

        if taxa_c < 0 or liq_c < 0:
            raise ValidacaoErro("taxa e valorLiquido devem ser não negativos")

        origem = str(dados.get("origem") or "manual").strip().lower()
        if origem not in ("manual", "csv", "api", "estimado"):
            raise ValidacaoErro("origem deve ser manual, csv, api ou estimado")
        status = str(dados.get("status") or "confirmado").strip().lower()
        if status not in ("confirmado", "estornado", "pendente"):
            raise ValidacaoErro("status deve ser confirmado, estornado ou pendente")

        return {
            "data": data,
            "canal": canal,
            "cliente": str(dados.get("cliente") or "").strip()[:140],
            "tipo": tipo,
            "descricao": str(dados.get("descricao") or "").strip()[:300],
            "unidades": unidades,
            "valor_bruto_centavos": bruto_c,
            "taxa_centavos": taxa_c,
            "valor_liquido_centavos": liq_c,
            "moeda_original": moeda,
            "valor_original": valor_orig_f,
            "cambio_brl": cambio_f,
            "origem": origem,
            "status": status,
            "novo_cliente": _bool_int(dados.get("novoCliente", dados.get("novo_cliente", True))),
            "simulado": _bool_int(dados.get("simulado", False)),
            "equipe": _bool_int(dados.get("equipe", False)),
            "referencia_externa": str(dados.get("referenciaExterna") or dados.get("referencia_externa") or "").strip() or None,
        }

    def criar_receita(self, dados: dict[str, Any]) -> dict[str, Any]:
        v = self._validar_receita(dados)
        agora = time.time()
        with self._lock, self._conectar() as con:
            cur = con.execute(
                """
                INSERT INTO lancamentos_receita (
                    data, canal, cliente, tipo, descricao, unidades,
                    valor_bruto_centavos, taxa_centavos, valor_liquido_centavos,
                    moeda_original, valor_original, cambio_brl, origem, status,
                    novo_cliente, simulado, equipe, referencia_externa, criado_em, atualizado_em
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    v["data"], v["canal"], v["cliente"], v["tipo"], v["descricao"], v["unidades"],
                    v["valor_bruto_centavos"], v["taxa_centavos"], v["valor_liquido_centavos"],
                    v["moeda_original"], v["valor_original"], v["cambio_brl"], v["origem"],
                    v["status"], v["novo_cliente"], v["simulado"], v["equipe"],
                    v["referencia_externa"], agora, agora,
                ),
            )
            row = con.execute("SELECT * FROM lancamentos_receita WHERE id = ?", (cur.lastrowid,)).fetchone()
            return self._row_receita(row)

    def atualizar_receita(self, item_id: int, dados: dict[str, Any]) -> dict[str, Any] | None:
        v = self._validar_receita(dados)
        agora = time.time()
        with self._lock, self._conectar() as con:
            cur = con.execute(
                """
                UPDATE lancamentos_receita SET
                    data=?, canal=?, cliente=?, tipo=?, descricao=?, unidades=?,
                    valor_bruto_centavos=?, taxa_centavos=?, valor_liquido_centavos=?,
                    moeda_original=?, valor_original=?, cambio_brl=?, origem=?, status=?,
                    novo_cliente=?, simulado=?, equipe=?, referencia_externa=?, atualizado_em=?
                WHERE id = ?
                """,
                (
                    v["data"], v["canal"], v["cliente"], v["tipo"], v["descricao"], v["unidades"],
                    v["valor_bruto_centavos"], v["taxa_centavos"], v["valor_liquido_centavos"],
                    v["moeda_original"], v["valor_original"], v["cambio_brl"], v["origem"],
                    v["status"], v["novo_cliente"], v["simulado"], v["equipe"],
                    v["referencia_externa"], agora, item_id,
                ),
            )
            if cur.rowcount == 0:
                return None
            row = con.execute("SELECT * FROM lancamentos_receita WHERE id = ?", (item_id,)).fetchone()
            return self._row_receita(row)

    def excluir_receita(self, item_id: int) -> bool:
        with self._lock, self._conectar() as con:
            cur = con.execute("DELETE FROM lancamentos_receita WHERE id = ?", (item_id,))
            return cur.rowcount > 0

    def listar_receitas(
        self,
        de: str | None = None,
        ate: str | None = None,
        canal: str | None = None,
        incluir_excluidos: bool = True,
    ) -> list[dict[str, Any]]:
        where, params = [], []
        if de:
            where.append("data >= ?")
            params.append(_validar_data(de, "de"))
        if ate:
            where.append("data <= ?")
            params.append(_validar_data(ate, "ate"))
        if canal and canal in CANAIS_RECEITA:
            where.append("canal = ?")
            params.append(canal)
        if not incluir_excluidos:
            where.append("simulado = 0 AND equipe = 0 AND status = 'confirmado'")
        sql = "SELECT * FROM lancamentos_receita"
        if where:
            sql += " WHERE " + " AND ".join(where)
        sql += " ORDER BY data DESC, id DESC"
        with self._conectar() as con:
            return [self._row_receita(r) for r in con.execute(sql, params).fetchall()]

    # ---------- Funil diário ----------

    def registrar_funil(self, dia: str, etapa: str, canal: str, contagem: int, origem: str = "manual") -> dict[str, Any]:
        dia_ok = _validar_data(dia, "dia")
        if etapa not in ETAPAS_CHAVES:
            raise ValidacaoErro(f"etapa inválida; use: {', '.join(ETAPAS_CHAVES)}")
        canal_ok = str(canal or "organico").strip().lower()
        if canal_ok not in ("anuncio", "organico"):
            raise ValidacaoErro("canal do funil deve ser anuncio ou organico")
        if isinstance(contagem, bool) or not isinstance(contagem, int) or contagem < 0:
            raise ValidacaoErro("contagem deve ser inteiro >= 0")
        origem_ok = str(origem or "manual").strip().lower()
        if origem_ok not in ("manual", "api", "estimado"):
            raise ValidacaoErro("origem do funil deve ser manual, api ou estimado")
        agora = time.time()
        with self._lock, self._conectar() as con:
            con.execute(
                """
                INSERT INTO funil_diario(dia, etapa, canal, contagem, origem, atualizado_em)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(dia, etapa, canal) DO UPDATE SET
                    contagem=excluded.contagem, origem=excluded.origem, atualizado_em=excluded.atualizado_em
                """,
                (dia_ok, etapa, canal_ok, contagem, origem_ok, agora),
            )
            row = con.execute(
                "SELECT * FROM funil_diario WHERE dia=? AND etapa=? AND canal=?",
                (dia_ok, etapa, canal_ok),
            ).fetchone()
            return dict(row)

    def listar_funil(self, de: str | None = None, ate: str | None = None) -> list[dict[str, Any]]:
        where, params = [], []
        if de:
            where.append("dia >= ?")
            params.append(_validar_data(de, "de"))
        if ate:
            where.append("dia <= ?")
            params.append(_validar_data(ate, "ate"))
        sql = "SELECT * FROM funil_diario"
        if where:
            sql += " WHERE " + " AND ".join(where)
        sql += " ORDER BY dia DESC, etapa ASC"
        with self._conectar() as con:
            return [dict(r) for r in con.execute(sql, params).fetchall()]

    # ---------- Datas extremas (Longo Prazo) ----------

    def primeira_data_historica(self) -> str | None:
        datas = []
        with self._conectar() as con:
            for sql in (
                "SELECT MIN(data) FROM lancamentos_custo WHERE status != 'estornado'",
                "SELECT MIN(data) FROM lancamentos_receita WHERE simulado = 0 AND equipe = 0 AND status = 'confirmado'",
                "SELECT MIN(dia) FROM funil_diario",
            ):
                val = con.execute(sql).fetchone()[0]
                if val:
                    datas.append(val)
        return min(datas) if datas else None

    # ---------- Importação de CSV (Steamworks / itch.io / genérico) ----------

    def importar_csv_vendas(
        self,
        texto_csv: str,
        canal_padrao: str = "steam",
        taxa_pct_padrao: float | None = None,
    ) -> dict[str, Any]:
        """Importa vendas de CSV Steamworks ou genérico, com deduplicação por referencia_externa."""
        if not texto_csv or not texto_csv.strip():
            raise ValidacaoErro("CSV vazio")
        texto = texto_csv.lstrip("\ufeff").strip()
        # Detecta delimitador (; ou ,)
        primeira_linha = texto.splitlines()[0]
        delim = ";" if primeira_linha.count(";") > primeira_linha.count(",") else ","
        leitor = csv.DictReader(io.StringIO(texto), delimiter=delim)
        if not leitor.fieldnames:
            raise ValidacaoErro("Cabeçalho CSV não encontrado")

        cfg = self.obter_config()
        cambio_padrao = float(cfg.get("usd_brl") or 5.80)
        importadas = 0
        ignoradas_dup = 0
        erros: list[str] = []

        def pegar(row: dict[str, Any], *nomes: str) -> str:
            mapa = {str(k or "").strip().lower(): (v or "").strip() for k, v in row.items()}
            for n in nomes:
                if n.lower() in mapa and mapa[n.lower()] != "":
                    return mapa[n.lower()]
            return ""

        for idx, row in enumerate(leitor, start=2):
            try:
                raw_data = pegar(row, "date", "data", "day", "dia", "sale date")
                if not raw_data:
                    continue
                # Normaliza DD/MM/YYYY ou YYYY/MM/DD ou YYYY-MM-DD
                raw_data = raw_data.split(" ")[0].split("T")[0]
                if "/" in raw_data:
                    partes = raw_data.split("/")
                    if len(partes) == 3 and len(partes[2]) == 4:
                        raw_data = f"{partes[2]}-{partes[1].zfill(2)}-{partes[0].zfill(2)}"
                    elif len(partes) == 3 and len(partes[0]) == 4:
                        raw_data = f"{partes[0]}-{partes[1].zfill(2)}-{partes[2].zfill(2)}"
                data_iso = _validar_data(raw_data, "data")

                canal = (pegar(row, "canal", "channel", "platform", "store") or canal_padrao).lower()
                if canal not in CANAIS_RECEITA:
                    canal = canal_padrao if canal_padrao in CANAIS_RECEITA else "steam"

                produto = pegar(row, "product", "package", "descricao", "description", "item", "game") or "The Last Arrow"
                cliente = pegar(row, "cliente", "customer", "buyer", "order_id", "country", "país") or f"{canal}:{data_iso}:{idx}"
                unidades_txt = pegar(row, "net units sold", "gross units sold", "units", "unidades", "qty") or "1"
                unidades = max(1, int(round(float(unidades_txt.replace(",", ".")))))

                # Steamworks columns (USD) vs generic BRL
                gross_usd = pegar(row, "gross steam sales (usd)", "gross revenue (usd)", "gross (usd)")
                net_usd = pegar(row, "net steam sales (usd)", "net revenue (usd)", "net (usd)")
                bruto_brl = pegar(row, "valor_bruto", "valorbruto", "bruto", "gross", "amount", "valor")
                liquido_brl = pegar(row, "valor_liquido", "valorliquido", "liquido", "net")
                taxa_brl = pegar(row, "taxa", "fee", "comissao")
                moeda = (pegar(row, "moeda", "currency") or ("USD" if (gross_usd or net_usd) else "BRL")).upper()

                if gross_usd or net_usd:
                    moeda = "USD"
                    g_u = float((gross_usd or net_usd).replace(",", ".").replace("$", ""))
                    n_u = float(net_usd.replace(",", ".").replace("$", "")) if net_usd else None
                    bruto_c = int(round(max(0.0, g_u) * cambio_padrao * 100))
                    if n_u is not None:
                        liq_c = int(round(max(0.0, n_u) * cambio_padrao * 100))
                        taxa_c = max(0, bruto_c - liq_c)
                    else:
                        pct = taxa_pct_padrao if taxa_pct_padrao is not None else float(cfg.get("taxa_steam_pct", 30.0))
                        taxa_c = int(round(bruto_c * pct / 100.0))
                        liq_c = max(0, bruto_c - taxa_c)
                    valor_orig = g_u
                    cambio = cambio_padrao
                elif bruto_brl or liquido_brl:
                    if moeda == "USD":
                        g_u = _para_centavos(bruto_brl or liquido_brl, "valor", permitir_zero=True) / 100.0
                        bruto_c = int(round(g_u * cambio_padrao * 100))
                        valor_orig = g_u
                        cambio = cambio_padrao
                    else:
                        bruto_c = _para_centavos(bruto_brl or liquido_brl, "valor", permitir_zero=True)
                        valor_orig = round(bruto_c / 100, 2)
                        cambio = 1.0
                    if liquido_brl:
                        liq_c = int(round((_para_centavos(liquido_brl, "valorLiquido", permitir_zero=True) / 100.0) * (cambio_padrao if moeda == "USD" else 1.0) * 100))
                        taxa_c = max(0, bruto_c - liq_c)
                    elif taxa_brl:
                        taxa_c = _para_centavos(taxa_brl, "taxa", permitir_zero=True)
                        liq_c = max(0, bruto_c - taxa_c)
                    else:
                        pct = taxa_pct_padrao if taxa_pct_padrao is not None else TAXAS_PADRAO_CANAL.get(canal, 0.0)
                        taxa_c = int(round(bruto_c * pct / 100.0))
                        liq_c = max(0, bruto_c - taxa_c)
                else:
                    continue

                ref = pegar(row, "referencia", "reference", "transaction_id", "id") or f"csv:{canal}:{data_iso}:{produto}:{unidades}:{bruto_c}:{idx}"
                tipo = (pegar(row, "tipo", "type") or ("dlc_ost" if "ost" in produto.lower() or "dlc" in produto.lower() else "loja")).lower()
                if tipo not in TIPOS_RECEITA:
                    tipo = "loja"

                payload = {
                    "data": data_iso,
                    "canal": canal,
                    "cliente": cliente,
                    "tipo": tipo,
                    "descricao": produto,
                    "unidades": unidades,
                    "valorBrutoCentavos": bruto_c,
                    "taxaCentavos": taxa_c,
                    "valorLiquidoCentavos": liq_c,
                    "moedaOriginal": moeda if moeda in ("BRL", "USD", "EUR") else "BRL",
                    "valorOriginal": valor_orig,
                    "cambioBrl": cambio,
                    "origem": "csv",
                    "status": "confirmado",
                    "novoCliente": True,
                    "simulado": False,
                    "equipe": False,
                    "referenciaExterna": ref,
                }
                try:
                    self.criar_receita(payload)
                    importadas += 1
                except sqlite3.IntegrityError:
                    ignoradas_dup += 1
            except Exception as exc:
                erros.append(f"Linha {idx}: {exc}")

        return {
            "importadas": importadas,
            "duplicadasIgnoradas": ignoradas_dup,
            "erros": erros[:20],
        }

    # ---------- Exportação CSV ----------

    def exportar_csv(self, tipo: str = "custos", de: str | None = None, ate: str | None = None) -> str:
        buf = io.StringIO()
        buf.write("\ufeff")  # UTF-8 BOM para Excel/LibreOffice
        writer = csv.writer(buf, delimiter=";")
        if tipo == "receitas":
            writer.writerow([
                "ID", "Data", "Canal", "Cliente", "Tipo", "Descrição", "Unidades",
                "Valor Bruto (BRL)", "Taxa (BRL)", "Valor Líquido (BRL)",
                "Moeda Original", "Origem", "Status", "Simulado", "Equipe",
            ])
            for r in self.listar_receitas(de=de, ate=ate, incluir_excluidos=True):
                writer.writerow([
                    r["id"], r["data"], r["canalRotulo"], r["cliente"], r["tipo"], r["descricao"],
                    r["unidades"], f"{r['valorBruto']:.2f}".replace(".", ","),
                    f"{r['taxa']:.2f}".replace(".", ","), f"{r['valorLiquido']:.2f}".replace(".", ","),
                    r["moedaOriginal"], r["origem"], r["status"],
                    "sim" if r["simulado"] else "não", "sim" if r["equipe"] else "não",
                ])
        else:
            writer.writerow([
                "ID", "Data", "Categoria", "Subcategoria", "Fornecedor", "Descrição",
                "Valor (BRL)", "Moeda Original", "Valor Original", "Câmbio",
                "Recorrente", "Origem", "Status", "Observações",
            ])
            for c in self.listar_custos(de=de, ate=ate, incluir_estornados=True):
                writer.writerow([
                    c["id"], c["data"], c["categoriaRotulo"], c["subcategoria"], c["fornecedor"],
                    c["descricao"], f"{c['valor']:.2f}".replace(".", ","), c["moedaOriginal"],
                    "" if c["valorOriginal"] is None else str(c["valorOriginal"]).replace(".", ","),
                    "" if c["cambioBrl"] is None else str(c["cambioBrl"]).replace(".", ","),
                    "sim" if c["recorrente"] else "não", c["origem"], c["status"], c["observacoes"],
                ])
        return buf.getvalue()
