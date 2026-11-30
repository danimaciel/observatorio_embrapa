# Figuras para slides (16:9): unidades × portfólios, colaboração interna e parcerias externas
#
# Fonte: banco do app (data/processed/observatorio_app.duckdb) e parquets do pipeline; exportação indicada em `meta`.
#  1. Unidades × portfólios: mesma matriz da página Programação (desafio mais aderente por SBERT, confiança alta e
#     média, projetos + publicações + tecnologias desde 2024; % da produção de cada unidade; unidades com ≥ 10 docs).
#  2. Colaboração interna: obras (publicações) com duas ou mais unidades da Embrapa (aresta_unidade, camada
#     publicações: unidade depositante ou afiliação do autor identificado na época).
#  3. Parcerias externas: obras com ao menos um autor cuja assinatura não corresponde a ninguém da base de pessoas
#     da Embrapa (nível D da resolução de identidade). Não há afiliação institucional no Redape: "de fora" = "não
#     identificado como pessoa da Embrapa". Níveis A e B (identificados) e C (ambíguo entre pessoas da Embrapa)
#     contam como Embrapa. Para cada posição de autor, vale o melhor nível entre os registros da mesma obra.
#  4. Painel único com 2 e 3.
#
# Uso (PowerShell, na raiz do Observatório):
#   & "C:/Program Files/R/R-4.5.1/bin/Rscript.exe" relatorios/figuras_slides/figuras_unidades_parcerias.R
# Saídas em relatorios/figuras_slides/: PNG (300 dpi) e PDF de cada figura, e numeros_figuras.csv.

suppressPackageStartupMessages({
  library(DBI); library(dplyr); library(ggplot2); library(ggraph); library(igraph); library(grid)
})

SAI <- "relatorios/figuras_slides"
P <- "data/processed"
con <- dbConnect(duckdb::duckdb(), file.path(P, "observatorio_app.duckdb"), read_only = TRUE)
q <- function(sql) dbGetQuery(con, sql)
EXP <- q("select * from meta")[1, 1]
FONTE <- sprintf("Fonte: Observatório de Pesquisa da Embrapa, com dados do Redape (exportação %s).", EXP)

VERDE <- "#1B5E20"; VERDE2 <- "#43A047"; CINZA <- "#5F6B6D"; LARANJA <- "#E07B00"
tema <- theme_minimal(base_size = 13, base_family = "sans") +
  theme(plot.title = element_text(face = "bold", size = 20, colour = VERDE),
        plot.subtitle = element_text(size = 12.5, colour = CINZA, margin = margin(b = 10)),
        plot.caption = element_text(size = 9, colour = CINZA, hjust = 0),
        plot.title.position = "plot", plot.caption.position = "plot",
        panel.grid.minor = element_blank(), plot.background = element_rect(fill = "white", colour = NA),
        plot.margin = margin(18, 22, 12, 22))
fmt <- function(x, d = 0) formatC(x, format = "f", digits = d, big.mark = ".", decimal.mark = ",")
salvar <- function(g, nome, w = 13.333, h = 7.5) {
  ggsave(file.path(SAI, paste0(nome, ".png")), g, width = w, height = h, dpi = 300, device = ragg::agg_png, bg = "white")
  ggsave(file.path(SAI, paste0(nome, ".pdf")), g, width = w, height = h, device = cairo_pdf, bg = "white")
}
un <- q("select unidade_id, replace(nome_atual, 'Embrapa ', '') rotulo, categoria from unidade")
rot <- setNames(un$rotulo, un$unidade_id)
numeros <- list()
num <- function(fig, medida, valor, etapa) numeros[[length(numeros) + 1]] <<-
  data.frame(figura = fig, medida = medida, valor = valor, etapa = etapa)

