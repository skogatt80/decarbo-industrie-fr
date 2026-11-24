# Zones industrielles: the industrial zones of the territory (ZIBaC laureates,
# emissions, gap to their target); once a zone is the territory, its key figures,
# its trajectory against its own target (ZIBaC) or the SNBC, and its sites.

mod_zones_ui <- function(id) {
  ns <- NS(id)
  uiOutput(ns("page"))
}

mod_zones_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    ns <- session$ns
    is_zone <- reactive(ctx$terr()$level == "zone")
    trajectory <- reactive({
      req(is_zone())
      zone_trajectory(ctx$terr()$code, data$zones, data$trajectories, ctx$snbc())
    })

    output$page <- renderUI({
      if (!is_zone()) {
        return(bslib::card(
          bslib::card_header("Zones industrielles du territoire"),
          htmltools::p(class = "chart-subtitle",
                       "ZIBaC : lauréat confirmé de l'appel à projets « Zones industrielles bas ",
                       "carbone ». Cible : objectif propre de la zone s'il est publié, sinon la ",
                       "SNBC. « Voir » fait de la zone le territoire de tous les onglets."),
          reactable::reactableOutput(ns("overview"))
        ))
      }
      bslib::layout_columns(
        col_widths = c(3, 9),
        htmltools::div(class = "rail", uiOutput(ns("kpis"))),
        bslib::navset_card_underline(
          full_screen = TRUE,
          bslib::nav_panel("Trajectoire", chart_block(ns("trajectory"), "480px")),
          if (has_private_projects(data)) {
            bslib::nav_panel("Impact des projets", chart_block(ns("impact"), "480px"))
          },
          bslib::nav_panel("Sites de la zone", reactable::reactableOutput(ns("sites")))
        )
      )
    })

    output$overview <- reactable::renderReactable({
      z <- zone_overview(data$sites, ctx$terr(), data$zones, data$trajectories, ctx$snbc())
      validate(need(nrow(z) > 0, "Aucune zone industrielle dans ce territoire."))
      d <- data.frame(
        go = z$zone_id, zone = z$zone_name, zibac = ifelse(z$zibac, "Lauréat", "—"),
        n_sites = z$n_sites, emissions_t = z$emissions_t, year = z$year,
        change = round(z$change_2019_pct, 1), target = z$trajectory, gap = round(z$gap_pct, 1)
      )
      data_table(d, searchable = FALSE, columns = list(
        go = reactable::colDef(
          name = "", sortable = FALSE, minWidth = 64, maxWidth = 70,
          cell = function(value) {
            htmltools::tags$button(
              type = "button", class = "sheet-btn", `aria-label` = "Voir la zone",
              onclick = sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'})",
                                ns("zone"), gsub("[^A-Za-z0-9_-]", "", value)),
              "Voir"
            )
          }
        ),
        zone = reactable::colDef(name = "Zone", minWidth = 180),
        zibac = reactable::colDef(name = "ZIBaC"),
        n_sites = reactable::colDef(name = "Sites actifs"),
        emissions_t = number_col("Émissions (t CO2e)"),
        year = reactable::colDef(name = "Année"),
        change = number_col("Évolution depuis 2019 (%)", 1),
        target = reactable::colDef(name = "Cible", minWidth = 180),
        gap = number_col("Écart à la cible (%)", 1)
      ))
    })
    observeEvent(input$zone, ctx$go_to("zone", input$zone))

    output$kpis <- renderUI({
      req(is_zone())
      s <- ctx$sites()
      validate(need(nrow(s) > 0, "Aucun site dans cette zone."))
      zone <- data$zones[match(ctx$terr()$code, data$zones$zone_id), ]
      traj <- trajectory()
      gap <- gap_to_target(s, traj)
      series <- emission_series(s)
      ref <- series$emissions_t[series$year == 2019]
      change <- if (length(ref) && !is.na(gap$observed_t)) 100 * (gap$observed_t / ref - 1) else NA
      stats_rail(
        stat("Sites actifs", fmt_int(sum(s$active %in% TRUE)),
             sprintf("%s au total dans la zone", plural(nrow(s), "site"))),
        stat(sprintf("Émissions %s", if (is.na(gap$year)) "" else gap$year),
             format_tonnes(gap$observed_t), sprintf("évolution depuis 2019 : %s", fmt_pct(change))),
        stat("Écart à la cible", fmt_pct(gap$gap_pct), paste0(traj$label, ", ", gap$label),
             gap_status(gap$gap_pct)),
        stat("ZIBaC", if (zone$zibac) "Lauréat" else "Non",
             if (zone$zibac) {
               htmltools::a(href = zone$zibac_source, target = "_blank", rel = "noopener",
                            "Source de l'annonce")
             } else {
               "pas de sélection confirmée par une source publique"
             })
      )
    })

    render_chart(output, "trajectory", function() {
      req(is_zone())
      s <- ctx$sites()
      if (!has_emissions(s)) return("Pas d'émissions déclarées dans cette zone")
      chart_trajectory(s, trajectory(), title = ctx$terr()$name)
    }, width = 10.5, height = 4.8)

    # Kept apart from the trajectory, as in the original dashboard: "are we on
    # track?" and "what will the projects change?" are two questions.
    render_chart(output, "impact", function() {
      req(is_zone())
      s <- ctx$sites()
      p <- territory_projects(data, s, ctx$terr())
      if (is.null(project_projection(s, p))) {
        return("Aucun projet à venir avec un abattement dans cette zone")
      }
      chart_trajectory(s, trajectory(), title = paste(ctx$terr()$name, ": effet des projets"),
                       projects = p)
    }, width = 10.5, height = 4.8)

    output$sites <- reactable::renderReactable({
      req(is_zone())
      sites_table(ctx$sites())
    })
  })
}
