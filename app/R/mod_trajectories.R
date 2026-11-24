# Trajectoires: gaps to the targets by perimeter, TOP 50 contracts (targets
# against observed emissions, one curve per contract, progress, levers, GPID
# 2025 aid), largest emitters; with the private overlay, the gap left once the
# roadmap projects are counted. A contract is shown when one of its sites is in
# the territory, and always computed on all its sites.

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
        bslib::navset_underline(
          bslib::nav_panel("Objectifs et baisse observée", uiOutput(ns("ambition_block"))),
          bslib::nav_panel("Courbe par contrat", uiOutput(ns("curves_block"))),
          bslib::nav_panel("Avancement (base connue)", chart_block(ns("contracts"), "480px")),
          bslib::nav_panel("Leviers", chart_block(ns("levers"), "480px"))
        ),
        reactable::reactableOutput(ns("contracts_table"))
      ),
      bslib::nav_panel("Plus gros émetteurs", chart_block(ns("top"), "620px"))
    )
  )
}

mod_trajectories_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    is_perim <- function(s, p) s$perimeter %in% p
    # every site of the contracts that have a site in the territory
    contract_sites <- reactive({
      k <- unique(stats::na.omit(ctx$sites()$contract))
      data$sites[data$sites$contract %in% k, , drop = FALSE]
    })
    progress <- reactive(contract_progress(contract_sites()))
    overview <- reactive({
      s <- contract_sites()
      if (nrow(s) == 0) return(NULL)
      contract_overview(data$sites, data$tables$top50_objectives, unique(s$contract))
    })
    n_contracts <- reactive(if (is.null(overview())) 0L else nrow(overview()))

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

    # Heights follow the number of contracts (about 96 px per inch of SVG).
    output$ambition_block <- renderUI({
      chart_block(session$ns("ambition"), paste0(round(96 * ambition_height()) + 40, "px"))
    })
    output$curves_block <- renderUI({
      chart_block(session$ns("curves"), paste0(round(96 * curves_height()) + 40, "px"))
    })
    ambition_height <- reactive(1.9 + 0.27 * max(n_contracts(), 1))
    curves_height <- reactive(1.2 + 1.55 * ceiling(max(n_contracts(), 1) / 4))
    render_chart(output, "ambition", function() {
      chart_contract_ambition(overview()) %||% "Aucun contrat TOP 50 dans ce territoire"
    }, width = 10.5, height = ambition_height)
    render_chart(output, "curves", function() {
      chart_contract_trajectories(data$sites, overview()) %||%
        "Aucun contrat TOP 50 dans ce territoire"
    }, width = 10.5, height = curves_height)
    render_chart(output, "levers", function() {
      chart_contract_levers(overview()) %||% "Aucun levier cité dans ce territoire"
    }, width = 10.5, height = 4.8)

    output$contracts_table <- reactable::renderReactable({
      o <- overview()
      req(!is.null(o))
      status <- progress()$status[match(o$contract, progress()$contract)]
      status[status %in% c("année de base non précisée", "pas de série comparable")] <- "—"
      gpid <- ifelse(is.na(o$gpid_meur), "",
                     paste0(o$gpid_meur, " M€", ifelse(is.na(o$gpid_note), "",
                                                       paste0(" (", o$gpid_note, ")"))))
      d <- data.frame(
        name = o$name, n_sites = o$n_sites, perimeter = o$emissions_perimeter,
        base_year = o$base_year, t2030c = o$target_2030_central_pct,
        t2030a = o$target_2030_ambitious_pct, t2050c = o$target_2050_central_pct,
        change_2019 = round(o$change_2019_pct, 1), status = status, gpid = gpid,
        levers = o$levers, contract = o$contract
      )
      data_table(d, columns = list(
        name = reactable::colDef(name = "Contrat", minWidth = 180),
        n_sites = reactable::colDef(name = "Sites", maxWidth = 70),
        perimeter = reactable::colDef(name = "Périmètre des émissions"),
        base_year = reactable::colDef(name = "Année de base"),
        t2030c = number_col("2030 central (%)", 1), t2030a = number_col("2030 ambitieux (%)", 1),
        t2050c = number_col("2050 central (%)", 1),
        change_2019 = number_col("Observé depuis 2019 (%)", 1),
        status = reactable::colDef(name = "Avancement (base connue)"),
        gpid = reactable::colDef(name = "Lauréat AO GPID 2025", minWidth = 150),
        levers = reactable::colDef(name = "Leviers cités", minWidth = 340),
        contract = reactable::colDef(name = "", sortable = FALSE, maxWidth = 60,
                                     cell = function(url) {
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
