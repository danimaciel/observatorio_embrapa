"""Sensibilidade do "% de publicações com autores de fora" aos erros da identificação de autoria.

Base: banco completo do Observatório (doc_pessoa com nome_origem; autor_registro = base de pessoas atualizada).
Cenário central (figuras): de fora = nível D (assinatura sem candidato na base de pessoas).
Para baixo: D cuja chave frouxa (último sobrenome + primeira inicial) existe na base de pessoas passa a Embrapa
  (a) só se a pessoa candidata é da mesma unidade de alguma unidade da obra; (b) em qualquer unidade.
Para cima: nível C (assinatura de 2+ pessoas da Embrapa, sem desempate) passa a "de fora".
Só agregados; nenhum nome sai deste script.
Uso: python relatorios/figuras_slides/sensibilidade_autores_de_fora.py
"""
import re
import unicodedata

import duckdb
import pandas as pd

SUF = {"JUNIOR", "FILHO", "NETO", "SOBRINHO", "JR"}
PART = {"DE", "DA", "DO", "DAS", "DOS", "E", "D"}


def norm(t):
    t = unicodedata.normalize("NFD", str(t or "")).encode("ascii", "ignore").decode().upper()
    return re.sub(r"\s+", " ", re.sub(r"[^A-Z, ]", " ", t)).strip()


def chave_assinatura(s):
    """'SILVA, M. A. da' -> 'SILVA M'"""
    s = norm(s)
    if "," not in s:
        return chave_nome(s)
    sob, ini = s.split(",", 1)
    sob = [w for w in sob.split() if w not in SUF and w not in PART]
    ini = [w for w in ini.split() if w not in PART]
    return f"{sob[-1]} {ini[0][0]}" if sob and ini else None


def chave_nome(n):
    """'JOSE TADEU DE OLIVEIRA LANA' -> 'LANA J'"""
    t = [w for w in norm(n).replace(",", " ").split() if w not in PART]
    if len(t) > 2 and t[-1] in SUF:
        t = t[:-1]
    return f"{t[-1]} {t[0][0]}" if len(t) >= 2 else None


c = duckdb.connect("data/processed/observatorio.duckdb", read_only=True)
dp = c.sql("""select p.doc_uid registro, r.obra_id, p.ordem, p.nivel, p.nome_origem
              from doc_pessoa p join read_csv('data/processed/registro_obra.csv.gz') r on r.registro = p.doc_uid
              where p.papel = 'autor'""").df()
ar = c.sql("select nome, nome_anterior, autoria, unidade_afiliacao_id from autor_registro").df()
pes = c.sql("select unidade_ref_id, unidade_atual_id, unidade_afiliacao_id from pessoa").df()
un = c.sql("select doc_uid obra_id, unidade_id from documento_unidade where doc_uid like 'OB:%'").df()
ano = c.sql("select doc_uid obra_id, ano from documento where tipo_doc = 'publicacao'").df()

# chaves frouxas da base de pessoas, com as unidades em que a chave aparece
k = pd.concat([pd.DataFrame({"k": ar.autoria.map(chave_assinatura), "u": ar.unidade_afiliacao_id}),
               pd.DataFrame({"k": ar.nome.map(chave_nome), "u": ar.unidade_afiliacao_id}),
               pd.DataFrame({"k": ar.nome_anterior.map(chave_nome), "u": ar.unidade_afiliacao_id})]).dropna(subset=["k"])
chaves = set(k.k)
k_un = set(zip(k.k, k.u))

d = dp[dp.nivel == "D"].copy()
d["k"] = d.nome_origem.map(chave_assinatura)
d["frouxa"] = d.k.isin(chaves)
uo = un.groupby("obra_id").unidade_id.agg(set)
d["frouxa_mesma_un"] = [kk in chaves and any((kk, u) in k_un for u in uo.get(o, ())) for kk, o in zip(d.k, d.obra_id)]
print(f"menções D de autor: {len(d):,} | chave frouxa existe na base: {d.frouxa.mean():.1%} | "
      f"e da mesma unidade da obra: {d.frouxa_mesma_un.mean():.1%}")

# melhor nível por posição na obra (como nas figuras); D 'recuperável' se alguma menção D da posição o for
pos = dp.groupby(["obra_id", "ordem"]).nivel.min().rename("nivel").reset_index()
rec = d.groupby(["obra_id", "ordem"])[["frouxa", "frouxa_mesma_un"]].any().reset_index()
pos = pos.merge(rec, on=["obra_id", "ordem"], how="left").fillna({"frouxa": False, "frouxa_mesma_un": False})


def pct(ext):
    o = pos.assign(e=ext).groupby("obra_id").e.any()
    return o


cen = {
    "central (D = de fora)": pos.nivel.eq("D"),
    "baixo a: D com chave na mesma unidade -> Embrapa": pos.nivel.eq("D") & ~pos.frouxa_mesma_un,
    "baixo b: D com chave em qualquer unidade -> Embrapa": pos.nivel.eq("D") & ~pos.frouxa,
    "alto: C (ambíguo) -> de fora": pos.nivel.isin(["C", "D"]),
}
res = []
for nome, ext in cen.items():
    o = pos.assign(e=ext.values).groupby("obra_id").e.any().rename("ext").reset_index().merge(ano, on="obra_id")
    per = o[o.ano.between(1980, 2025)].assign(p=lambda x: (x.ano // 10) * 10).groupby("p").ext.mean().mul(100).round(1)
    res.append({"cenario": nome, "pct_acervo": round(100 * o.ext.mean(), 1), **{f"{int(p)}s": v for p, v in per.items()}})
r = pd.DataFrame(res)
print(r.to_string(index=False))
r.to_csv("relatorios/figuras_slides/sensibilidade_autores_de_fora.csv", index=False, encoding="utf-8")
