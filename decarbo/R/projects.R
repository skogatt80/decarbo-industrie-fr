# Project rules of the original dashboard (DECISIONS-METIER.md), unchanged.
# These indicators use the private overlay only: no public source gives the
# abatement, CAPEX or commissioning status of each project. The public aids and
# grants of each site are listed by site_projects() (site_detail.R).

#' Duration used by ADEME calls to compare aid with avoided tonnes (years)
#' @export
AAP_DURATION_YEARS <- 20
#' DECARB FLASH: eliminating ceiling (EUR per tonne avoided over 20 years)
#' @export
DECARB_FLASH_CAP_EUR_T <- 80
#' DECARB IND: historical median (EUR per tonne avoided over 20 years), a benchmark
#' @export
DECARB_IND_MEDIAN_EUR_T <- 30
#' DECARB IND: minimum abatement to be eligible (t CO2e per year)
#' @export
AAP_MIN_ABATEMENT_T <- 1000
#' One EPR unit (MW), to read the electric power called by projects
#' @export
EPR_MW <- 1600
#' First year counted in the commissioned projects
#' @export
COMMISSIONED_FROM_YEAR <- 2015

#' Project status levels and commissioning probability (working assumption)
#' @export
PROJECT_STATUS_PROBABILITY <- c("Certain" = 1, "Mis en service" = 1, "Potentiel" = 0.5,
                                "A risque" = 0.25, "Abandonné" = 0)

#' Position of a public cost per tonne (over 20 years) against the ADEME thresholds
#'
#' The two thresholds do not have the same status: 80 EUR/t is the eliminating
#' DECARB FLASH ceiling, 30 EUR/t the historical DECARB IND median (a benchmark).
#' @param cost_20y EUR per tonne avoided over 20 years
#' @return list(level, label, colour, below_cap, below_median), NULL if unknown
#' @export
aap_position <- function(cost_20y) {
  if (is.null(cost_20y) || length(cost_20y) == 0 || is.na(cost_20y)) return(NULL)
  if (cost_20y <= DECARB_IND_MEDIAN_EUR_T) {
    list(level = "median", label = "≤ médiane DECARB IND", colour = "#2e9e5b",
         below_cap = TRUE, below_median = TRUE)
  } else if (cost_20y <= DECARB_FLASH_CAP_EUR_T) {
    list(level = "eligible", label = "≤ plafond DECARB FLASH", colour = "#d9a441",
         below_cap = TRUE, below_median = FALSE)
  } else {
    list(level = "above", label = "> plafond DECARB FLASH", colour = "#b5471f",
         below_cap = FALSE, below_median = FALSE)
  }
}

# Cost per tonne of a group: SUM of money / SUM of weighted abatement, never the
# mean of per-project ratios (a 10 kEUR project would weigh as much as a 10 MEUR one).
# Unit: EUR per tonne avoided PER YEAR (abatement is an annual flow).
cost_block <- function(projects) {
  capex <- sum(projects$capex, na.rm = TRUE)
  aid <- sum(projects$aid_total, na.rm = TRUE)
  abated <- sum(projects$abatement_t * projects$probability, na.rm = TRUE)
  list(n = nrow(projects), capex = capex, aid = aid, abatement_weighted = abated,
       private_cost = if (abated > 0) capex / abated else NA_real_,
       public_cost = if (abated > 0) aid / abated else NA_real_)
}

