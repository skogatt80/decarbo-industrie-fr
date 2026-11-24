# Interactive map (leaflet), for the Shiny app: proportional circles, a popup
# per site (key figures, emission curve, projects, link to the site sheet),
# labels of the largest emitters, scale bar and overview map.

#' IGN Plan v2 tiles (Géoplateforme WMTS) and their attribution
#' @export
IGN_TILES <- paste0(
  "https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile",
  "&STYLE=normal&TILEMATRIXSET=PM&FORMAT=image/png",
  "&LAYER=GEOGRAPHICALGRIDSYSTEMS.PLANIGNV2&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}"
)
#' @rdname IGN_TILES
#' @export
IGN_ATTRIBUTION <- "&copy; IGN-F/Géoplateforme"

#' Tonnes in a readable French format (t, kt, Mt)
#' @param t numeric (tonnes)
#' @return character vector
#' @export
format_tonnes <- function(t) {
  fmt <- function(x, digits) {
    formatC(x, format = "f", digits = digits, big.mark = " ", decimal.mark = ",")
  }
  ifelse(is.na(t), "n.d.",
         ifelse(abs(t) >= 1e6, paste(fmt(t / 1e6, 2), "Mt"),
                ifelse(abs(t) >= 1e3, paste(fmt(t / 1e3, 0), "kt"), paste(fmt(t, 0), "t"))))
}

#' Euros in a readable French format (EUR, k EUR, M EUR)
#' @param x numeric (euros)
#' @return character vector
#' @export
format_eur <- function(x) {
  fmt <- function(v, digits) {
    formatC(v, format = "f", digits = digits, big.mark = " ", decimal.mark = ",")
  }
  ifelse(is.na(x), "n.d.",
         ifelse(abs(x) >= 1e6, paste(fmt(x / 1e6, 1), "M€"),
                ifelse(abs(x) >= 1e4, paste(fmt(x / 1e3, 0), "k€"), paste(fmt(x, 0), "€"))))
}

#' Commune in title case ("GRANDE-SYNTHE" -> "Grande-Synthe")
#' @param x character vector
#' @return character vector
#' @export
title_case <- function(x) {
  out <- tolower(as.character(x))
  gsub("(^|[ '-])([[:alpha:]])", "\\1\\U\\2", out, perl = TRUE)
}

# Signed percentage with a typographic minus ("−30 %").
signed_pct <- function(x) {
  s <- formatC(abs(round(x)), format = "d")
  paste0(ifelse(x < 0, "−", "+"), s, " %")
}