# 1. Unidades × portfólios ------------------------------------------------------------------------------------
part <- q("select distinct du.doc_uid, du.unidade_id, de.portfolio
           from doc_desafio dd join documento d using (doc_uid) join documento_unidade du using (doc_uid)
           join desafio de using (desafio_id)
           where dd.rank = 1 and dd.confianca in ('alta', 'media')")
m <- part |> count(unidade_id, portfolio, name = "n") |> group_by(unidade_id) |>
  mutate(tot = sum(n), pct = 100 * n / tot) |> ungroup() |> filter(tot >= 10)
ord_p <- part |> distinct(doc_uid, portfolio) |> count(portfolio) |> arrange(desc(n)) |> pull(portfolio)
dom <- m |> group_by(unidade_id) |> slice_max(pct, n = 1, with_ties = FALSE) |> ungroup() |>
  mutate(p = match(portfolio, ord_p)) |> arrange(p, desc(pct))
m <- m |> mutate(un = factor(rot[unidade_id], levels = rot[dom$unidade_id]),
                 portfolio = factor(portfolio, levels = rev(ord_p)))
num(1, "documentos (desde 2024, confiança alta e média)", n_distinct(part$doc_uid), "doc_desafio rank 1")
num(1, "unidades com ≥ 10 documentos", n_distinct(m$unidade_id), "matriz")
g1 <- ggplot(m, aes(un, portfolio, fill = pct)) +
  geom_tile(colour = "white", linewidth = 0.6) +
  geom_text(aes(label = ifelse(pct >= 1, fmt(pct), ""), colour = pct >= 45), size = 2.7) +
  scale_colour_manual(values = c(`FALSE` = "#1F2A2B", `TRUE` = "white"), guide = "none") +
  scale_fill_gradient(low = "#F1F8E9", high = VERDE, limits = c(0, 100), name = "% da produção\nda unidade") +
  scale_x_discrete(position = "top") +
  labs(title = "Como cada unidade distribui sua produção entre os portfólios",
       subtitle = sprintf(paste0("Cada coluna é uma unidade e soma 100%%; unidades agrupadas pelo portfólio em que mais produzem.\n",
                                 "%s documentos desde 2024 (projetos, publicações e tecnologias)."),
                          fmt(n_distinct(part$doc_uid))),
       caption = paste(FONTE, "Portfólio pelo Desafio para Inovação mais próximo em conteúdo (SBERT),\nconfiança alta e",
                       "média; aderência de conteúdo, não vínculo formal. Um documento com várias unidades conta para cada uma.",
                       "Unidades com ao menos 10 documentos."),
       x = NULL, y = NULL) +
  tema + theme(axis.text.x.top = element_text(angle = 90, hjust = 0, vjust = 0.5, size = 9.5),
               axis.text.y = element_text(size = 11.5, colour = "#1F2A2B"), panel.grid = element_blank(),
               legend.position = "right", legend.title = element_text(size = 10))
salvar(g1, "1_unidades_portfolios")

# Base de obras: autores (Embrapa × de fora) e unidades --------------------------------------------------------
# Classificação de cada obra feita pelo pipeline (tabela obra_colaboracao, a mesma da página Redes do app)
ob <- q("
  select d.doc_uid, d.ano, coalesce(o.n_autores, 0) n_aut, coalesce(o.n_externos, 0) n_ext,
         coalesce(o.varias_unidades, false) multi
  from documento d left join obra_colaboracao o using (doc_uid)
  where d.tipo_doc = 'publicacao'")
ob <- ob |> mutate(externo = n_ext > 0,
                   cat = case_when(n_aut == 0 ~ "sem autor",
                                   !externo & !multi ~ "Só autores da Embrapa, de uma unidade",
                                   !externo & multi ~ "Só autores da Embrapa, de mais de uma unidade",
                                   externo & !multi ~ "Uma unidade da Embrapa e autores externos",
                                   TRUE ~ "Mais de uma unidade da Embrapa e autores externos"))
oa <- filter(ob, n_aut > 0)
num(0, "obras (publicações)", nrow(ob), "documento, tipo publicação")
num(0, "obras com autores registrados", nrow(oa), "doc_pessoa")
num(2, "obras com ≥ 2 unidades", sum(ob$multi), "aresta_unidade, camada publicações")
num(3, "obras com ≥ 1 autor de fora", sum(oa$externo), "nível D em alguma posição de autor")
for (k in unique(oa$cat)) num(4, k, sum(oa$cat == k), "obras com autores registrados")

# participação das unidades nas obras
du <- q("select distinct doc_uid, unidade_id from documento_unidade where doc_uid like 'OB:%'")
por_un <- du |> inner_join(oa, by = "doc_uid") |> group_by(unidade_id) |>
  summarise(obras = n(), pct_ext = 100 * mean(externo), pct_multi = 100 * mean(multi), .groups = "drop")

# 2. Rede interna ----------------------------------------------------------------------------------------------
ar <- q("select unidade1, unidade2, sum(peso) obras from aresta_unidade where camada = 'publicacoes' group by 1, 2")
num(2, "pares de unidades com ao menos uma obra em comum", nrow(ar), "aresta_unidade")
LIM <- 25
arf <- filter(ar, obras >= LIM)
nos <- por_un |> filter(unidade_id %in% c(arf$unidade1, arf$unidade2)) |>
  mutate(rotulo = rot[unidade_id], grau = sapply(unidade_id, \(u) sum(ar$obras[ar$unidade1 == u | ar$unidade2 == u])))
num(2, sprintf("pares com ≥ %d obras em comum (desenhados)", LIM), nrow(arf), "aresta_unidade")
gr <- graph_from_data_frame(arf, vertices = nos, directed = FALSE)
set.seed(2026)
lay <- create_layout(gr, layout = "stress", weights = NA)

rede <- function(cor_por_externo = FALSE) {
  g <- ggraph(lay) +
    geom_edge_link(aes(width = obras, alpha = obras), colour = VERDE2) +
    scale_edge_width(range = c(0.3, 4), name = "Publicações em comum") +
    scale_edge_alpha(range = c(0.25, 0.8), guide = "none") +
    scale_size_area(max_size = 13, name = "Publicações da unidade", labels = \(x) fmt(x))
  g <- if (cor_por_externo) {
    g + geom_node_point(aes(size = obras, fill = pct_ext), shape = 21, colour = "white", stroke = 0.6) +
      scale_fill_gradient(low = "#FFE0B2", high = "#B23C00", name = "% das publicações\ncom autores externos",
                          labels = \(x) paste0(fmt(x), "%"))
  } else {
    g + geom_node_point(aes(size = obras), shape = 21, fill = VERDE, colour = "white", stroke = 0.6)
  }
  # rótulos depois dos círculos, afastados deles
  g + geom_node_text(aes(label = rotulo), repel = TRUE, size = 3.3, colour = "#1F2A2B", family = "sans",
                     bg.color = "white", bg.r = 0.12, max.overlaps = Inf, seed = 1,
                     point.padding = unit(0.8, "lines"), box.padding = unit(0.3, "lines"), min.segment.length = Inf)
}
tot_multi <- sum(ob$multi)
g2 <- rede() +
  labs(title = "Colaboração entre unidades da Embrapa",
       subtitle = sprintf(paste0("%s publicações (%s%% do acervo) envolvem duas ou mais unidades. ",
                                 "Ligações entre pares com ao menos %d publicações em comum."),
                          fmt(tot_multi), fmt(100 * tot_multi / nrow(ob), 1), LIM),
       caption = paste(FONTE, "Unidade = depositante da publicação ou afiliação do autor identificado na época.",
                       "Acervo completo de publicações.")) +
  tema + theme(axis.text = element_blank(), panel.grid = element_blank(), axis.title = element_blank(),
               legend.position = "right")
salvar(g2, "2_colaboracao_interna")

# 3. Parcerias externas ----------------------------------------------------------------------------------------
serie <- oa |> filter(ano >= 1980, ano <= 2025) |> group_by(ano) |>
  summarise(pct = 100 * mean(externo), n = n(), .groups = "drop")
pct_tot <- 100 * mean(oa$externo)
ga <- ggplot(serie, aes(ano, pct)) +
  geom_area(fill = LARANJA, alpha = 0.15) + geom_line(colour = LARANJA, linewidth = 1.2) +
  geom_hline(yintercept = pct_tot, linetype = "dashed", colour = CINZA) +
  annotate("text", x = 1981, y = pct_tot + 3, hjust = 0, size = 3.6, colour = CINZA,
           label = sprintf("acervo todo: %s%%", fmt(pct_tot))) +
  scale_y_continuous(limits = c(0, 100), labels = \(x) paste0(x, "%")) +
  labs(title = "Ao longo do tempo", subtitle = "% das publicações de cada ano com autores de fora", x = NULL, y = NULL) +
  tema + theme(plot.title = element_text(size = 15), plot.subtitle = element_text(size = 11))
pu <- por_un |> filter(obras >= 300) |> arrange(pct_ext) |> mutate(rotulo = factor(rot[unidade_id], levels = rot[unidade_id]))
num(3, "unidades com ≥ 300 obras (painel por unidade)", nrow(pu), "documento_unidade")
gb <- ggplot(pu, aes(pct_ext, rotulo)) +
  geom_segment(aes(x = 0, xend = pct_ext, yend = rotulo), colour = "#F3C99A", linewidth = 0.8) +
  geom_point(colour = LARANJA, size = 2.3) +
  geom_vline(xintercept = pct_tot, linetype = "dashed", colour = CINZA) +
  scale_x_continuous(limits = c(0, 100), labels = \(x) paste0(x, "%"), expand = c(0, 0)) +
  labs(title = "Por unidade", subtitle = "% das publicações da unidade com autores de fora (unidades com ≥ 300)",
       x = NULL, y = NULL) +
  tema + theme(plot.title = element_text(size = 15), plot.subtitle = element_text(size = 11),
               axis.text.y = element_text(size = 7.6), panel.grid.major.y = element_blank())

painel <- function(arquivo, titulo, subtitulo, rodape, esquerda, direita, larg = c(0.55, 0.45)) {
  desenhar <- function() {
    grid.newpage()
    grid.rect(gp = gpar(fill = "white", col = NA))
    pushViewport(viewport(layout = grid.layout(4, 2, widths = unit(larg, "null"),
                                               heights = unit(c(0.8, 0.65, 1, 0.6), c("in", "in", "null", "in")))))
    grid.text(titulo, x = unit(0.3, "in"), y = 0.35, hjust = 0, vp = viewport(layout.pos.row = 1, layout.pos.col = 1:2),
              gp = gpar(fontsize = 20, fontface = "bold", col = VERDE, fontfamily = "sans"))
    grid.text(subtitulo, x = unit(0.3, "in"), y = 0.6, hjust = 0, vp = viewport(layout.pos.row = 2, layout.pos.col = 1:2),
              gp = gpar(fontsize = 12.5, col = CINZA, fontfamily = "sans", lineheight = 1.15))
    print(esquerda, vp = viewport(layout.pos.row = 3, layout.pos.col = 1))
    print(direita, vp = viewport(layout.pos.row = 3, layout.pos.col = 2))
    grid.text(rodape, x = unit(0.3, "in"), y = 0.55, hjust = 0, vp = viewport(layout.pos.row = 4, layout.pos.col = 1:2),
              gp = gpar(fontsize = 8.5, col = CINZA, fontfamily = "sans", lineheight = 1.1))
  }
  ragg::agg_png(file.path(SAI, paste0(arquivo, ".png")), width = 13.333, height = 7.5, units = "in", res = 300)
  desenhar(); invisible(dev.off())
  cairo_pdf(file.path(SAI, paste0(arquivo, ".pdf")), width = 13.333, height = 7.5)
  desenhar(); invisible(dev.off())
}
NOTA_EXT <- paste("\n\"De fora\" = autor cuja assinatura não corresponde a ninguém da base de pessoas da Embrapa (o Redape não traz",
                  "afiliação). Inclui parceiros externos e, em menor parte,\nempregados não identificados (assinatura grafada de outro",
                  "jeito); homônimos de empregados contam como Embrapa.")
painel("3_parcerias_externas", "Publicações da Embrapa com autores de fora",
       sprintf("%s%% das publicações (%s de %s com autores registrados) têm ao menos um autor que não é da Embrapa.",
               fmt(pct_tot), fmt(sum(oa$externo)), fmt(nrow(oa))),
       paste(FONTE, NOTA_EXT, "2025 ainda pode crescer com depósitos atrasados."),
       ga, gb, larg = c(0.58, 0.42))

# 4. Painel único: interna + externa ---------------------------------------------------------------------------
CATS <- c("Só autores da Embrapa, de uma unidade", "Só autores da Embrapa, de mais de uma unidade",
          "Uma unidade da Embrapa e autores externos", "Mais de uma unidade da Embrapa e autores externos")
CORES <- setNames(c("#A5D6A7", VERDE, "#FFCC80", "#B23C00"), CATS)
comp <- oa |> filter(ano >= 1980, ano <= 2025) |> mutate(periodo = paste0(5 * (ano %/% 5), "–", 5 * (ano %/% 5) + 4),
                                                         periodo = ifelse(periodo == "2025–2029", "2025", periodo)) |>
  count(periodo, cat) |> group_by(periodo) |> mutate(pct = 100 * n / sum(n)) |> ungroup() |>
  mutate(cat = factor(cat, levels = rev(CATS)))
tot_cat <- oa |> count(cat) |> mutate(pct = 100 * n / sum(n))
gr4 <- rede(TRUE) + labs(title = "Rede interna e abertura a parceiros",
                         subtitle = sprintf("Ligações: pares de unidades com ≥ %d publicações em comum · cor: %% com autores de fora", LIM)) +
  tema + theme(axis.text = element_blank(), panel.grid = element_blank(), axis.title = element_blank(),
               plot.title = element_text(size = 15), plot.subtitle = element_text(size = 10.5),
               legend.position = "inside", legend.position.inside = c(0.99, 0.02), legend.justification = c(1, 0),
               legend.title = element_text(size = 9), legend.text = element_text(size = 8),
               legend.key.size = unit(0.4, "cm")) +
  guides(size = "none", edge_width = "none")
gc <- ggplot(comp, aes(periodo, pct, fill = cat)) +
  geom_col(width = 0.78, colour = "white", linewidth = 0.3) +
  scale_fill_manual(values = CORES, breaks = CATS, name = NULL) +
  scale_y_continuous(labels = \(x) paste0(x, "%"), expand = c(0, 0)) +
  labs(title = "Com quem a Embrapa publica", subtitle = "% das publicações de cada período", x = NULL, y = NULL) +
  tema + theme(plot.title = element_text(size = 15), plot.subtitle = element_text(size = 11),
               axis.text.x = element_text(angle = 45, hjust = 1, size = 9), legend.position = "bottom",
               legend.text = element_text(size = 9.5), panel.grid.major.x = element_blank()) +
  guides(fill = guide_legend(ncol = 1))
p <- setNames(fmt(tot_cat$pct, 1), tot_cat$cat)
painel("4_interna_e_externa", "Produção científica da Embrapa: dentro e fora",
       sprintf(paste0("No acervo: %s%% só com autores de uma unidade · %s%% com várias unidades, sem autores de fora ·\n",
                      "%s%% com autores de fora (%s%% delas também com várias unidades). ",
                      "Círculo = publicações da unidade; espessura = publicações em comum."),
               p[CATS[1]], p[CATS[2]], fmt(sum(oa$externo) / nrow(oa) * 100, 1),
               fmt(100 * sum(oa$cat == CATS[4]) / sum(oa$externo), 1)),
       paste(FONTE, NOTA_EXT), gr4, gc, larg = c(0.57, 0.43))

# Versões limpas (só título, imagem e legenda, para slides): sem título, subtítulo, rodapé nem anotações ----
# Só um título simples em cada uma.
sem_texto <- labs(title = NULL, subtitle = NULL, caption = NULL)
limpo <- theme(plot.margin = margin(12, 16, 12, 16),
               plot.title = element_text(face = "bold", size = 18, colour = "#1F2A2B", margin = margin(b = 12)))
TIT <- c("Produção das unidades por portfólio, desde 2024",
         "Colaboração entre unidades da Embrapa nas publicações",
         "Publicações da Embrapa com autores externos",
         "Colaboração entre unidades e com autores externos nas publicações da Embrapa")
salvar(g1 + sem_texto + labs(title = TIT[1]) + limpo, "1_unidades_portfolios_limpa")
salvar(g2 + sem_texto + labs(title = TIT[2]) + limpo, "2_colaboracao_interna_limpa")
lado_a_lado <- function(arquivo, esquerda, direita, larg, titulo) {
  desenhar <- function() {
    grid.newpage()
    grid.rect(gp = gpar(fill = "white", col = NA))
    pushViewport(viewport(layout = grid.layout(2, 2, widths = unit(larg, "null"),
                                               heights = unit(c(0.65, 1), c("in", "null")))))
    grid.text(titulo, x = unit(0.22, "in"), y = 0.4, hjust = 0, vp = viewport(layout.pos.row = 1, layout.pos.col = 1:2),
              gp = gpar(fontsize = 18, fontface = "bold", col = "#1F2A2B", fontfamily = "sans"))
    print(esquerda, vp = viewport(layout.pos.row = 2, layout.pos.col = 1))
    print(direita, vp = viewport(layout.pos.row = 2, layout.pos.col = 2))
  }
  ragg::agg_png(file.path(SAI, paste0(arquivo, ".png")), width = 13.333, height = 7.5, units = "in", res = 300)
  desenhar(); invisible(dev.off())
  cairo_pdf(file.path(SAI, paste0(arquivo, ".pdf")), width = 13.333, height = 7.5)
  desenhar(); invisible(dev.off())
}
ga_l <- ga; ga_l$layers <- ga_l$layers[1:2]   # sem a linha e o texto "acervo todo"
gb_l <- gb; gb_l$layers <- gb_l$layers[1:2]   # sem a linha de referência
lado_a_lado("3_parcerias_externas_limpa", ga_l + sem_texto + limpo, gb_l + sem_texto + limpo, c(0.58, 0.42), TIT[3])
lado_a_lado("4_interna_e_externa_limpa", gr4 + sem_texto + limpo, gc + sem_texto + limpo, c(0.57, 0.43), TIT[4])

write.csv(do.call(rbind, numeros), file.path(SAI, "numeros_figuras.csv"), row.names = FALSE, fileEncoding = "UTF-8")
print(do.call(rbind, numeros))
dbDisconnect(con, shutdown = TRUE)
