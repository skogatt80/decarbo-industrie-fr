# Indicators on public data. Rules kept from the original dashboard
# (DECISIONS-METIER.md):
#   * temporal aggregates use active sites only (closed sites are left out of
#     every year, so that the series is not a mix of fleets);
#   * the gap to a target rebases the trajectory on its official base year when
#     it is observed, otherwise on the earliest observed year;
# and fixed:
#   * the base year actually used is returned with a `rebased` flag and a label;
#   * missing years stay missing (no carry-forward): `coverage()` says how many
#     sites report each year.

.keep <- function(sites, keep) {
  keep <- rep_len(keep, nrow(sites)) & (sites$active %in% TRUE)
  sites[keep %in% TRUE, , drop = FALSE]
}

#' Emissions per year of a group of active sites
#' @param sites prepared sites ([prepare_sites()])
#' @param keep logical filter (perimeter, territory...)
#' @return data.frame(year, emissions_t, n_sites), years with emissions only
#' @export
emission_series <- function(sites, keep = TRUE) {
  s <- .keep(sites, keep)
  years <- ges_years(sites)
  d <- data.frame(
    year = years,
    emissions_t = vapply(years, function(y) sum(s[[paste0("ges_", y)]], na.rm = TRUE), 0),
    n_sites = vapply(years, function(y) sum(!is.na(s[[paste0("ges_", y)]])), 0L)
  )
  d[d$emissions_t > 0, , drop = FALSE]
}

#' Reporting coverage per year of a group of active sites
#' @inheritParams emission_series
#' @return data.frame(year, n_reporting, n_sites, share)
#' @export
coverage <- function(sites, keep = TRUE) {
  s <- .keep(sites, keep)
  years <- ges_years(sites)
  n_rep <- vapply(years, function(y) sum(!is.na(s[[paste0("ges_", y)]])), 0L)
  data.frame(year = years, n_reporting = n_rep, n_sites = nrow(s),
             share = if (nrow(s)) n_rep / nrow(s) else NA_real_)
}

#' Gap (%) between observed emissions and a target trajectory
#'
#' The trajectory is rebased on the observed level of its official base year
#' when available, otherwise on the earliest observed year (`rebased = TRUE`).
#' @inheritParams emission_series
#' @param trajectory one element of [load_trajectories()]
#' @return list: observed_t, target_t, gap_pct, year, base_year,
#'   official_base_year, rebased, label
#' @export
gap_to_target <- function(sites, trajectory, keep = TRUE) {
  empty <- list(observed_t = NA_real_, target_t = NA_real_, gap_pct = NA_real_, year = NA,
                base_year = NA, official_base_year = trajectory$base_year, rebased = NA,
                label = "pas de données")
  d <- emission_series(sites, keep)
  if (nrow(d) == 0) return(empty)
  official <- trajectory$base_year
  base_year <- if (official %in% d$year) official else min(d$year)
  year <- max(d$year)
  base <- d$emissions_t[d$year == base_year]
  observed <- d$emissions_t[d$year == year]
  target <- base * target_pct(trajectory, year) / target_pct(trajectory, base_year)
  rebased <- base_year != official
  list(
    observed_t = observed, target_t = target, gap_pct = 100 * (observed / target - 1),
    year = year, base_year = base_year, official_base_year = official, rebased = rebased,
    label = if (rebased) {
      sprintf("base %d (année de référence %d non observée)", base_year, official)
    } else {
      sprintf("base %d", base_year)
    }
  )
}

#' Observed emissions and rebased target, year by year
#' @inheritParams gap_to_target
#' @param until last year of the target
#' @return data.frame(year, observed_t, target_t)
#' @export
trajectory_vs_target <- function(sites, trajectory, keep = TRUE, until = 2050) {
  d <- emission_series(sites, keep)
  if (nrow(d) == 0) return(data.frame(year = integer(0), observed_t = numeric(0),
                                      target_t = numeric(0)))
  gap <- gap_to_target(sites, trajectory, keep)
  years <- seq(min(d$year), until)
  base <- d$emissions_t[d$year == gap$base_year]
  target <- base * target_pct(trajectory, years) / target_pct(trajectory, gap$base_year)
  target[years < gap$base_year] <- NA  # no target before the base year
  data.frame(year = years, observed_t = d$emissions_t[match(years, d$year)], target_t = target)
}

#' Colour of a gap to target (green below, orange slightly above, red above)
#' @param gap_pct numeric
#' @return colour string
#' @export
gap_color <- function(gap_pct) {
  if (is.na(gap_pct)) return("grey")
  if (gap_pct <= 0) return("#2e9e5b")
  if (gap_pct <= 10) return("#e9883e")
  "#b5471f"
}

