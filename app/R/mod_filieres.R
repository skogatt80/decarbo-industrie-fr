# Filières et secteurs (in the Sites tab): emissions and sites by filière,
# inventory sector or industrial zone; with the private overlay, also by
# internal SECTEN or CITEPA sector and by internal basin.

BREAKDOWNS <- c("Filière" = "filiere", "Secteur de l'inventaire" = "inventory_sector",
                "Zone industrielle" = "zone")
PRIVATE_BREAKDOWNS <- c("SECTEN (interne)" = "private_secten",
                        "CITEPA (interne)" = "private_citepa", "Bassin (interne)" = "private_basin")
# "Émissions par ...", "Détail par ..."
BREAKDOWN_NOUNS <- c(filiere = "filière", inventory_sector = "secteur de l'inventaire",
                     zone = "zone industrielle", private_secten = "secteur SECTEN (interne)",
                     private_citepa = "secteur CITEPA (interne)",
                     private_basin = "bassin (interne)")

# Breakdowns offered: the public ones, and the internal ones filled for some site.
breakdown_choices <- function(sites) {
  filled <- vapply(PRIVATE_BREAKDOWNS, function(col) {
    !is.null(sites[[col]]) && any(!is.na(sites[[col]]) & nzchar(trimws(sites[[col]])))
  }, logical(1))
  c(BREAKDOWNS, PRIVATE_BREAKDOWNS[filled])
}

mod_filieres_ui <- function(id, data) {
  ns <- NS(id)
  tagList(
    htmltools::div(
      class = "toolbar",
      htmltools::div(class = "segmented",
                     radioButtons(ns("by"), "Répartition", breakdown_choices(data$sites),
                                  inline = TRUE))
    ),
    bslib::layout_columns(
      col_widths = c(7, 5),
      bslib::card(full_screen = TRUE, bslib::card_body(chart_block(ns("chart"), "560px"))),
      bslib::card(bslib::card_header(textOutput(ns("table_title"), inline = TRUE)),
                  reactable::reactableOutput(ns("table")))
    )
  )
}

# One row per group: sites, active sites, latest emissions and their share.
breakdown_summary <- function(sites, groups) {
  active <- sites$active %in% TRUE & !is.na(sites$ges)
  rows <- lapply(split(seq_len(nrow(sites)), groups), function(i) {
    data.frame(n_sites = length(i), n_active = sum(sites$active[i] %in% TRUE),
               emissions_t = sum(sites$ges[i][active[i]]),
               n_carbon_leakage = sum(sites$carbon_leakage[i] %in% TRUE))
  })
  out <- cbind(group = names(rows), do.call(rbind, rows))
  out$share_pct <- 100 * out$emissions_t / sum(out$emissions_t)
  rownames(out) <- NULL
  out[order(-out$emissions_t), , drop = FALSE]
}

mod_filieres_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    by <- reactive(input$by %||% "filiere")
    noun <- reactive(BREAKDOWN_NOUNS[[by()]])
    groups <- reactive(site_groups(ctx$sites(), by(), data$zones))

    render_chart(output, "chart", function() {
      s <- ctx$sites()
      if (!any(s$active %in% TRUE & !is.na(s$ges))) return("Pas de données pour ce territoire")
      chart_breakdown(s, groups(), paste("Émissions par", noun()),
                      if (by() == "filiere") FILIERE_COLORS)
    }, width = 8.4, height = 5.8)
    output$table_title <- renderText(paste("Détail par", noun()))
    output$table <- reactable::renderReactable({
      s <- ctx$sites()
      req(nrow(s) > 0)
      data_table(breakdown_summary(s, groups()), searchable = FALSE, columns = list(
        group = reactable::colDef(name = paste0(toupper(substr(noun(), 1, 1)),
                                                substring(noun(), 2)), minWidth = 140),
        n_sites = reactable::colDef(name = "Sites"),
        n_active = reactable::colDef(name = "Actifs"),
        emissions_t = number_col("Émissions (t CO2e)"),
        n_carbon_leakage = reactable::colDef(name = "Exposés aux fuites"),
        share_pct = number_col("Part (%)", 1)
      ))
    })
  })
}