#' Emission curve of a site as inline SVG (for the popups)
#'
#' Line with a light area, the latest point emphasised, first and last year on
#' the x axis, minimum and maximum on the y axis. Port of the original
#' dashboard's sparkline. With a target, the axis runs to the target year and a
#' dashed line joins the latest point to the target (hollow point).
#' @param years integer vector
#' @param values numeric vector (tonnes), NA and non-positive values left out
#' @param color line colour
#' @param width,height size in pixels
#' @param target target level (tonnes) in `target_year`, or NA
#' @param target_year year of the target
#' @return character (SVG), "" with fewer than 2 points
#' @export
sparkline_svg <- function(years, values, color = SERIES_COLOR, width = 260, height = 92,
                          target = NA_real_, target_year = 2030) {
  ok <- is.finite(values) & values > 0
  if (sum(ok) < 2) return("")
  x <- years[ok]
  v <- values[ok]
  has_target <- length(target) == 1 && is.finite(target) && target > 0 && target_year > max(x)
  xs <- if (has_target) c(x, target_year) else x
  vs <- if (has_target) c(v, target) else v
  left <- 44
  right <- 10
  top <- 10
  bottom <- 18
  pw <- width - left - right
  ph <- height - top - bottom
  span <- function(r) if (diff(range(r)) == 0) 1 else diff(range(r))
  to_x <- function(year) left + (year - min(xs)) / span(xs) * pw
  to_y <- function(t) top + ph - (t - min(vs)) / span(vs) * ph
  px <- to_x(x)
  py <- to_y(v)
  v <- vs  # the y axis labels cover the target
  pts <- paste(sprintf("%.1f,%.1f", px, py), collapse = " ")
  area <- sprintf("%s %.1f,%.1f %.1f,%.1f", pts, max(px), top + ph, min(px), top + ph)
  short <- function(t) {
    if (t >= 1e6) paste(formatC(t / 1e6, format = "f", digits = 1, decimal.mark = ","), "Mt")
    else if (t >= 1e3) paste(round(t / 1e3), "kt") else paste(round(t), "t")
  }
  txt <- "font-size='10' fill='#55606a' font-family='IBM Plex Mono, monospace'"
  grid <- "stroke='#d5dadf' stroke-width='1'"
  n <- length(px)
  paste0(
    "<svg class='dc-spark' width='", width, "' height='", height, "' viewBox='0 0 ", width, " ",
    height, "' role='img' aria-label='Émissions de ", min(x), " à ", max(x), "'>",
    "<line x1='", left, "' x2='", left + pw, "' y1='", top, "' y2='", top, "' ", grid, "/>",
    "<line x1='", left, "' x2='", left + pw, "' y1='", top + ph, "' y2='", top + ph, "' ", grid,
    "/>",
    "<text x='", left - 5, "' y='", top + 3.5, "' text-anchor='end' ", txt, ">", short(max(v)),
    "</text>",
    "<text x='", left - 5, "' y='", top + ph + 3.5, "' text-anchor='end' ", txt, ">",
    short(min(v)), "</text>",
    "<text x='", left, "' y='", height - 3, "' text-anchor='start' ", txt, ">", min(x), "</text>",
    "<text x='", left + pw, "' y='", height - 3, "' text-anchor='end' ", txt, ">", max(xs),
    "</text>",
    "<polygon points='", area, "' fill='", color, "' fill-opacity='0.12'/>",
    "<polyline points='", pts, "' fill='none' stroke='", color,
    "' stroke-width='2' stroke-linejoin='round'/>",
    "<circle cx='", sprintf("%.1f", px[n]), "' cy='", sprintf("%.1f", py[n]), "' r='4' fill='",
    color, "' stroke='#ffffff' stroke-width='2'/>",
    if (has_target) {
      tx <- to_x(target_year)
      ty <- to_y(target)
      paste0(
        "<line x1='", sprintf("%.1f", px[n]), "' y1='", sprintf("%.1f", py[n]), "' x2='",
        sprintf("%.1f", tx), "' y2='", sprintf("%.1f", ty), "' stroke='", TARGET_COLOR,
        "' stroke-width='1.5' stroke-dasharray='4 3'/>",
        "<circle cx='", sprintf("%.1f", tx), "' cy='", sprintf("%.1f", ty), "' r='4'",
        " fill='#ffffff' stroke='", TARGET_COLOR, "' stroke-width='2'><title>Objectif ",
        target_year, " : ", short(target), "</title></circle>",
        "<text x='", sprintf("%.1f", tx - 7), "' y='", sprintf("%.1f", max(ty - 7, top + 8)),
        "' text-anchor='end' stroke='#ffffff' stroke-width='3' paint-order='stroke' ", txt,
        ">obj. ", short(target), "</text>"
      )
    },
    "</svg>"
  )
}

#' JavaScript that opens the site sheet of the Shiny app
#'
#' Sets the Shiny input `input_id` to `{site, project, tab, nonce}` (the nonce
#' makes a second click on the same link count). Identifiers are reduced to
#' `[A-Za-z0-9_.-]`.
#' @param input_id Shiny input
#' @param site_id public site id
#' @param project_id project id of [site_projects()] ("" = none)
#' @param tab tab to open ("project", "site" or "")
#' @return character (JavaScript)
#' @export
open_sheet_js <- function(input_id, site_id, project_id = "", tab = "") {
  sprintf(paste0("Shiny.setInputValue('%s', {site: '%s', project: '%s', tab: '%s', ",
                 "nonce: Math.random()}, {priority: 'event'})"),
          safe_id(input_id), safe_id(site_id), safe_id(project_id), safe_id(tab))
}

