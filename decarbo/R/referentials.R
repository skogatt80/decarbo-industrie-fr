# Versioned reference tables (referentiels/*.csv), read as text.

#' Read one reference table
#' @param name file name without `.csv`
#' @param dir folder of the reference tables
#' @return data.frame of character columns (empty cells are NA)
#' @export
read_referential <- function(name, dir = referentials_dir()) {
  path <- file.path(dir, paste0(name, ".csv"))
  if (!file.exists(path)) stop("missing reference table ", path, call. = FALSE)
  utils::read.csv(path, colClasses = "character", fileEncoding = "UTF-8",
                  na.strings = "", check.names = FALSE)
}

#' Region names (INSEE COG)
#' @param dir folder of the reference tables
#' @return named character vector, names = region codes
#' @export
region_names <- function(dir = referentials_dir()) {
  r <- read_referential("regions", dir)
  stats::setNames(r$region_name, r$region_code)
}

#' Department names (INSEE COG)
#' @param dir folder of the reference tables
#' @return named character vector, names = department codes
#' @export
department_names <- function(dir = referentials_dir()) {
  d <- read_referential("departments", dir)
  stats::setNames(d$department_name, d$department)
}

#' Industrial zones (lists of INSEE commune codes)
#'
#' `zibac` is TRUE only for the laureates of the ZIBaC call confirmed by the
#' public source given in `zibac_source`; `trajectory` names the zone's own
#' target in `trajectories.csv` (empty: the national SNBC applies).
#' @param dir folder of the reference tables
#' @return data.frame(zone_id, zone_name, zibac, trajectory, zibac_source, note)
#'   with a list column `insee_codes`
#' @export
industrial_zones <- function(dir = referentials_dir()) {
  z <- read_referential("industrial_zones", dir)
  z$insee_codes <- strsplit(z$insee_codes, ";", fixed = TRUE)
  z$zibac <- z$zibac %in% "true"
  z
}
