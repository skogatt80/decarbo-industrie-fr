# A territory replaces the Hauts-de-France globals of the original dashboard
# (depts_hdf, bbox_hdf_lonlat, zoom_dunkerque_lonlat): any level, bounding box
# computed from the sites, industrial zones found inside.

DOM_REGIONS <- c("01", "02", "03", "04", "06")

#' Define a territory
#' @param level `france`, `region`, `department` or `zone` (industrial zone)
#' @param code region or department code (INSEE), or zone id (industrial_zones.csv)
#' @param dir folder of the reference tables
#' @return object of class `decarbo_territory`
#' @export
territory <- function(level = c("france", "region", "department", "zone"), code = NULL,
                      dir = referentials_dir()) {
  level <- match.arg(level)
  insee <- NULL
  if (level == "zone") {
    zones <- industrial_zones(dir)
    row <- match(code, zones$zone_id)
    if (is.na(row)) stop("unknown industrial zone ", code, call. = FALSE)
    insee <- zones$insee_codes[[row]]
  }
  name <- switch(level,
    france = "France",
    region = region_names(dir)[[code]],
    department = department_names(dir)[[code]],
    zone = zones$zone_name[row]
  )
  structure(list(level = level, code = code, name = name, insee_codes = insee),
            class = "decarbo_territory")
}

#' @export
print.decarbo_territory <- function(x, ...) {
  cat("<territory>", x$level, if (!is.null(x$code)) x$code, "-", x$name, "\n")
  invisible(x)
}

#' Sites inside a territory
#' @param sites data.frame with `region_code`, `department`, `insee_code`
#' @param terr a [territory()]
#' @return logical vector
#' @export
in_territory <- function(sites, terr) {
  switch(terr$level,
    france = rep(TRUE, nrow(sites)),
    region = sites$region_code %in% terr$code,
    department = sites$department %in% terr$code,
    zone = sites$insee_code %in% terr$insee_codes
  )
}

#' Bounding box of the sites of a territory (lon/lat, with a margin)
#'
#' For France, overseas regions are left out so that the mainland map stays
#' readable.
#' @param sites data.frame with `lon`, `lat`
#' @param terr a [territory()]
#' @param margin share of the extent added on each side
#' @return named numeric vector lon_min, lon_max, lat_min, lat_max (NA if no site)
#' @export
territory_bbox <- function(sites, terr, margin = 0.05) {
  keep <- in_territory(sites, terr) & !is.na(sites$lon) & !is.na(sites$lat)
  if (terr$level == "france") keep <- keep & !(sites$region_code %in% DOM_REGIONS)
  if (!any(keep)) return(c(lon_min = NA, lon_max = NA, lat_min = NA, lat_max = NA))
  lon <- range(sites$lon[keep])
  lat <- range(sites$lat[keep])
  dx <- max(diff(lon), 0.05) * margin
  dy <- max(diff(lat), 0.05) * margin
  c(lon_min = lon[1] - dx, lon_max = lon[2] + dx, lat_min = lat[1] - dy, lat_max = lat[2] + dy)
}

#' Industrial zones with at least one site in the territory
#' @param sites data.frame with `insee_code`
#' @param terr a [territory()]
#' @param dir folder of the reference tables
#' @return data.frame(zone_id, zone_name, n_sites), largest first
#' @export
territory_zones <- function(sites, terr, dir = referentials_dir()) {
  zones <- industrial_zones(dir)
  inside <- sites[in_territory(sites, terr), , drop = FALSE]
  n <- vapply(zones$insee_codes, function(codes) sum(inside$insee_code %in% codes), integer(1))
  out <- data.frame(zone_id = zones$zone_id, zone_name = zones$zone_name, n_sites = n)
  out <- out[out$n_sites > 0, , drop = FALSE]
  out[order(-out$n_sites), , drop = FALSE]
}
