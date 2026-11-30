"""Publicações com autores externos e com mais de uma unidade (página Redes, opção "Autores externos").

Lê a tabela obra_colaboracao do pipeline (pipeline/R/marts.R, montar_obra_colaboracao): uma linha por
publicação (obra) com autores registrados.
"""

import pandas as pd
import plotly.express as px
import streamlit as st

from lib import dados
from lib.dados import q

CATS = {
    "embrapa_uma_unidade": "Só autores da Embrapa, de uma unidade",
    "embrapa_varias_unidades": "Só autores da Embrapa, de mais de uma unidade",
    "externos_uma_unidade": "Uma unidade da Embrapa e autores externos",
    "externos_varias_unidades": "Mais de uma unidade da Embrapa e autores externos",
}
CORES = dict(zip(CATS.values(), ["#A5D6A7", "#1B5E20", "#FFCC80", "#B23C00"]))
MIN_UNIDADE = 100

AJUDA = (
    "**Autor externo** é quem assina a publicação e não está na base de pessoas da Embrapa (empregados atuais, "
    "desligados e aposentados). A exportação do Redape não traz a instituição dos autores, então \"externo\" quer "
    "dizer \"não identificado como pessoa da Embrapa\". Assinaturas que correspondem a mais de um empregado "
    "(identificação ambígua) contam como Embrapa.\n\n"
    "**Mais de uma unidade**: a publicação foi depositada por mais de uma unidade ou tem autores identificados de "
    "unidades diferentes.\n\n"
    "**Margem de erro**: empregados que assinaram de um jeito diferente do cadastrado aparecem como externos; "
    "pessoas de fora com a mesma assinatura de um empregado aparecem como Embrapa. Numa análise de sensibilidade "
    "com a exportação 2026-11, a fatia de publicações com autores externos no acervo foi de 66,5% no cálculo "
    "usado aqui, 64,5% tratando como Embrapa os externos com mesmo sobrenome e inicial de um empregado da mesma "
    "unidade, e 79% tratando como externos todos os casos ambíguos. A tendência ao longo do tempo é a mesma em "
    "todos os cenários. Detalhes na página Metodologia.\n\n"
    "**Compare unidades no mesmo período**: a fatia com autores externos cresce com o tempo, então uma unidade "
    "que produz quase só em anos recentes parece mais aberta do que uma unidade antiga, se o período for o "
    "acervo inteiro."
)


@st.cache_data(show_spinner=False)
def obras(a0: int, a1: int) -> pd.DataFrame:
    return q("""select o.doc_uid, o.n_autores, o.n_externos, o.varias_unidades, o.categoria, d.ano
                from obra_colaboracao o join documento d using (doc_uid)
                where d.ano between ? and ?""", (a0, a1))


@st.cache_data(show_spinner=False)
def obras_unidade(a0: int, a1: int) -> pd.DataFrame:
    return q("""select distinct du.unidade_id, o.doc_uid
                from obra_colaboracao o join documento d using (doc_uid)
                join documento_unidade du using (doc_uid)
                where d.ano between ? and ?""", (a0, a1))


def pct(x: float) -> str:
    return f"{100 * x:.1f}%".replace(".", ",")