shorten <- function(x, n) ifelse(nchar(x) > n, paste0(substr(x, 1, n - 1), "…"), x)

# One line of a popup project list: source, then the key facts of that source.
project_meta <- function(p) {
  parts <- switch(
    p$source,
    "Interne" = c(p$status, if (!is.na(p$capex %||% NA)) paste("CAPEX", format_eur(p$capex)),
                  if (!is.na(p$year)) paste("MES", p$year)),
    "Innovation Fund" = c("Innovation Fund", format_eur(p$amount_eur), p$year),
    c("ADEME", shorten(p$scheme %||% "", 34), format_eur(p$amount_eur), p$year)
  )
  parts <- parts[!is_blank(parts)]
  paste(parts, collapse = " · ")
}

PROJECT_SOURCE_COLORS <- c("Interne" = "#15191c", "Innovation Fund" = "#3570b8",
                           "ADEME" = "#c05f35")

#' HTML popup of one site
#'
#' Name and place, perimeter and regulatory chips, latest emissions and change
#' since 2019, emission curve, decarbonisation projects (each one opens the
#' site sheet on that project when `input_id` is given) and a link to the site
#' sheet. Styled by the app stylesheet (classes `dc-*`). Every text is escaped.
#' @param site one row of the prepared sites
#' @param projects result of [site_projects()] (any sites; NULL = no list)
#' @param input_id Shiny input set by the links (NULL = no link)
#' @param max_projects projects listed before "and n others"
#' @return character (HTML)
#' @export
site_popup <- function(site, projects = NULL, input_id = NULL, max_projects = 5) {
  esc <- function(x) htmltools::htmlEscape(as.character(x))
  val <- function(col) {
    v <- site[[col]]
    if (is.null(v) || length(v) == 0) NA else v[[1]]
  }
  name <- val("name")
  company <- val("company")
  place <- paste0(title_case(val("commune")),
                  if (!is_blank(val("department"))) paste0(" (", val("department"), ")") else "")
  sub <- c(if (!is_blank(company) && normalize_text(company) != normalize_text(name)) company,
           if (!is_blank(val("commune"))) place)
  perimeter <- as.character(val("perimeter"))
  chip <- function(text, color = NULL) {
    dot <- if (is.null(color)) "" else sprintf("<i style='background:%s'></i>", color)
    sprintf("<span class='dc-chip'>%s%s</span>", dot, esc(text))
  }
  target <- val("target_2030_central_pct")
  chips <- c(
    if (!is_blank(perimeter)) chip(perimeter, colors_for(perimeter, PERIMETER_COLORS)[[1]]),
    if (!is_blank(val("filiere"))) chip(val("filiere")),
    if (isTRUE(val("is_ets"))) chip("EU ETS"),
    if (isTRUE(val("carbon_leakage"))) chip("Fuite de carbone"),
    if (!is.na(target)) chip(paste0("Contrat TOP 50 : ", signed_pct(target), " en 2030")),
    if (isFALSE(val("active"))) chip("Inactif"),
    if (!is_blank(val("private_perimeter"))) {
      chip(paste("Périmètre interne :", val("private_perimeter")))
    },
    if (!is.na(val("pnc"))) chip(paste("PNC :", if (isTRUE(val("pnc"))) "Oui" else "Non"))
  )

  ges <- val("ges")
  year <- val("ges_year")
  base <- val("ges_2019")
  figure <- if (is.na(ges)) {
    "<div class='dc-pop-fig'><span class='dc-unit'>Émissions non disponibles</span></div>"
  } else {
    delta <- if (!is.na(year) && year > 2019 && !is.na(base) && base > 0) {
      sprintf("<span class='dc-delta'>%s depuis 2019</span>", signed_pct(100 * (ges / base - 1)))
    } else {
      ""
    }
    parts <- strsplit(format_tonnes(ges), " ")[[1]]
    sprintf(paste0("<div class='dc-pop-fig'><span class='dc-value'>%s</span>",
                   "<span class='dc-unit'>%s CO<sub>2</sub>e en %s</span>%s</div>"),
            parts[1], parts[2], year, delta)
  }
  years <- ges_years(site)
  spark <- sparkline_svg(years, vapply(years, function(y) as.numeric(val(paste0("ges_", y))),
                                       numeric(1)),
                         target = as.numeric(val("target_2030_t")))

  site_id <- val("site_id")
  own <- if (is.null(projects)) NULL else projects[projects$site_id %in% site_id, , drop = FALSE]
  project_block <- ""
  if (!is.null(own) && nrow(own) > 0) {
    shown <- own[seq_len(min(nrow(own), max_projects)), , drop = FALSE]
    rows <- vapply(seq_len(nrow(shown)), function(i) {
      p <- shown[i, , drop = FALSE]
      inner <- sprintf(paste0("<i style='background:%s'></i><span class='dc-proj-t'>%s</span>",
                              "<span class='dc-proj-m'>%s</span>"),
                       PROJECT_SOURCE_COLORS[[p$source]], esc(shorten(p$title, 80)),
                       esc(project_meta(p)))
      if (is.null(input_id)) return(sprintf("<div class='dc-proj'>%s</div>", inner))
      sprintf("<button type='button' class='dc-proj' onclick=\"%s\">%s</button>",
              open_sheet_js(input_id, site_id, p$project_id, "project"), inner)
    }, character(1))
    more <- if (nrow(own) > nrow(shown)) {
      sprintf("<div class='dc-more'>et %d autre%s dans la fiche</div>", nrow(own) - nrow(shown),
              if (nrow(own) - nrow(shown) > 1) "s" else "")
    } else {
      ""
    }
    project_block <- sprintf(
      "<div class='dc-pop-sec'><div class='dc-pop-h'>Projets de décarbonation (%d)</div>%s%s</div>",
      nrow(own), paste(rows, collapse = ""), more
    )
  }
  link <- if (is.null(input_id)) {
    ""
  } else {
    sprintf(paste0("<button type='button' class='dc-pop-link' onclick=\"%s\">",
                   "Ouvrir la fiche entreprise &amp; site →</button>"),
            open_sheet_js(input_id, site_id, "", "site"))
  }
  paste0(
    "<div class='dc-pop'>",
    "<div class='dc-pop-title'>", esc(name), "</div>",
    if (length(sub)) paste0("<div class='dc-pop-sub'>", esc(paste(sub, collapse = " · ")),
                            "</div>") else "",
    if (length(chips)) paste0("<div class='dc-chips'>", paste(chips, collapse = ""), "</div>")
    else "",
    figure, spark, project_block, link,
    "</div>"
  )
}

