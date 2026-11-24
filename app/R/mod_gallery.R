# Cartographie › Galerie de cartes: the static maps of decarbo::map_specs()
# grouped as in the original dashboard (all sites, by type, TOP 50 + regional
# TOP, ETS, filières, regulation), two per row, each with its PNG download.
# The maps of the private overlay (PNC) are offered only when it is loaded.

GALLERY_GROUPS <- c("Tous les sites", "Par type", "TOP 50 + TOP régional", "ETS détaillé",
                    "Filières", "Réglementaire")

# One row per map placement (a map can appear in two groups).
gallery_placements <- function(data) {
  specs <- map_specs()
  if (is.null(data$private)) specs <- specs[!specs$private, , drop = FALSE]
  rows <- lapply(seq_len(nrow(specs)), function(i) {
    groups <- strsplit(specs$group[i], ";", fixed = TRUE)[[1]]
    data.frame(group = groups, spec = specs$id[i], title = specs$title[i],
               subtitle = specs$subtitle[i])
  })
  out <- do.call(rbind, rows)
  out <- out[order(match(out$group, GALLERY_GROUPS)), , drop = FALSE]
  out$output <- paste0("map_", match(out$group, GALLERY_GROUPS), "_", out$spec)
  rownames(out) <- NULL
  out
}

mod_gallery_ui <- function(id, data) {
  ns <- NS(id)
  places <- gallery_placements(data)
  panel <- function(group) {
    p <- places[places$group == group, , drop = FALSE]
    cards <- lapply(seq_len(nrow(p)), function(i) {
      bslib::card(
        full_screen = TRUE,
        bslib::card_header(
          class = "map-card-header",
          htmltools::span(sub(" — {territoire}", "", p$title[i], fixed = TRUE),
                          htmltools::span(class = "map-card-sub", p$subtitle[i])),
          downloadButton(ns(paste0(p$output[i], "_png")), "PNG",
                         class = "btn-sm btn-outline-secondary")
        ),
        htmltools::div(class = "map-plot", plotOutput(ns(p$output[i]), height = "auto"))
      )
    })
    bslib::nav_panel(group, do.call(bslib::layout_column_wrap, c(list(width = 1 / 2), cards)))
  }
  tagList(
    htmltools::div(
      class = "toolbar",
      selectInput(ns("zone"), "Zone des cartes zoomées", choices = NULL, width = "300px"),
      htmltools::p(class = "chart-subtitle",
                   "Cartes du territoire choisi en haut de page ; « PNG » les télécharge en ",
                   "haute définition.")
    ),
    do.call(bslib::navset_card_underline, lapply(GALLERY_GROUPS, panel))
  )
}

mod_gallery_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    places <- gallery_placements(data)
    zones <- reactive(territory_zones(data$sites, ctx$terr()))
    observeEvent(zones(), {
      z <- zones()
      updateSelectInput(session, "zone", choices = stats::setNames(z$zone_id, z$zone_name),
                        selected = if (isTRUE(input$zone %in% z$zone_id)) input$zone)
    })
    zone_id <- reactive({
      z <- zones()
      if (nrow(z) == 0) return(NULL)
      if (isTRUE(input$zone %in% z$zone_id)) input$zone else z$zone_id[1]
    })
    # The IGN background is read once per territory (GeoPackage of ~50 MB).
    background <- reactive(load_background(ctx$terr())) |>
      bindCache(ctx$terr()$level, ctx$terr()$code)
    zone_background <- reactive(load_background(territory("zone", req(zone_id())))) |>
      bindCache(zone_id())

    static_map <- function(spec_id) {
      spec <- map_spec(spec_id)
      if (isTRUE(spec$zone)) {
        validate(need(!is.null(zone_id()), "Aucune zone industrielle dans ce territoire."))
        return(map_static(data$sites, spec, ctx$terr(), zone_background(), zone = zone_id()))
      }
      map_static(data$sites, spec, ctx$terr(), background())
    }

    lapply(seq_len(nrow(places)), function(i) {
      spec_id <- places$spec[i]
      out <- places$output[i]
      zoomed <- isTRUE(map_spec(spec_id)$zone)
      # not cached: a cached plot takes the size of its container, not the export size
      output[[out]] <- render_map_plot(function() static_map(spec_id))
      output[[paste0(out, "_png")]] <- downloadHandler(
        filename = function() {
          paste0("carte_", spec_id, "_", ctx$terr()$code %||% "france",
                 if (zoomed) paste0("_", zone_id()), ".png")
        },
        content = function(file) {
          ggplot2::ggsave(file, static_map(spec_id), width = 10, height = 8, dpi = 200,
                          bg = "white", device = png_device())
        }
      )
    })
    invisible(static_map)
  })
}
