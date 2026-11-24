# Curated tables (data/curated/*.parquet, built by `uv run decarbo all`).

#' Perimeter labels, in display order
#' @export
PERIMETERS <- c("TOP 50 national", "TOP régional", "Industriel soumis à l'ETS", "Hors ETS")

#' Read the curated tables
#' @param dir folder of the Parquet files
#' @param tables table names to read (missing files are skipped with a warning)
#' @return named list of data.frames
#' @export
read_curated <- function(dir = curated_dir(),
                         tables = c("base_sites", "emissions", "allocations", "site_aids",
                                    "ademe_aids", "site_identifiers",
                                    "innovation_fund_projects", "top50_objectives",
                                    "journal")) {
  out <- list()
  for (name in tables) {
    path <- file.path(dir, paste0(name, ".parquet"))
    if (!file.exists(path)) {
      warning("curated table not found: ", path, " (run `uv run decarbo all`)", call. = FALSE)
      next
    }
    out[[name]] <- as.data.frame(arrow::read_parquet(path))
  }
  out
}

#' Columns of yearly emissions (`ges_<year>`)
#' @param sites data.frame
#' @return integer vector of years, ascending
#' @export
ges_years <- function(sites) {
  cols <- grep("^ges_[0-9]{4}$", names(sites), value = TRUE)
  sort(as.integer(sub("ges_", "", cols)))
}

#' Sites ready for indicators, maps and charts
#'
#' Starts from `base_sites` (one row per site of the perimeter). Adds:
#' `perimeter` as a factor in [PERIMETERS] order, `ges` and `ges_year` (latest
#' positive yearly value, for map sizes), and makes sure every flag is logical.
#' Missing years stay missing: nothing is carried forward or interpolated.
#' @param base_sites table `base_sites`
#' @return data.frame
#' @export
prepare_sites <- function(base_sites) {
  s <- as.data.frame(base_sites)
  s$perimeter <- factor(s$perimeter, levels = PERIMETERS)
  for (flag in c("active", "is_ets", "ets_open", "carbon_leakage")) {
    if (!is.null(s[[flag]])) s[[flag]] <- as.logical(s[[flag]])
  }
  years <- ges_years(s)
  s$ges <- NA_real_
  s$ges_year <- NA_integer_
  for (y in rev(years)) {
    v <- s[[paste0("ges_", y)]]
    take <- is.na(s$ges) & !is.na(v) & v > 0
    s$ges[take] <- v[take]
    s$ges_year[take] <- y
  }
  s$target_2030_t <- site_contract_target(s)
  s
}

#' 2030 target of a site's TOP 50 contract, in tonnes
#'
#' Emissions of the contract's base year times the central 2030 reduction, only
#' when the contract covers this site alone (a contract over several sites is
#' never split) and the base year is observed for the site.
#' @param sites sites with `contract`, `base_year`, `target_2030_central_pct`
#'   and the `ges_<year>` columns
#' @return numeric vector (NA when not applicable)
#' @export
site_contract_target <- function(sites) {
  out <- rep(NA_real_, nrow(sites))
  if (is.null(sites$contract) || is.null(sites$target_2030_central_pct)) return(out)
  members <- table(sites$contract)
  single <- !is.na(sites$contract) & as.vector(members[sites$contract]) %in% 1
  for (i in which(single & !is.na(sites$base_year) & !is.na(sites$target_2030_central_pct))) {
    base <- sites[[paste0("ges_", sites$base_year[i])]][i]
    if (!is.null(base) && !is.na(base) && base > 0) {
      out[i] <- base * (1 + sites$target_2030_central_pct[i] / 100)
    }
  }
  out
}
