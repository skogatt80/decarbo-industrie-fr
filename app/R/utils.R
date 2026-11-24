# Formatting and layout helpers shared by the modules.

fmt_pct <- function(x, digits = 1) {
  if (length(x) == 0 || is.na(x)) return("n.d.")
  paste(formatC(x, format = "f", digits = digits, decimal.mark = ",", flag = "+"), "%")
}

fmt_meur <- function(eur) {
  paste(formatC(eur / 1e6, format = "f", digits = 1, decimal.mark = ",", big.mark = " "), "M€")
}

fmt_int <- function(x) formatC(x, format = "d", big.mark = " ")

# "1 site", "83 sites"
plural <- function(n, word) paste(fmt_int(n), if (n > 1) paste0(word, "s") else word)

yes_no <- function(x) ifelse(is.na(x), "n.d.", ifelse(x, "Oui", "Non"))

# Status of a key figure: a level (ahead, near, behind) and its label, shown
# with an icon, never by colour alone.
status <- function(level, label) list(level = level, label = label)

# Gap to target (same thresholds as decarbo::gap_color()); positive = above the path.
gap_status <- function(gap_pct) {
  if (length(gap_pct) == 0 || is.na(gap_pct)) return(NULL)
  if (gap_pct <= 0) return(status("ahead", "en avance sur la cible"))
  if (gap_pct <= 10) status("near", "léger retard") else status("behind", "en retard sur la cible")
}

status_chip <- function(s) {
  if (is.null(s)) return(NULL)
  icon <- switch(s$level, ahead = "check-circle", near = "dash-circle",
                 behind = "exclamation-triangle")
  htmltools::span(class = paste0("status status-", s$level), bsicons::bs_icon(icon), s$label)
}

# A key figure: label, value, optional status and note.
stat <- function(label, value, note = NULL, status = NULL) {
  htmltools::div(
    class = "stat",
    htmltools::div(class = "stat-label", label),
    htmltools::div(class = "stat-value", value),
    status_chip(status),
    if (!is.null(note)) htmltools::div(class = "stat-note", note)
  )
}

# Key figures side by side (top of a tab) or stacked (rail beside a chart).
stats_row <- function(...) htmltools::div(class = "stats", ...)
stats_rail <- function(...) htmltools::div(class = "stats stats-rail", ...)

TOOLTIP_CSS <- paste0("background:", SURFACE, ";color:", INK, ";padding:6px 8px;border:1px solid ",
                      RULE, ";border-radius:2px;box-shadow:3px 3px 0 rgba(21,25,28,.12);",
                      "font-family:'IBM Plex Sans Condensed',sans-serif;font-size:13px;",
                      "white-space:pre-line;")

# Chart slot: title and subtitle of the ggplot as HTML above the SVG, caption
# below; `...` (inputs) go between the title and the chart. Filled by render_chart().
chart_block <- function(id, height = "420px", ..., head = TRUE) {
  htmltools::div(
    class = "chart-block",
    if (head) uiOutput(paste0(id, "_head")),
    if (...length()) htmltools::div(class = "chart-controls", ...),
    ggiraph::girafeOutput(id, height = height),
    uiOutput(paste0(id, "_foot"))
  )
}

# `plot` returns a ggplot (ggiraph geoms), or a message when there is nothing to
# draw. The SVG is rescaled to the slot width: `width` and `height` (inches)
# should match its proportions, about 96 px per inch, or the text changes size.
# `height` may be a function (a reactive) when it depends on the data.
render_chart <- function(output, id, plot, width = 9, height = 5) {
  g <- reactive(plot())
  output[[paste0(id, "_head")]] <- renderUI({
    g <- g()
    if (!ggplot2::is_ggplot(g) || is.null(g$labels$title)) return(NULL)
    htmltools::div(class = "chart-head",
                   htmltools::h3(class = "chart-title", g$labels$title),
                   if (!is.null(g$labels$subtitle)) {
                     htmltools::p(class = "chart-subtitle", g$labels$subtitle)
                   })
  })
  output[[paste0(id, "_foot")]] <- renderUI({
    g <- g()
    if (!ggplot2::is_ggplot(g) || is.null(g$labels$caption)) return(NULL)
    htmltools::p(class = "chart-foot",
                 htmltools::HTML(gsub("\n", "<br>", htmltools::htmlEscape(g$labels$caption))))
  })
  output[[id]] <- ggiraph::renderGirafe({
    g <- g()
    if (!ggplot2::is_ggplot(g)) return(empty_chart(g))
    interactive_chart(g, height = if (is.function(height)) height() else height, width = width)
  })
}

interactive_chart <- function(g, height = 5, width = 9) {
  g <- g + ggplot2::labs(title = NULL, subtitle = NULL, caption = NULL) + chart_theme()
  ggiraph::girafe(ggobj = g, width_svg = width, height_svg = height,
                  options = list(ggiraph::opts_sizing(rescale = TRUE),
                                 ggiraph::opts_toolbar(saveaspng = FALSE),
                                 ggiraph::opts_tooltip(css = TOOLTIP_CSS)))
}

empty_chart <- function(text = "Pas de données pour ce territoire") {
  g <- ggplot2::ggplot() +
    ggplot2::annotate("text", x = 0, y = 0, label = text, colour = MUTED, size = 4.5,
                      family = CHART_FONT) +
    ggplot2::theme_void()
  ggiraph::girafe(ggobj = g, width_svg = 6, height_svg = 1.5,
                  options = list(ggiraph::opts_sizing(rescale = TRUE),
                                 ggiraph::opts_toolbar(saveaspng = FALSE)))
}

