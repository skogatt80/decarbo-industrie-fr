# Official target trajectories (referentiels/trajectories.csv). Each one is a
# percentage of its base year level, so it applies to any observed base (a
# region, the sites of a perimeter, an industrial zone).

#' Load the target trajectories
#' @param dir folder of the reference tables
#' @return named list of trajectories: name, label, base_year, provisional, source,
#'   points = data.frame(year, pct)
#' @export
load_trajectories <- function(dir = referentials_dir()) {
  t <- read_referential("trajectories", dir)
  lapply(split(t, t$trajectory), function(d) {
    d <- d[order(as.integer(d$year)), ]
    list(
      name = d$trajectory[1], label = d$label[1], base_year = as.integer(d$base_year[1]),
      provisional = identical(d$provisional[1], "true"), source = d$source[1],
      points = data.frame(year = as.integer(d$year), pct = as.numeric(d$pct))
    )
  })
}

#' Target level of a trajectory in a given year (% of its base year, linear)
#' @param trajectory one element of [load_trajectories()]
#' @param year numeric vector
#' @return numeric vector
#' @export
target_pct <- function(trajectory, year) {
  p <- trajectory$points
  stats::approx(p$year, p$pct, xout = year, rule = 2)$y
}

#' Target trajectory over years, optionally in absolute terms
#' @param trajectory one element of [load_trajectories()]
#' @param years years (default: base year to 2050)
#' @param base observed level of the base year; `value` = base * pct / 100
#' @return data.frame(year, pct, value)
#' @export
target_trajectory <- function(trajectory, years = NULL, base = NULL) {
  years <- years %||% seq(min(trajectory$points$year), 2050)
  pct <- target_pct(trajectory, years)
  data.frame(year = years, pct = pct, value = if (is.null(base)) NA_real_ else base * pct / 100)
}

#' Trajectory to compare a perimeter with
#'
#' TOP 50 national: national plan for the 50 sites; ETS industry: Fit for 55;
#' any other perimeter (regional TOP, outside ETS): SNBC for industry.
#' @param perimeter perimeter label
#' @param trajectories result of [load_trajectories()]
#' @param snbc SNBC version used by default (`snbc2` in force, `snbc3` draft)
#' @return one trajectory
#' @export
trajectory_for_perimeter <- function(perimeter, trajectories, snbc = "snbc2") {
  name <- switch(as.character(perimeter),
    "TOP 50 national" = "plan50",
    "Industriel soumis à l'ETS" = "ets",
    snbc
  )
  trajectories[[name]]
}