#' Key figures of a set of projects
#'
#' Abandoned projects are left out of every aggregate. A project is "engaged"
#' when commissioned or certain, or when it won at least one aid. Water is a
#' change of consumption (negative = savings), so savings and extra use are
#' reported separately. The public cost comparable with the ADEME thresholds is
#' aid / (annual abatement x 20 years), over the laureate projects only.
#' @param projects result of [clean_private_projects()]
#' @return named list
#' @export
project_indicators <- function(projects) {
  if (is.null(projects) || nrow(projects) == 0) {
    return(list(n_projects = 0L, groups = NULL))
  }
  active <- projects[!(projects$status %in% "Abandonné"), , drop = FALSE]
  weighted <- sum(active$abatement_t * active$probability, na.rm = TRUE)
  commissioned <- projects[projects$status %in% "Mis en service" &
                             !is.na(projects$commissioning_year) &
                             projects$commissioning_year >= COMMISSIONED_FROM_YEAR, ,
                           drop = FALSE]
  water <- projects$water_m3
  engaged <- active$status %in% c("Mis en service", "Certain") | (active$is_laureate %in% TRUE)
  laureates <- active[active$is_laureate %in% TRUE, , drop = FALSE]
  with_abatement <- laureates[!is.na(laureates$abatement_t) & laureates$abatement_t > 0, ,
                              drop = FALSE]
  gross <- sum(with_abatement$abatement_t)
  laureate_weighted <- sum(with_abatement$abatement_t * with_abatement$probability, na.rm = TRUE)
  aid_laureates <- sum(laureates$aid_total, na.rm = TRUE)
  over_20y <- gross * AAP_DURATION_YEARS
  ratio <- function(num, den) if (den > 0) num / den else NA_real_
  list(
    n_projects = nrow(projects),
    capex_total = sum(projects$capex, na.rm = TRUE),
    abatement_total_t = sum(projects$abatement_t[projects$abatement_t > 0], na.rm = TRUE),
    electric_power_mw = sum(active$electric_power_mw, na.rm = TRUE),
    epr_units = sum(active$electric_power_mw, na.rm = TRUE) / EPR_MW,
    n_grid_connection = sum(projects$grid_connection %in% TRUE),
    match_rate_pct = round(100 * mean(projects$site_found), 1),
    abatement_low_t = sum(active$abatement_t[active$status %in% c("Certain", "Mis en service")],
                          na.rm = TRUE),
    abatement_weighted_t = weighted,
    abatement_high_t = sum(active$abatement_t[active$abatement_t > 0], na.rm = TRUE),
    abatement_active_net_t = sum(active$abatement_t, na.rm = TRUE),
    private_cost_per_t = ratio(sum(active$capex, na.rm = TRUE), weighted),
    public_cost_per_t = ratio(sum(active$aid_total, na.rm = TRUE), weighted),
    n_commissioned = nrow(commissioned),
    abatement_commissioned_t = sum(commissioned$abatement_t, na.rm = TRUE),
    water_savings_m3 = -sum(water[!is.na(water) & water < 0]),
    water_extra_m3 = sum(water[!is.na(water) & water > 0]),
    groups = list(engaged = cost_block(active[engaged, , drop = FALSE]),
                  to_confirm = cost_block(active[!engaged, , drop = FALSE])),
    n_laureates = nrow(laureates),
    aid_laureates = aid_laureates,
    abatement_laureates_t = gross,
    abatement_laureates_weighted_t = laureate_weighted,
    public_cost_laureates_per_t = ratio(aid_laureates, gross),
    public_cost_laureates_20y = ratio(aid_laureates, over_20y),
    abatement_laureates_20y_t = over_20y,
    n_above_aap_minimum = sum(active$abatement_t >= AAP_MIN_ABATEMENT_T, na.rm = TRUE)
  )
}

#' Active projects of a set of sites (not abandoned, with a year and an abatement)
#' @param projects result of [clean_private_projects()]
#' @param site_ids public site ids to keep (default: all)
#' @return data.frame
#' @export
active_projects <- function(projects, site_ids = NULL) {
  keep <- !(projects$status %in% "Abandonné") & !is.na(projects$commissioning_year) &
    !is.na(projects$abatement_t) & projects$abatement_t > 0
  if (!is.null(site_ids)) keep <- keep & projects$site_id %in% site_ids
  projects[keep, , drop = FALSE]
}