#' Progress of the TOP 50 contracts against their 2030 targets
#'
#' Only for contracts that state a base year: observed change between the base
#' year and the latest year, on the contract sites that report both years,
#' compared with the straight path from the base year to the 2030 target.
#' Targets apply to the contract scope (sometimes several sites): never split.
#' @param sites prepared sites with the contract columns of `base_sites`
#' @return data.frame, one row per contract
#' @export
contract_progress <- function(sites) {
  s <- sites[!is.na(sites$contract), , drop = FALSE]
  if (nrow(s) == 0) return(data.frame())
  years <- ges_years(sites)
  rows <- lapply(split(s, s$contract), function(d) {
    base_year <- d$base_year[1]
    out <- data.frame(
      contract = d$contract[1], objective_scope = d$objective_scope[1], n_sites = nrow(d),
      base_year = base_year, year = NA_integer_, n_compared = 0L, base_t = NA_real_,
      current_t = NA_real_, change_pct = NA_real_, expected_pct = NA_real_,
      target_2030_central_pct = d$target_2030_central_pct[1],
      target_2030_ambitious_pct = d$target_2030_ambitious_pct[1], status = NA_character_
    )
    if (is.na(base_year) || !(base_year %in% years)) {
      out$status <- "année de base non précisée"
      return(out)
    }
    year <- max(years)
    base <- d[[paste0("ges_", base_year)]]
    current <- d[[paste0("ges_", year)]]
    both <- !is.na(base) & !is.na(current)
    out$year <- year
    out$n_compared <- sum(both)
    if (!any(both)) {
      out$status <- "pas de série comparable"
      return(out)
    }
    out$base_t <- sum(base[both])
    out$current_t <- sum(current[both])
    out$change_pct <- 100 * (out$current_t / out$base_t - 1)
    out$expected_pct <- out$target_2030_central_pct * (year - base_year) / (2030 - base_year)
    out$status <- if (out$change_pct <= out$expected_pct) "en avance" else "en retard"
    out
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

#' Carbon exposure: verified emissions minus free allocation (EU ETS)
#' @param emissions table `emissions`
#' @param allocations table `allocations`
#' @param year year (default: latest verified year)
#' @param eua_price_eur price of one allowance (EUR/t); when given, `cost_eur`
#'   values the shortfall
#' @return data.frame(site_id, year, verified_t, free_t, shortfall_t, cost_eur)
#' @export
carbon_exposure <- function(emissions, allocations, year = NULL, eua_price_eur = NULL) {
  v <- emissions[emissions$source == "eu_ets" & emissions$status == "verified", ]
  year <- year %||% max(v$year)
  v <- v[v$year == year, ]
  verified <- stats::aggregate(value_t ~ site_id, v, sum)
  names(verified)[2] <- "verified_t"
  a <- allocations[allocations$year == year, ]
  free <- if (nrow(a)) stats::aggregate(free_allocation_t ~ site_id, a, sum) else
    data.frame(site_id = character(0), free_allocation_t = numeric(0))
  names(free)[2] <- "free_t"
  out <- merge(verified, free, by = "site_id", all.x = TRUE)
  out$free_t[is.na(out$free_t)] <- 0
  out$year <- year
  out$shortfall_t <- out$verified_t - out$free_t
  out$cost_eur <- if (is.null(eua_price_eur)) NA_real_ else pmax(out$shortfall_t, 0) * eua_price_eur
  out[order(-out$shortfall_t), c("site_id", "year", "verified_t", "free_t", "shortfall_t",
                                 "cost_eur")]
}

#' Key figures of a territory
#' @param sites prepared sites
#' @param trajectories result of [load_trajectories()]
#' @param terr a [territory()] (default: all the sites)
#' @param snbc SNBC version for the territory and the non-ETS perimeters
#' @return named list
#' @export
summary_indicators <- function(sites, trajectories, terr = NULL, snbc = "snbc2") {
  if (!is.null(terr)) sites <- sites[in_territory(sites, terr), , drop = FALSE]
  active <- sites$active %in% TRUE
  is_perim <- function(p) sites$perimeter %in% p
  recent <- function(keep) {
    sum(sites$ges[keep & active & sites$ges_year %in% sites$ref_year], na.rm = TRUE)
  }
  ets_label <- PERIMETERS[3]
  list(
    ref_year = suppressWarnings(max(sites$ref_year, na.rm = TRUE)),
    n_sites = nrow(sites),
    n_active = sum(active),
    n_by_perimeter = table(sites$perimeter),
    emissions_t = recent(TRUE),
    emissions_top50_t = recent(is_perim(PERIMETERS[1])),
    emissions_ets_t = recent(is_perim(ets_label)),
    n_carbon_leakage = sum(sites$carbon_leakage %in% TRUE),
    n_inactive = sum(!active),
    aid_eur = sum(sites$aid_eur, na.rm = TRUE),
    aid_decarb_eur = sum(sites$aid_decarb_eur, na.rm = TRUE),
    n_sites_with_aid = sum(sites$n_aids > 0, na.rm = TRUE),
    if_grant_meur = sum(sites$if_grant_meur, na.rm = TRUE),
    gap_territory = gap_to_target(sites, trajectories[[snbc]]),
    gap_top50 = gap_to_target(sites, trajectories$plan50, is_perim(PERIMETERS[1])),
    gap_ets = gap_to_target(sites, trajectories$ets, is_perim(ets_label))
  )
}
