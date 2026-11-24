# Static maps (ggplot2 + sf), for reports and PNG exports.

LAMBERT93 <- 2154
WGS84 <- 4326

#' IGN background GeoPackage found in the data folder
#'
#' The first `*.gpkg` of `data/fond_carte/` (not versioned), used when the
#' option `decarbo.background_gpkg` is not set.
#' @param root project root
#' @return path, or NULL
#' @export
default_background_gpkg <- function(root = find_root()) {
  hit <- list.files(file.path(root, "data", "fond_carte"), "[.]gpkg$", full.names = TRUE)
  if (length(hit)) hit[1] else NULL
}

# Department code of INSEE commune codes (3 characters overseas).
department_of <- function(insee) {
  ifelse(grepl("^97", insee), substr(insee, 1, 3), substr(insee, 1, 2))
}

#' Background layers of a territory (IGN ADMIN EXPRESS COG CARTO)
#'
#' The GeoPackage is not versioned (52 MB): pass its path, set the option
#' `decarbo.background_gpkg`, or put it in `data/fond_carte/`. Without it, maps
#' are drawn without background. Reference towns: regional capitals for
#' France, sub-prefectures and prefectures for a region or a department, the
#' communes of an industrial zone.
#' @param terr a [territory()]
#' @param gpkg path of the ADMIN EXPRESS COG CARTO GeoPackage
#' @param dir folder of the reference tables
#' @return list(departments, outline, towns, department_labels) of sf objects in
#'   Lambert-93 (`department_labels` NULL for France), or NULL
#' @export
load_background <- function(terr, gpkg = getOption("decarbo.background_gpkg"),
                            dir = referentials_dir()) {
  gpkg <- gpkg %||% default_background_gpkg()
  if (is.null(gpkg) || !file.exists(gpkg)) return(NULL)
  read <- function(layer) sf::st_read(gpkg, layer = layer, quiet = TRUE)
  deps <- read("departement")
  keep <- switch(terr$level,
    france = !grepl("^97", deps$code_insee),
    region = deps$code_insee_de_la_region %in% terr$code,
    department = deps$code_insee %in% terr$code,
    zone = deps$code_insee %in% unique(department_of(terr$insee_codes))
  )
  deps <- sf::st_transform(deps[keep, c("code_insee", "nom_officiel")], LAMBERT93)
  towns <- switch(terr$level,
    france = {
      t <- read("chef_lieu_de_region")
      t[!t$code_insee_de_la_region %in% DOM_REGIONS, , drop = FALSE]
    },
    zone = {
      codes <- paste0("'", gsub("[^0-9AB]", "", terr$insee_codes), "'", collapse = ", ")
      t <- sf::st_read(gpkg, quiet = TRUE, query = paste0(
        "SELECT nom_officiel AS nom_du_chef_lieu, geometrie_cartoplus FROM commune ",
        "WHERE code_insee IN (", codes, ")"
      ))
      suppressWarnings(sf::st_point_on_surface(t))
    },
    {
      t <- read("chef_lieu_d_arrondissement")
      t[department_of(t$code_insee_de_la_commune_siege) %in% deps$code_insee, , drop = FALSE]
    }
  )
  towns <- sf::st_transform(sf::st_sf(name = towns$nom_du_chef_lieu,
                                      geometry = sf::st_geometry(towns)), LAMBERT93)
  labels <- if (terr$level != "france") {
    suppressWarnings(sf::st_point_on_surface(deps))
  }
  list(departments = deps, outline = sf::st_sf(geometry = sf::st_union(deps)), towns = towns,
       department_labels = labels)
}

# Scale bar (bottom left) and north arrow (top right), in Lambert-93 metres.
map_furniture <- function(xlim, ylim) {
  w <- diff(xlim)
  h <- diff(ylim)
  steps <- c(1, 2, 5, 10, 20, 50, 100, 200, 500)
  km <- max(steps[steps * 1e3 <= w / 5], 1)
  x0 <- xlim[1] + 0.04 * w
  y0 <- ylim[1] + 0.04 * h
  ax <- xlim[2] - 0.05 * w
  list(
    ggplot2::annotate("segment", x = x0, xend = x0 + km * 1e3, y = y0, yend = y0,
                      linewidth = 1.2, colour = "grey25"),
    ggplot2::annotate("text", x = x0 + km * 5e2, y = y0 + 0.02 * h, label = paste(km, "km"),
                      size = 3, colour = "grey25"),
    ggplot2::annotate("segment", x = ax, xend = ax, y = ylim[2] - 0.14 * h,
                      yend = ylim[2] - 0.07 * h, linewidth = 1, colour = "grey25",
                      arrow = ggplot2::arrow(length = ggplot2::unit(0.12, "inches"),
                                             type = "closed")),
    ggplot2::annotate("text", x = ax, y = ylim[2] - 0.04 * h, label = "N", size = 4.2,
                      fontface = "bold", colour = "grey25")
  )
}

