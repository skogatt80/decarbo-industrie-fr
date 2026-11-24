# Page layout: territory and reference above every tab, one module per tab.

app_ui <- function(data) {
  bslib::page_navbar(
    title = "Décarbonation de l'industrie",
    id = "nav",
    theme = app_theme(),
    navbar_options = bslib::navbar_options(bg = STEEL, theme = "dark"),
    fillable = FALSE,
    header = htmltools::tagList(
      htmltools::tags$head(htmltools::tags$link(rel = "stylesheet", href = "styles.css"),
                           htmltools::tags$script(src = "app.js")),
      mod_territory_ui("territory", data)
    ),
    bslib::nav_panel("Synthèse", mod_synthesis_ui("synthesis")),
    bslib::nav_panel(
      "Cartographie",
      bslib::navset_underline(
        bslib::nav_panel("Carte interactive et liste", mod_maps_ui("maps", data)),
        bslib::nav_panel("Galerie de cartes", mod_gallery_ui("gallery", data))
      )
    ),
    bslib::nav_panel(tab_label("Filières", "Filières et secteurs"), value = "Filières",
                     mod_filieres_ui("filieres", data)),
    bslib::nav_panel("Trajectoires", mod_trajectories_ui("trajectories")),
    bslib::nav_panel(tab_label("Zones", "Zones industrielles et ZIBaC"), value = "Zones",
                     mod_zones_ui("zones")),
    bslib::nav_panel("Réglementation", mod_regulatory_ui("regulatory", data)),
    bslib::nav_panel(tab_label("Aides", "Aides ADEME et Innovation Fund"), value = "Aides",
                     mod_aids_ui("aids")),
    if (has_private_projects(data)) bslib::nav_panel("Projets", mod_projects_ui("projects")),
    bslib::nav_spacer(),
    bslib::nav_panel("Sources", mod_sources_ui("sources", data)),
    bslib::nav_item(private_badge(data))
  )
}

# Short tab name (the band must hold on one line), full name on hover.
tab_label <- function(short, full) htmltools::span(title = full, short)

has_private_projects <- function(data) !is.null(data$private$projects)

private_badge <- function(data) {
  if (is.null(data$private)) return(NULL)
  htmltools::span(class = "badge-internal",
                  title = "Calque privé chargé depuis prive/ : ne pas diffuser",
                  "Données internes")
}

app_server <- function(data) {
  function(input, output, session) {
    ctx <- mod_territory_server("territory", data)
    # Site sheet: opened from the popups and tables (input SHEET_INPUT) or from
    # a direct link ?site=<id>[&project=<id>].
    sheet <- mod_sheet_server("sheet", data)
    observeEvent(input[[SHEET_INPUT]], {
      e <- input[[SHEET_INPUT]]
      sheet$show(e$site, e$project, e$tab)
    })
    observeEvent(session$clientData$url_search, {
      q <- parseQueryString(session$clientData$url_search)
      if (!is.null(q$site)) sheet$show(q$site, q$project, if (is.null(q$project)) "site")
    }, once = TRUE)
    mod_synthesis_server("synthesis", data, ctx)
    mod_maps_server("maps", data, ctx)
    mod_gallery_server("gallery", data, ctx)
    mod_filieres_server("filieres", data, ctx)
    mod_trajectories_server("trajectories", data, ctx)
    mod_zones_server("zones", data, ctx)
    mod_regulatory_server("regulatory", data, ctx)
    mod_aids_server("aids", data, ctx)
    if (has_private_projects(data)) mod_projects_server("projects", data, ctx)
    mod_sources_server("sources", data, ctx)
  }
}
