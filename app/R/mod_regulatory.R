# Réglementation: carbon leakage exposure, carbon exposure (verified emissions
# minus free allocation, valued at an allowance price chosen by the user) and,
# with the private overlay, the climate-neutrality plans (PNC).

mod_regulatory_ui <- function(id, data) {
  ns <- NS(id)
  by <- c("Par périmètre" = "perimeter", "Par filière" = "filiere")
  segmented <- function(input_id) {
    htmltools::div(class = "segmented", radioButtons(ns(input_id), NULL, by, inline = TRUE))
  }
  tagList(
    uiOutput(ns("kpis")),
    bslib::layout_columns(
      col_widths = c(6, 6),
      bslib::card(full_screen = TRUE,
                  bslib::card_body(chart_block(ns("leakage"), "440px", segmented("leakage_by")))),
      bslib::card(full_screen = TRUE, bslib::card_body(chart_block(
        ns("exposure"), "440px",
        numericInput(ns("price"), "Prix du quota (€/t, hypothèse)", value = 70, min = 0, step = 5,
                     width = "220px")
      )))
    ),
    if (!is.null(data$private)) {
      bslib::card(
        full_screen = TRUE,
        bslib::card_header("Plans de neutralité climatique (données internes)"),
        chart_block(ns("pnc"), "380px", segmented("pnc_by"))
      )
    },
    htmltools::div(
      class = "note",
      htmltools::h2("Comment lire ces graphiques"),
      htmltools::p(
        "Fuites de carbone : la classe NACE du site figure dans la liste de la décision",
        "déléguée (UE) 2019/708. « n.d. » : NACE inconnue, ou seuls certains produits de la",
        "classe sont exposés."
      ),
      htmltools::p(
        "Exposition carbone : émissions vérifiées moins quotas gratuits, pour la dernière année",
        "vérifiée. Un déficit doit être couvert par des quotas achetés ; son coût dépend du prix",
        "du quota, saisi ici comme hypothèse. Les quotas gratuits des secteurs couverts par le",
        "mécanisme d'ajustement carbone aux frontières (MACF) diminuent de 2026 à 2034."
      )
    )
  )
}

mod_regulatory_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    exposure <- reactive({
      e <- carbon_exposure(data$tables$emissions, data$tables$allocations,
                           eua_price_eur = max(input$price %||% 0, 0, na.rm = TRUE))
      e[e$site_id %in% ctx$sites()$site_id, , drop = FALSE]
    })

    output$kpis <- renderUI({
      s <- ctx$sites()
      validate(need(nrow(s) > 0, "Aucun site dans ce territoire."))
      e <- exposure()
      deficit <- e$shortfall_t > 0
      year <- if (nrow(e)) e$year[1] else NA
      stats_row(
        stat("Exposés aux fuites de carbone", fmt_int(sum(s$carbon_leakage %in% TRUE)),
             sprintf("sur %s sites (%s de NACE non concluante)", fmt_int(nrow(s)),
                     fmt_int(sum(is.na(s$carbon_leakage))))),
        stat("Déficit de quotas gratuits", format_tonnes(sum(e$shortfall_t[deficit])),
             sprintf("%s sites ETS en déficit, %s", fmt_int(sum(deficit)), year)),
        stat("Coût du déficit", fmt_meur(sum(e$cost_eur[deficit], na.rm = TRUE)),
             sprintf("au prix de %s €/t", input$price %||% 0))
      )
    })

    render_chart(output, "leakage", function() {
      s <- ctx$sites()
      if (nrow(s) == 0) return("Pas de données pour ce territoire")
      chart_flag(s, "carbon_leakage", input$leakage_by %||% "perimeter")
    }, width = 6.9, height = 4.6)

    render_chart(output, "exposure", function() {
      e <- exposure()
      if (nrow(e) == 0) return("Aucun site soumis à l'EU ETS dans ce territoire")
      chart_carbon_exposure(e, ctx$sites())
    }, width = 6.9, height = 4.6)

    render_chart(output, "pnc", function() {
      s <- ctx$sites()
      if (nrow(s) == 0 || is.null(s$pnc)) return("Pas de données pour ce territoire")
      chart_flag(s, "pnc", input$pnc_by %||% "perimeter",
                 title = "Sites soumis à un plan de neutralité climatique")
    }, width = 13, height = 3.6)
  })
}
