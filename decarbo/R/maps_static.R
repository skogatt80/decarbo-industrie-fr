# Static maps (ggplot2 + sf), for reports and PNG exports.

LAMBERT93 <- 2154
WGS84 <- 4326

#' Background layers of a territory (IGN ADMIN EXPRESS COG CARTO)
#'
#' The GeoPackage is not versioned (52 MB): pass its path, or set the option
#' `decarbo.background_gpkg`. Without it, maps are drawn without background.
#' @param terr a [territory()]
#' @param gpkg path of the ADMIN EXPRESS COG CARTO GeoPackage
#' @param dir folder of the reference tables
#' @return list(departments = sf, outline = sf) in Lambert-93, or NULL
#' @export
load_background <- function(terr, gpkg = getOption("decarbo.background_gpkg"),
                            dir = referentials_dir()) {
  if (is.null(gpkg) || !file.exists(gpkg)) return(NULL)
  deps <- sf::st_read(gpkg, layer = "departement", quiet = TRUE)
  keep <- switch(terr$level,
    france = !grepl("^97", deps$code_insee),
    region = deps$code_insee_de_la_region %in% terr$code,
    department = deps$code_insee %in% terr$code,
    zone = deps$code_insee %in% unique(substr(terr$insee_codes, 1, 2))
  )
  deps <- sf::st_transform(deps[keep, c("code_insee", "nom_officiel")], LAMBERT93)
  list(departments = deps, outline = sf::st_sf(geometry = sf::st_union(deps)))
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
  bbox <- sf::st_bbox(points)
  pad <- max(bbox$xmax - bbox$xmin, bbox$ymax - bbox$ymin, 2e4) * 0.08
  shape_by_perimeter <- spec$color_by != "perimeter"

  g <- ggplot2::ggplot()
  if (!is.null(background)) {
    g <- g +
      ggplot2::geom_sf(data = background$departments, fill = "#f7f5f0", colour = "grey78",
                       linewidth = 0.3) +
      ggplot2::geom_sf(data = background$outline, fill = NA, colour = "grey35", linewidth = 0.6)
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
    ggplot2::coord_sf(crs = LAMBERT93, xlim = c(bbox$xmin - pad, bbox$xmax + pad),
                      ylim = c(bbox$ymin - pad, bbox$ymax + pad), expand = FALSE) +
    ggplot2::labs(title = fill_title(spec$title, sel$terr), subtitle = spec$subtitle,
                  caption = "Sources : EU ETS, IREP, Géorisques, SIRENE ; fond IGN ADMIN EXPRESS") +
    ggplot2::theme_void(base_size = 11) +
    ggplot2::theme(legend.position = "right", plot.title = ggplot2::element_text(face = "bold"))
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
  labelled <- d[!is.na(d$label), , drop = FALSE]
  if (nrow(labelled)) {
    g <- g + if (requireNamespace("ggrepel", quietly = TRUE)) {
      ggrepel::geom_text_repel(ggplot2::aes(x = .data$x, y = .data$y, label = .data$label),
                               data = labelled, size = 2.8, min.segment.length = 0,
                               max.overlaps = 30, seed = 1)
    } else {
      ggplot2::geom_text(ggplot2::aes(x = .data$x, y = .data$y, label = .data$label),
                         data = labelled, size = 2.8, check_overlap = TRUE, vjust = -0.8)
    }
  }
  g
}
