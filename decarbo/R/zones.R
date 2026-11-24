# Industrial zones (referentiels/industrial_zones.csv): their own target when
# one is published (ZIBaC), their emissions and their gap to the target.

#' Target trajectory of an industrial zone
#'
#' The zone's own target when `industrial_zones.csv` names one that is loaded,
#' otherwise the national SNBC for industry.
#' @param zone_id zone id
#' @param zones result of [industrial_zones()]
#' @param trajectories result of [load_trajectories()]
#' @param snbc SNBC version used by default
#' @return one trajectory
#' @export
zone_trajectory <- function(zone_id, zones, trajectories, snbc = "snbc2") {
  name <- zones$trajectory[match(zone_id, zones$zone_id)]
  if (length(name) == 1 && !is.na(name) && !is.null(trajectories[[name]])) {
    return(trajectories[[name]])
  }
  trajectories[[snbc]]
}

#' Industrial zones of a territory: emissions, change since 2019 and gap to target
#'
#' Same rules as the other indicators: active sites only, the target rebased
#' on its base year when observed.
#' @param sites prepared sites
#' @param terr a [territory()]
#' @param zones result of [industrial_zones()]
#' @param trajectories result of [load_trajectories()]
#' @param snbc SNBC version for the zones without their own target
#' @return data.frame, one row per zone with at least one site, largest first:
#'   zone_id, zone_name, zibac, n_sites (active), emissions_t, year,
#'   change_2019_pct, trajectory, own_target, gap_pct, gap_label
#' @export
zone_overview <- function(sites, terr, zones, trajectories, snbc = "snbc2") {
  inside <- sites[in_territory(sites, terr), , drop = FALSE]
  rows <- lapply(seq_len(nrow(zones)), function(i) {
    zs <- inside[inside$insee_code %in% zones$insee_codes[[i]], , drop = FALSE]
    if (nrow(zs) == 0) return(NULL)
    traj <- zone_trajectory(zones$zone_id[i], zones, trajectories, snbc)
    gap <- gap_to_target(zs, traj)
    series <- emission_series(zs)
    ref <- series$emissions_t[series$year == 2019]
    change <- if (length(ref) && !is.na(gap$observed_t)) 100 * (gap$observed_t / ref - 1) else NA
    data.frame(
      zone_id = zones$zone_id[i], zone_name = zones$zone_name[i], zibac = zones$zibac[i],
      n_sites = sum(zs$active %in% TRUE), emissions_t = gap$observed_t, year = gap$year,
      change_2019_pct = change, trajectory = traj$label,
      own_target = identical(traj$name, zones$trajectory[i]), gap_pct = gap$gap_pct,
      gap_label = gap$label, stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, rows)
  if (is.null(out)) {
    return(data.frame(zone_id = character(), zone_name = character(), zibac = logical(),
                      n_sites = integer(), emissions_t = numeric(), year = integer(),
                      change_2019_pct = numeric(), trajectory = character(),
                      own_target = logical(), gap_pct = numeric(), gap_label = character()))
  }
  out[order(-out$emissions_t, na.last = TRUE), , drop = FALSE]
}