#' HTML popups of sites (see [site_popup()])
#' @param d sites
#' @param projects result of [site_projects()] (optional)
#' @param input_id Shiny input set by the links (optional)
#' @return character vector of HTML
#' @export
site_popups <- function(d, projects = NULL, input_id = NULL) {
  vapply(seq_len(nrow(d)), function(i) site_popup(d[i, , drop = FALSE], projects, input_id),
         character(1))
}

# Hover label: name, company and latest emissions.
hover_labels <- function(d) {
  esc <- function(x) htmltools::htmlEscape(as.character(x))
  company <- ifelse(is_blank(d$company) | normalize_text(d$company) == normalize_text(d$name),
                    "", paste0(esc(d$company), " · "))
  html <- sprintf("<b>%s</b><br>%s%s", esc(d$name), company,
                  ifelse(is.na(d$ges), "émissions n.d.",
                         paste0(format_tonnes(d$ges), " (", d$ges_year, ")")))
  lapply(html, htmltools::HTML)
}

#' Interactive map of the sites of a territory
#'
#' Circles sized by the latest emissions (area), largest drawn first so that the
#' small sites stay visible. Each marker has the site id as `layerId`: with
#' `popup = "none"` the app builds the popup on click (`input$<map>_marker_click`).
#' @param sites prepared sites
#' @param color_by colour variable (see `map_data()`): `perimeter`, `filiere`,
#'   `carbon_leakage`, `aid`, `status`, `projects`, `ges_class`, `big`
#' @param terr a [territory()] (default: all sites)
#' @param popup `inline` (popups in the widget) or `none` (built on click)
#' @param labels `none`, `top10` or `top25`: permanent labels of the largest emitters
#' @param projects result of [site_projects()], for inline popups
#' @param input_id Shiny input set by the popup links, for inline popups
#' @return leaflet htmlwidget
#' @export
map_leaflet <- function(sites, color_by = "perimeter", terr = NULL,
                        popup = c("inline", "none"), labels = c("none", "top10", "top25"),
                        projects = NULL, input_id = NULL) {
  popup <- match.arg(popup)
  labels <- match.arg(labels)
  if (!is.null(terr)) sites <- sites[in_territory(sites, terr), , drop = FALSE]
  spec <- list(perimeters = "", color_by = color_by, labels = "none", label_n = 0)
  md <- map_data(sites, spec)
  d <- md$data
  biggest <- suppressWarnings(max(d$ges, na.rm = TRUE))
  radius <- ifelse(is.na(d$ges) | !is.finite(biggest), 3, 3 + 22 * sqrt(d$ges / biggest))
  # fractional zoom: the initial view fits the sites instead of the next whole level out
  m <- leaflet::leaflet(options = leaflet::leafletOptions(preferCanvas = TRUE, zoomSnap = 0.25,
                                                          zoomDelta = 0.5))
  m <- leaflet::addTiles(m, urlTemplate = IGN_TILES, attribution = IGN_ATTRIBUTION)
  if (nrow(d) == 0) return(m)
  m <- leaflet::addCircleMarkers(
    m, lng = d$lon, lat = d$lat, radius = radius, layerId = d$site_id,
    fillColor = unname(md$palette[d$color]), color = "white", weight = 1, fillOpacity = 0.85,
    popup = if (popup == "inline") site_popups(d, projects, input_id) else NULL,
    popupOptions = leaflet::popupOptions(maxWidth = 320, minWidth = 280, className = "dc-popup"),
    label = hover_labels(d),
    labelOptions = leaflet::labelOptions(className = "dc-hover", direction = "top",
                                         offset = c(0, -6))
  )
  n_labels <- c(none = 0, top10 = 10, top25 = 25)[[labels]]
  if (n_labels > 0) {
    top <- utils::head(which(!is.na(d$ges)), n_labels)  # d is sorted by decreasing emissions
    m <- leaflet::addLabelOnlyMarkers(
      m, lng = d$lon[top], lat = d$lat[top], label = d$name[top],
      labelOptions = leaflet::labelOptions(noHide = TRUE, direction = "right", textOnly = TRUE,
                                           className = "dc-map-label", offset = c(8, 0))
    )
  }
  m <- leaflet::addLegend(m, colors = unname(md$palette), labels = names(md$palette),
                          title = md$legend, position = "bottomright", opacity = 0.9)
  m <- leaflet::addScaleBar(m, position = "bottomleft",
                            options = leaflet::scaleBarOptions(imperial = FALSE))
  m <- leaflet::addMiniMap(m, tiles = IGN_TILES, position = "bottomleft", width = 120,
                           height = 120, toggleDisplay = TRUE, minimized = TRUE,
                           zoomLevelOffset = -5)
  # Initial view on mainland France when it has sites (overseas markers stay on the map).
  main <- !(d$region_code %in% DOM_REGIONS)
  fit <- if (any(main)) d[main, , drop = FALSE] else d
  leaflet::fitBounds(m, min(fit$lon), min(fit$lat), max(fit$lon), max(fit$lat))
}