#' Abatement cumulated by the projects commissioned at each year
#'
#' Only the projects commissioned after `after` count: those commissioned
#' earlier are already in the observed emissions (the original dashboard
#' counted them twice).
#' @param projects active projects
#' @param years years
#' @param weighted weight by the commissioning probability
#' @param after latest observed year
#' @return numeric vector
#' @export
cumulated_abatement <- function(projects, years, weighted = FALSE, after = -Inf) {
  if (is.null(projects) || nrow(projects) == 0) return(rep(0, length(years)))
  w <- if (weighted) projects$probability else rep(1, nrow(projects))
  w[is.na(w)] <- 0
  vapply(years, function(y) {
    on <- projects$commissioning_year <= y & projects$commissioning_year > after
    sum(projects$abatement_t[on] * w[on])
  }, numeric(1))
}

#' Emission level reachable with the roadmap projects, year by year
#'
#' From the latest observed level of the active sites, minus the abatement of
#' the active projects commissioned after that year: `certain_t` counts only the
#' certain or commissioned projects, `weighted_t` weighs every project by its
#' commissioning probability, `all_t` counts every project in full.
#' @param sites prepared sites
#' @param projects result of [clean_private_projects()]
#' @param keep logical filter on sites
#' @param until last year
#' @return data.frame(year, certain_t, weighted_t, all_t) with attributes
#'   `n_projects` and `n_fid` (projects with a FID year), or NULL without project
#' @export
project_projection <- function(sites, projects, keep = TRUE, until = 2030) {
  d <- emission_series(sites, keep)
  if (nrow(d) == 0 || is.null(projects) || nrow(projects) == 0) return(NULL)
  last <- max(d$year)
  kept <- sites$site_id[rep_len(keep, nrow(sites)) %in% TRUE]
  act <- active_projects(projects, kept)
  act <- act[act$commissioning_year > last, , drop = FALSE]
  if (nrow(act) == 0 || until <= last) return(NULL)
  level <- d$emissions_t[d$year == last]
  years <- seq(last, until)
  sure <- act[act$status %in% c("Certain", "Mis en service"), , drop = FALSE]
  out <- data.frame(
    year = years,
    certain_t = pmax(level - cumulated_abatement(sure, years), 0),
    weighted_t = pmax(level - cumulated_abatement(act, years, weighted = TRUE), 0),
    all_t = pmax(level - cumulated_abatement(act, years), 0)
  )
  attr(out, "n_projects") <- nrow(act)
  attr(out, "n_fid") <- sum(!is.na(act$fid_year))
  out
}

#' Remaining gap to a target once the roadmap projects are counted
#'
#' Reachable level = latest observed level minus the weighted abatement of the
#' projects commissioned after that year and by `target_year`; compared with the
#' rebased target.
#' @param sites prepared sites
#' @param projects result of [clean_private_projects()]
#' @param trajectory one element of [load_trajectories()]
#' @param keep logical filter on sites
#' @param target_year horizon
#' @return list(level_t, target_t, remaining_t, remaining_pct, year)
#' @export
roadmap_gap <- function(sites, projects, trajectory, keep = TRUE, target_year = 2030) {
  empty <- list(level_t = NA_real_, target_t = NA_real_, remaining_t = NA_real_,
                remaining_pct = NA_real_, year = target_year)
  if (is.null(projects) || nrow(projects) == 0) return(empty)
  d <- trajectory_vs_target(sites, trajectory, keep, until = target_year)
  if (nrow(d) == 0 || all(is.na(d$observed_t))) return(empty)
  last <- max(d$year[!is.na(d$observed_t)])
  observed <- d$observed_t[d$year == last]
  target <- d$target_t[d$year == target_year]
  if (is.na(target) || target <= 0) return(empty)
  kept <- sites$site_id[rep_len(keep, nrow(sites)) %in% TRUE]
  abated <- cumulated_abatement(active_projects(projects, kept), target_year, weighted = TRUE,
                                after = last)
  level <- max(observed - abated, 0)
  list(level_t = level, target_t = target, remaining_t = level - target,
       remaining_pct = 100 * (level / target - 1), year = target_year)
}