def mostrar(foco: str | None, a0: int, a1: int) -> None:
    with st.expander("Como estas contas são feitas", expanded=False):
        st.markdown(AJUDA)
    o = obras(a0, a1)
    if o.empty:
        st.info("Nenhuma publicação com autores registrados no período.")
        return
    ou = obras_unidade(a0, a1)
    base = o[o.doc_uid.isin(ou.loc[ou.unidade_id == foco, "doc_uid"])] if foco else o
    if base.empty:
        st.info(f"{dados.nome_unidade(foco)} não tem publicações com autores registrados no período.")
        return

    quem = dados.rotulo_unidade(foco) if foco else "Embrapa"
    c = st.columns(3)
    c[0].metric("Publicações com autores registrados", f"{len(base):,}".replace(",", "."))
    dif = 100 * ((base.n_externos > 0).mean() - (o.n_externos > 0).mean())
    c[1].metric("Com autores externos", pct((base.n_externos > 0).mean()),
                delta=f"{dif:+.1f}".replace(".", ",") + " p.p. em relação à Embrapa" if foco else None,
                delta_color="off")
    c[2].metric("Com mais de uma unidade", pct(base.varias_unidades.mean()))
    st.caption(f"Publicações (obras) de {a0} a {a1}" + (f" com participação de {dados.nome_unidade(foco)}." if foco
                                                         else ". Só publicações: a exportação não traz a equipe dos "
                                                              "projetos nem os autores das tecnologias."))

    # Composição ao longo do tempo ------------------------------------------------
    st.markdown(f"#### Com quem {'a ' + quem if foco else 'a Embrapa'} publica")
    passo = 5 if a1 - a0 >= 15 else 1
    comp = base.assign(periodo=(base.ano // passo) * passo)
    comp["periodo"] = comp.periodo.map(lambda p: f"{p}–{min(p + passo - 1, a1)}" if passo > 1 else str(p))
    comp = comp.groupby(["periodo", "categoria"]).size().reset_index(name="n")
    comp["Categoria"] = comp.categoria.map(CATS)
    comp["pct"] = 100 * comp.n / comp.groupby("periodo").n.transform("sum")
    fig = px.bar(comp, x="periodo", y="pct", color="Categoria", color_discrete_map=CORES,
                 category_orders={"Categoria": list(CATS.values()), "periodo": sorted(comp.periodo.unique())},
                 custom_data=["n"],
                 labels={"periodo": "", "pct": "% das publicações"}, height=430)
    fig.update_traces(hovertemplate="%{x}<br>%{y:.1f}% (%{customdata[0]} publicações)<extra></extra>")
    fig.update_layout(legend=dict(orientation="h", y=-0.15, title=None), margin=dict(t=10, l=0, r=10),
                      yaxis=dict(range=[0, 100], ticksuffix="%"))
    st.plotly_chart(fig, width="stretch")

    # Por unidade -------------------------------------------------------------------
    st.markdown("#### Por unidade")
    pu = ou.merge(o[["doc_uid", "n_externos"]], on="doc_uid").assign(ext=lambda d: d.n_externos > 0) \
        .groupby("unidade_id").agg(publicacoes=("doc_uid", "size"), ext=("ext", "mean")).reset_index()
    pu = pu[pu.publicacoes >= MIN_UNIDADE].assign(
        unidade=lambda d: d.unidade_id.map(dados.rotulo_unidade), pct=lambda d: 100 * d.ext).sort_values("pct")
    if pu.empty:
        st.caption(f"Nenhuma unidade com ao menos {MIN_UNIDADE} publicações no período.")
        return
    pu["destaque"] = pu.unidade_id.eq(foco).map({True: "Unidade em foco", False: "Demais unidades"})
    fig = px.bar(pu, x="pct", y="unidade", orientation="h", color="destaque",
                 color_discrete_map={"Unidade em foco": "#B23C00", "Demais unidades": "#F3B27A"},
                 category_orders={"unidade": pu.unidade.tolist()[::-1]}, custom_data=["publicacoes"],
                 labels={"pct": "% das publicações com autores externos", "unidade": ""},
                 height=max(380, 19 * len(pu) + 80))
    fig.add_vline(x=100 * (o.n_externos > 0).mean(), line_dash="dash", line_color="#5F6B6D",
                  annotation_text="Embrapa", annotation_position="top")
    fig.update_traces(hovertemplate="%{y}: %{x:.1f}% de %{customdata[0]} publicações<extra></extra>")
    fig.update_layout(showlegend=bool(foco), legend=dict(orientation="h", y=1.04, title=None),
                      margin=dict(t=30, l=0, r=10), xaxis=dict(range=[0, 100], ticksuffix="%"))
    st.plotly_chart(fig, width="stretch")
    st.caption(f"Unidades com ao menos {MIN_UNIDADE} publicações com autores registrados de {a0} a {a1}. "
               "Linha tracejada: Embrapa no mesmo período.")
