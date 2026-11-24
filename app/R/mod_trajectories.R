# Trajectoires: gaps to the targets by perimeter, TOP 50 contracts, largest
# emitters; with the private overlay, the gap left once the roadmap projects
# are counted.

mod_trajectories_ui <- function(id) {
  ns <- NS(id)
  bslib::layout_columns(
    col_widths = c(3, 9),
    htmltools::div(class = "rail", uiOutput(ns("kpis"))),
    bslib::navset_card_underline(
      full_screen = TRUE,
      bslib::nav_panel(
        "Par périmètre",
        chart_block(ns("trajectory"), "480px",
                    selectInput(ns("perimeter"), NULL, c("Tous les sites" = "all", PERIMETERS),
                                width = "300px"))
      ),
      bslib::nav_panel(
        "Contrats TOP 50",
        chart_block(ns("contracts"), "480px"),
        reactable::reactableOutput(ns("contracts_table"))
      ),
      bslib::nav_panel("Plus gros émetteurs", chart_block(ns("top"), "620px"))
    )
  )
}

mod_trajectories_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    is_perim <- function(s, p) s$perimeter %in% p
    progress <- reactive(contract_progress(ctx$sites()))

    output$kpis <- renderUI({
      s <- ctx$sites()
      validate(need(nrow(s) > 0, "Aucun site dans ce territoire."))
      tr <- data$trajectories
      gap_stat <- function(title, trajectory, keep) {
        g <- gap_to_target(s, trajectory, keep)
        stat(title, fmt_pct(g$gap_pct), paste0(trajectory$label, ", ", g$label),
             gap_status(g$gap_pct))
      }
      pr <- progress()
      ahead <- sum(pr$status %in% "en avance")
      compared <- sum(pr$status %in% c("en avance", "en retard"))
      items <- list(
        gap_stat("TOP 50 national", tr$plan50, is_perim(s, PERIMETERS[1])),
        gap_stat("Industriels soumis à l'ETS", tr$ets, is_perim(s, PERIMETERS[3])),
        gap_stat("Tous les sites", tr[[ctx$snbc()]], TRUE),
        if (!is.null(cop <- regional_target(data, ctx$terr()))) {
          gap_stat("COP régionale (interne)", cop, TRUE)
        },
        stat("Contrats TOP 50 en avance", sprintf("%d / %d", ahead, compared),
             sprintf("%d contrats dans le territoire, %d comparables", nrow(pr), compared))
      )
      projects <- territory_projects(data, s, ctx$terr())
      if (!is.null(projects)) {
        rg <- roadmap_gap(s, projects, tr$plan50, is_perim(s, PERIMETERS[1]))
        items <- c(items, list(stat(
          "TOP 50 : écart restant en 2030", if (is.na(rg$remaining_t)) "n.d." else
            format_tonnes(max(rg$remaining_t, 0)),
          "Après les projets des feuilles de route, pondérés (données internes)",
          gap_status(rg$remaining_pct)
        )))
      }
      stats_rail(items)
    })

    render_chart(output, "trajectory", function() {
      s <- ctx$sites()
      p <- input$perimeter %||% "all"
      keep <- if (p == "all") TRUE else is_perim(s, p)
      if (!has_emissions(s, keep)) return("Pas de données pour ce périmètre")
      traj <- if (p == "all") data$trajectories[[ctx$snbc()]] else
        trajectory_for_perimeter(p, data$trajectories, ctx$snbc())
      chart_trajectory(s, traj, keep, title = if (p == "all") "Tous les sites" else p,
                       projects = territory_projects(data, s, ctx$terr()),
                       secondary = if (p == "all") regional_target(data, ctx$terr()))
    }, width = 10.5, height = 4.8)

    render_chart(output, "contracts", function() {
      pr <- progress()
      if (nrow(pr) == 0 || all(is.na(pr$change_pct))) {
        return("Aucun contrat TOP 50 comparable dans ce territoire")
      }
      chart_contract_progress(pr)
    }, width = 10.5, height = 4.8)

    output$contracts_table <- reactable::renderReactable({
      pr <- progress()
      req(nrow(pr) > 0)
      d <- pr[, c("objective_scope", "n_sites", "base_year", "change_pct", "expected_pct",
                  "target_2030_central_pct", "target_2030_ambitious_pct", "status", "contract")]
      data_table(d, columns = list(
        objective_scope = reactable::colDef(name = "Périmètre de l'objectif", minWidth = 200),
        n_sites = reactable::colDef(name = "Sites"),
        base_year = reactable::colDef(name = "Année de base"),
        change_pct = number_col("Évolution observée (%)", 1),
        expected_pct = number_col("Chemin vers 2030 (%)", 1),
        target_2030_central_pct = number_col("Objectif 2030 central (%)"),
        target_2030_ambitious_pct = number_col("Objectif 2030 ambitieux (%)"),
        status = reactable::colDef(name = "Statut"),
        contract = reactable::colDef(name = "Contrat", cell = function(url) {
          htmltools::a(href = url, target = "_blank", "PDF")
        })
      ))
    })

    render_chart(output, "top", function() {
      s <- ctx$sites()
      if (!has_emissions(s)) return("Pas de données pour ce territoire")
      chart_top_emitters(s, n = 12)
    }, width = 10.5, height = 6.2)
  })
}