# Name shown on a static map: the site name, with its commune when the same name
# appears several times on the map (e.g. one company, several plants).
map_labels <- function(name, commune) {
  twice <- duplicated(name) | duplicated(name, fromLast = TRUE)
  ifelse(twice & !is_blank(commune), paste0(name, " (", title_case(commune), ")"), name)
}

# Sites of the territory (or of its main zone) for a specification.
static_selection <- function(sites, spec, terr, zone, dir) {
  keep <- in_territory(sites, terr)
  # Mainland map for France: overseas sites would stretch it to the whole world.
  if (terr$level == "france") keep <- keep & !(sites$region_code %in% DOM_REGIONS)
  sites <- sites[keep, , drop = FALSE]
  if (isTRUE(spec$zone)) {
    zone <- zone %||% territory_zones(sites, terr, dir)$zone_id[1]
    if (is.null(zone) || is.na(zone)) stop("no industrial zone in ", terr$name, call. = FALSE)
    terr <- territory("zone", zone, dir)
    sites <- sites[in_territory(sites, terr), , drop = FALSE]
  }
  list(sites = sites, terr = terr)
}

#' Static map of the sites of a territory
#' @param sites prepared sites ([prepare_sites()])
#' @param spec one row of [map_specs()] (or its id)
#' @param terr a [territory()]
#' @param background result of [load_background()] (optional)
#' @param zone industrial zone id for zoomed maps (default: largest of the territory)
#' @param dir folder of the reference tables
#' @return ggplot object
#' @export
map_static <- function(sites, spec, terr, background = NULL, zone = NULL,
                       dir = referentials_dir()) {
  if (is.character(spec)) spec <- map_spec(spec)
  sel <- static_selection(sites, spec, terr, zone, dir)
  md <- map_data(sel$sites, spec)
  d <- md$data
  if (nrow(d) == 0) {
    empty <- ggplot2::ggplot() +
      ggplot2::annotate("text", x = 0, y = 0, label = "Aucun site dans ce périmètre",
                        colour = "grey40") +
      ggplot2::labs(title = fill_title(spec$title, sel$terr), subtitle = spec$subtitle) +
      ggplot2::theme_void(base_size = 11)
    return(empty)
  }
  points <- sf::st_transform(sf::st_as_sf(d, coords = c("lon", "lat"), crs = WGS84), LAMBERT93)
  xy <- sf::st_coordinates(points)
  d$x <- xy[, 1]
  d$y <- xy[, 2]
  d$kt <- d$ges / 1e3
  # Extent: the whole territory when its outline is known (a zone: its sites only).
  bbox <- sf::st_bbox(points)
  if (!is.null(background) && sel$terr$level != "zone") {
    out <- sf::st_bbox(background$outline)
    bbox[c("xmin", "ymin")] <- pmin(bbox[c("xmin", "ymin")], out[c("xmin", "ymin")])
    bbox[c("xmax", "ymax")] <- pmax(bbox[c("xmax", "ymax")], out[c("xmax", "ymax")])
  }
  pad <- max(bbox$xmax - bbox$xmin, bbox$ymax - bbox$ymin, 2e4) * 0.06
  xlim <- c(bbox$xmin - pad, bbox$xmax + pad)
  ylim <- c(bbox$ymin - pad, bbox$ymax + pad)
  shape_by_perimeter <- spec$color_by != "perimeter"

  g <- ggplot2::ggplot()
  towns <- NULL
  if (!is.null(background)) {
    g <- g +
      ggplot2::geom_sf(data = background$departments, fill = "#f7f5f0", colour = "grey78",
                       linewidth = 0.3) +
      ggplot2::geom_sf(data = background$outline, fill = NA, colour = "grey35", linewidth = 0.6)
    if (!is.null(background$department_labels)) {
      g <- g + ggplot2::geom_sf_text(
        ggplot2::aes(label = toupper(.data$nom_officiel)), data = background$department_labels,
        colour = "grey72", size = 3.4, fontface = "bold"
      )
    }
    if (!is.null(background$towns) && nrow(background$towns)) {
      txy <- sf::st_coordinates(background$towns)
      inside <- txy[, 1] > xlim[1] & txy[, 1] < xlim[2] & txy[, 2] > ylim[1] & txy[, 2] < ylim[2]
      towns <- data.frame(x = txy[inside, 1], y = txy[inside, 2],
                          label = background$towns$name[inside])
      g <- g + ggplot2::geom_point(ggplot2::aes(x = .data$x, y = .data$y), data = towns,
                                   shape = 15, size = 1.4, colour = "grey45")
    }
  }
  fixed <- spec$size_by == "fixed"
  mapping <- if (shape_by_perimeter && fixed) {
    ggplot2::aes(x = .data$x, y = .data$y, fill = .data$color, shape = .data$perimeter)
  } else if (shape_by_perimeter) {
    ggplot2::aes(x = .data$x, y = .data$y, fill = .data$color, shape = .data$perimeter,
                 size = .data$kt)
  } else if (fixed) {
    ggplot2::aes(x = .data$x, y = .data$y, fill = .data$color)
  } else {
    ggplot2::aes(x = .data$x, y = .data$y, fill = .data$color, size = .data$kt)
  }
  params <- list(mapping = mapping, data = d, colour = "white", stroke = 0.4, alpha = 0.85)
  if (!shape_by_perimeter) params$shape <- 21
  if (fixed) params$size <- 3
  g <- g + do.call(ggplot2::geom_point, params) +
    ggplot2::scale_fill_manual(
      md$legend, values = md$palette, breaks = names(md$palette),
      guide = ggplot2::guide_legend(override.aes = list(shape = 21, size = 4))
    ) +
    map_furniture(xlim, ylim) +
    ggplot2::coord_sf(crs = LAMBERT93, xlim = xlim, ylim = ylim, expand = FALSE) +
    ggplot2::labs(title = fill_title(spec$title, sel$terr), subtitle = spec$subtitle,
                  caption = paste0("Sources : EU ETS, IREP, Géorisques, SIRENE",
                                   if (!is.null(background)) " ; fond IGN ADMIN EXPRESS")) +
    ggplot2::theme_void(base_size = 11) +
    ggplot2::theme(legend.position = "right", plot.title = ggplot2::element_text(face = "bold"),
                   legend.box.background = ggplot2::element_rect(colour = "grey55",
                                                                 fill = "white"),
                   legend.box.margin = ggplot2::margin(6, 8, 6, 8))
  if (shape_by_perimeter) {
    g <- g + ggplot2::scale_shape_manual(
      "Périmètre", values = PERIMETER_SHAPES, drop = TRUE,
      guide = ggplot2::guide_legend(override.aes = list(fill = "grey60", size = 4))
    )
  }
  if (!fixed) {
    g <- g + ggplot2::scale_size_area(
      "Émissions (kt CO2e)", max_size = 14,
      guide = ggplot2::guide_legend(override.aes = list(shape = 21, fill = "grey60"))
    )
  }
  # Site and town names in one repelled layer, so that they never overlap; towns
  # in grey, without leader line.
  labels <- rbind(d[!is.na(d$label), c("x", "y", "label"), drop = FALSE], towns)
  if (nrow(labels)) {
    town <- seq_len(nrow(labels)) > sum(!is.na(d$label))
    g <- g + if (requireNamespace("ggrepel", quietly = TRUE)) {
      ggrepel::geom_text_repel(ggplot2::aes(x = .data$x, y = .data$y, label = .data$label),
                               data = labels, colour = ifelse(town, "grey40", "grey10"),
                               size = ifelse(town, 2.5, 2.8),
                               fontface = ifelse(town, "plain", "bold"),
                               segment.colour = ifelse(town, NA, "grey45"),
                               min.segment.length = 0, max.overlaps = 40, seed = 1)
    } else {
      ggplot2::geom_text(ggplot2::aes(x = .data$x, y = .data$y, label = .data$label),
                         data = labels, size = 2.8, check_overlap = TRUE, vjust = -0.8)
    }
  }
  g
}