has_emissions <- function(sites, keep = TRUE) nrow(emission_series(sites, keep)) > 0

number_col <- function(name, digits = 0) {
  fmt <- reactable::colFormat(separators = TRUE, digits = digits, locales = "fr-FR")
  reactable::colDef(name = name, format = fmt)
}

TABLE_LANGUAGE <- reactable::reactableLang(
  searchPlaceholder = "Rechercher", noData = "Aucune ligne",
  pageInfo = "{rowStart}–{rowEnd} sur {rows} lignes", pagePrevious = "Précédent",
  pageNext = "Suivant", pagePreviousLabel = "Page précédente", pageNextLabel = "Page suivante"
)

TABLE_THEME <- reactable::reactableTheme(
  color = INK, backgroundColor = SURFACE, borderColor = RULE_SOFT, stripedColor = "#eef1f3",
  highlightColor = "#e3e8ec", style = list(fontFamily = "Inter, sans-serif"),
  headerStyle = list(color = MUTED, fontWeight = 600),
  searchInputStyle = list(width = "240px")
)

# reactable with the app defaults; any of them can be overridden in `...`.
data_table <- function(d, columns = list(), ...) {
  defaults <- list(searchable = TRUE, defaultPageSize = 15, compact = TRUE, striped = TRUE,
                   highlight = TRUE, wrap = TRUE, language = TABLE_LANGUAGE, theme = TABLE_THEME,
                   defaultColDef = reactable::colDef(minWidth = 80))
  do.call(reactable::reactable,
          c(list(d, columns = columns), utils::modifyList(defaults, list(...))))
}

# Without ragg, Shiny and ggsave draw PNGs with the Windows GDI device, which
# renders the small circle outlines of the maps as stars: cairo instead.
use_cairo <- function() !requireNamespace("ragg", quietly = TRUE) && isTRUE(capabilities("cairo"))

# Drawn at a fixed size (the proportions of the PNG export, so that the labels are
# placed as in the export), then scaled to the card width by CSS (.map-plot).
render_map_plot <- function(plot_fun, width = 1000, height = 800) {
  if (use_cairo()) {
    renderPlot(plot_fun(), width = width, height = height, res = 96, type = "cairo")
  } else {
    renderPlot(plot_fun(), width = width, height = height, res = 96)
  }
}

png_device <- function() {
  if (!use_cairo()) return("png")
  function(filename, ...) grDevices::png(filename, ..., type = "cairo")
}

# Shiny input set by the links that open the site sheet (popups, tables).
SHEET_INPUT <- "open_sheet"

# Button of a table row that opens the site sheet, on a project if given.
sheet_button <- function(site_id, project_id = "", tab = "site") {
  htmltools::tags$button(type = "button", class = "sheet-btn",
                         onclick = open_sheet_js(SHEET_INPUT, site_id, project_id, tab),
                         `aria-label` = if (nzchar(project_id)) "Ouvrir la fiche du projet" else
                           "Ouvrir la fiche du site", "Fiche")
}

# Popup of a site on a map of the app, built on click (map_leaflet(popup = "none")).
show_site_popup <- function(map_id, data, site_id, session = getDefaultReactiveDomain()) {
  s <- data$sites[data$sites$site_id %in% site_id & !is.na(data$sites$lon), , drop = FALSE]
  if (nrow(s) == 0) return(invisible(FALSE))
  leaflet::leafletProxy(map_id, session) |>
    leaflet::clearPopups() |>
    leaflet::addPopups(s$lon[1], s$lat[1], site_popup(s[1, ], data$projects, SHEET_INPUT),
                       options = leaflet::popupOptions(maxWidth = 320, minWidth = 280,
                                                       className = "dc-popup"))
  invisible(TRUE)
}

# Table of sites, with the internal perimeter when the private overlay is loaded.
sites_table <- function(sites) {
  d <- data.frame(
    sheet = sites$site_id, name = sites$name, company = sites$company, commune = sites$commune,
    department = sites$department, perimeter = as.character(sites$perimeter),
    filiere = sites$filiere, ges = sites$ges, ges_year = sites$ges_year,
    active = yes_no(sites$active), carbon_leakage = yes_no(sites$carbon_leakage)
  )
  columns <- list(
    sheet = reactable::colDef(name = "", sortable = FALSE, filterable = FALSE, minWidth = 64,
                              maxWidth = 70, cell = function(value) sheet_button(value)),
    name = reactable::colDef(name = "Site", minWidth = 200),
    company = reactable::colDef(name = "Entreprise", minWidth = 170),
    commune = reactable::colDef(name = "Commune", minWidth = 130),
    department = reactable::colDef(name = "Dép.", minWidth = 55),
    perimeter = reactable::colDef(name = "Périmètre", minWidth = 120),
    filiere = reactable::colDef(name = "Filière", minWidth = 120),
    ges = number_col("Émissions (t CO2e)"), ges_year = reactable::colDef(name = "Année"),
    active = reactable::colDef(name = "Actif", minWidth = 60),
    carbon_leakage = reactable::colDef(name = "Fuites de carbone")
  )
  if (!is.null(sites$private_perimeter)) {
    d$private_perimeter <- sites$private_perimeter
    columns$private_perimeter <- reactable::colDef(name = "Périmètre interne", minWidth = 120)
  }
  data_table(d, columns, defaultSorted = list(ges = "desc"))
}
