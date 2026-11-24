# Cartographie › Carte interactive: filterable interactive map and table of
# sites. The popups are built on click and open the site sheet (mod_sheet.R).
# The static maps are in mod_gallery.R.

COLOR_BY <- list(
  "Catégories" = c("Périmètre" = "perimeter", "Filière" = "filiere",
                   "Statut du site" = "status"),
  "Réglementation et aides" = c("Fuites de carbone" = "carbon_leakage",
                                "Aide ADEME décarbonation" = "aid",
                                "Projet le plus avancé" = "projects"),
  "Seuils d'émissions" = c("Classe d'émissions" = "ges_class",
                           "Gros émetteurs (≥ 100 kt)" = "big")
)

LABELS <- c("Aucune" = "none", "10 plus gros émetteurs" = "top10",
            "25 plus gros émetteurs" = "top25")

mod_maps_ui <- function(id, data) {
  ns <- NS(id)
  tagList(
    htmltools::div(
      class = "toolbar",
      selectInput(ns("color_by"), "Couleur des points", COLOR_BY, width = "230px"),
      selectInput(ns("labels"), "Étiquettes", LABELS, width = "230px"),
      checkboxGroupInput(ns("perimeters"), "Périmètres", PERIMETERS, selected = PERIMETERS,
                         inline = TRUE),
      selectizeInput(ns("filieres"), "Filières", choices = sort(unique(data$sites$filiere)),
                     multiple = TRUE, width = "280px", options = list(placeholder = "Toutes")),
      checkboxInput(ns("active_only"), "Sites actifs seulement", FALSE),
      selectizeInput(ns("search"), "Rechercher un site", choices = NULL, width = "280px",
                     options = list(placeholder = "Nom ou commune"))
    ),
    bslib::card(full_screen = TRUE, leaflet::leafletOutput(ns("map"), height = 600)),
    bslib::card(bslib::card_header(textOutput(ns("count"), inline = TRUE)),
                reactable::reactableOutput(ns("table")))
  )
}

mod_maps_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    filtered <- reactive({
      s <- ctx$sites()
      keep <- s$perimeter %in% input$perimeters
      if (length(input$filieres)) keep <- keep & s$filiere %in% input$filieres
      if (isTRUE(input$active_only)) keep <- keep & s$active %in% TRUE
      s[keep, , drop = FALSE]
    })

    output$map <- leaflet::renderLeaflet(
      map_leaflet(filtered(), input$color_by %||% "perimeter", popup = "none",
                  labels = input$labels %||% "none")
    )
    # Popup built on click (light map), with its links to the site sheet.
    observeEvent(input$map_marker_click, show_site_popup("map", data, input$map_marker_click$id))
    observeEvent(filtered(), {
      s <- filtered()[!is.na(filtered()$lon), , drop = FALSE]
      choices <- stats::setNames(s$site_id, paste0(s$name, " — ", title_case(s$commune)))
      updateSelectizeInput(session, "search", choices = choices, selected = character(0),
                           server = TRUE)
    })
    observeEvent(input$search, {
      s <- data$sites[data$sites$site_id %in% input$search & !is.na(data$sites$lon), ,
                      drop = FALSE]
      req(nrow(s) == 1)
      leaflet::leafletProxy("map") |> leaflet::setView(s$lon, s$lat, zoom = 11)
      show_site_popup("map", data, s$site_id)
    })
    output$count <- renderText(paste("Sites sélectionnés :", fmt_int(nrow(filtered()))))
    output$table <- reactable::renderReactable(sites_table(filtered()))
  })
}
