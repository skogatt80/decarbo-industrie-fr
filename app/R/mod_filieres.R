# Filières (in the Sites tab): emissions and sites by filière.

mod_filieres_ui <- function(id) {
  ns <- NS(id)
  bslib::layout_columns(
    col_widths = c(7, 5),
    bslib::card(full_screen = TRUE, bslib::card_body(chart_block(ns("chart"), "560px"))),
    bslib::card(bslib::card_header("Détail par filière"), reactable::reactableOutput(ns("table")))
  )
}

# One row per filière: sites, active sites, latest emissions and their share.
filiere_summary <- function(sites) {
  active <- sites$active %in% TRUE & !is.na(sites$ges)
  rows <- lapply(split(seq_len(nrow(sites)), sites$filiere), function(i) {
    data.frame(n_sites = length(i), n_active = sum(sites$active[i] %in% TRUE),
               emissions_t = sum(sites$ges[i][active[i]]),
               n_carbon_leakage = sum(sites$carbon_leakage[i] %in% TRUE))
  })
  out <- cbind(filiere = names(rows), do.call(rbind, rows))
  out$share_pct <- 100 * out$emissions_t / sum(out$emissions_t)
  rownames(out) <- NULL
  out[order(-out$emissions_t), , drop = FALSE]
}

mod_filieres_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    render_chart(output, "chart", function() {
      s <- ctx$sites()
      if (!any(s$active %in% TRUE & !is.na(s$ges))) return("Pas de données pour ce territoire")
      chart_filieres(s, title = "Émissions par filière")
    }, width = 8.4, height = 5.8)
    output$table <- reactable::renderReactable({
      s <- ctx$sites()
      req(nrow(s) > 0)
      data_table(filiere_summary(s), searchable = FALSE, columns = list(
        filiere = reactable::colDef(name = "Filière", minWidth = 140),
        n_sites = reactable::colDef(name = "Sites"),
        n_active = reactable::colDef(name = "Actifs"),
        emissions_t = number_col("Émissions (t CO2e)"),
        n_carbon_leakage = reactable::colDef(name = "Exposés aux fuites"),
        share_pct = number_col("Part (%)", 1)
      ))
    })
  })
}
