# Synthèse: emissions and trajectory of the territory (headline band), map of
# the sites, key figures and the industrial zones of the territory.

mod_synthesis_ui <- function(id) {
  ns <- NS(id)
  tagList(
    htmltools::div(
      class = "hero",
      uiOutput(ns("headline")),
      chart_block(ns("trajectory"), height = "300px", head = FALSE)
    ),
    bslib::layout_columns(
      col_widths = c(8, 4),
      bslib::card(full_screen = TRUE,
                  bslib::card_header("Sites industriels, taille selon les émissions"),
                  leaflet::leafletOutput(ns("map"), height = 560)),
      htmltools::div(class = "rail", uiOutput(ns("kpis")), uiOutput(ns("zones")))
    )
  )
}

# "10,58 Mt" -> value "10,58", unit "Mt"
tonnes_parts <- function(t) {
  s <- format_tonnes(t)
  if (!grepl(" ", s)) return(c(value = s, unit = ""))
  c(value = sub(" [^ ]+$", "", s), unit = sub("^.* ", "", s))
}

# Sites by perimeter: the bar carries the perimeter colour, the text stays in ink.
perimeter_bars <- function(counts) {
  top <- max(counts)
  rows <- lapply(names(counts), function(p) {
    htmltools::tagList(
      htmltools::span(class = "bar-label", p),
      htmltools::span(class = "bar-track", htmltools::span(
        class = "bar",
        style = sprintf("width:%.0f%%;background:%s", 100 * counts[[p]] / top,
                        PERIMETER_COLORS[[p]] %||% "#bdbdbd")
      )),
      htmltools::span(class = "bar-value", fmt_int(counts[[p]]))
    )
  })
  htmltools::div(class = "bars", rows)
}

mod_synthesis_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    indicators <- reactive({
      validate(need(nrow(ctx$sites()) > 0, "Aucun site dans ce territoire."))
      summary_indicators(ctx$sites(), data$trajectories, snbc = ctx$snbc())
    })

    output$headline <- renderUI({
      k <- indicators()
      traj <- data$trajectories[[ctx$snbc()]]
      t <- tonnes_parts(k$emissions_t)
      g <- k$gap_territory
      htmltools::div(
        htmltools::div(class = "hero-figure", t[["value"]],
                       htmltools::span(class = "hero-unit",
                                       htmltools::HTML(paste(t[["unit"]], "CO<sub>2</sub>e")))),
        htmltools::p(class = "hero-statement",
                     sprintf("émis en %s par %s %s", k$ref_year, fmt_int(k$n_active),
                             if (k$n_active > 1) "sites actifs" else "site actif")),
        htmltools::div(class = "hero-gap-label", paste("Écart à la trajectoire", traj$label)),
        htmltools::div(class = "hero-gap",
                       htmltools::span(class = "hero-gap-value", fmt_pct(g$gap_pct)),
                       status_chip(gap_status(g$gap_pct))),
        htmltools::div(class = "stat-note", paste0(g$label, ", cible en pointillés"))
      )
    })

    output$kpis <- renderUI({
      k <- indicators()
      perims <- k$n_by_perimeter[k$n_by_perimeter > 0]
      items <- list(
        stat("Écart au plan TOP 50", fmt_pct(k$gap_top50$gap_pct), k$gap_top50$label,
             gap_status(k$gap_top50$gap_pct)),
        stat("Aides ADEME décarbonation", fmt_meur(k$aid_decarb_eur),
             sprintf("%s sites aidés depuis 2021", fmt_int(k$n_sites_with_aid))),
        stat("Sites du périmètre", fmt_int(k$n_sites), perimeter_bars(perims))
      )
      projects <- territory_projects(data, ctx$sites(), ctx$terr())
      if (!is.null(projects)) {
        p <- project_indicators(projects)
        items <- c(items, list(stat(
          "Projets (données internes)", fmt_int(p$n_projects),
          paste(format_tonnes(p$abatement_weighted_t %||% 0), "par an d'abattement pondéré")
        )))
      }
      stats_rail(items)
    })

    # Industrial zones of the territory: a click makes the zone the territory.
    output$zones <- renderUI({
      if (ctx$terr()$level == "zone") return(NULL)
      z <- territory_zones(data$sites, ctx$terr())
      if (nrow(z) == 0) return(NULL)
      items <- lapply(seq_len(nrow(z)), function(i) {
        js <- sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'})", session$ns("zone"),
                      gsub("[^A-Za-z0-9_-]", "", z$zone_id[i]))
        htmltools::tags$li(htmltools::tags$button(
          type = "button", onclick = js, htmltools::span(z$zone_name[i]),
          htmltools::span(plural(z$n_sites[i], "site"))
        ))
      })
      htmltools::div(class = "rail-section", htmltools::h2("Zones industrielles"),
                     htmltools::tags$ul(class = "zone-list", items))
    })
    observeEvent(input$zone, ctx$go_to("zone", input$zone))

    output$map <- leaflet::renderLeaflet(map_leaflet(ctx$sites(), "perimeter", popup = "none"))
    observeEvent(input$map_marker_click, show_site_popup("map", data, input$map_marker_click$id))

    render_chart(output, "trajectory", function() {
      s <- ctx$sites()
      if (!has_emissions(s)) return("Pas de données pour ce territoire")
      chart_trajectory(s, data$trajectories[[ctx$snbc()]], title = ctx$terr()$name,
                       secondary = regional_target(data, ctx$terr()))
    }, width = 10.5, height = 3.1)
  })
}
