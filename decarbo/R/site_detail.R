# Decarbonisation projects and emission series of each site, for the map popups
# and the site sheet of the app. Public sources: the ADEME aids attributed to a
# site and the Innovation Fund grants; internal projects (CAPEX, status,
# abatement) come from the private overlay only.

#' Sources of the projects, in display order
#' @export
PROJECT_SOURCES <- c("Interne", "Innovation Fund", "ADEME")

# Internal columns carried to the site sheet (never the personal ones).
INTERNAL_PROJECT_FIELDS <- c(
  "project_ref", "process", "description", "comment", "capex", "opex", "abatement_t",
  "probability", "fid_year", "commissioning_year", "aid_fr", "aid_eu", "aid_other",
  "aid_fr_name", "aid_eu_name", "aid_other_name", "aid_fr_status", "aid_eu_status",
  "aid_other_status", "aid_total", "is_laureate", "ademe_agreement", "electricity", "biomass",
  "natural_gas", "hydrogen", "srf", "biogas", "coke", "fuel_oil", "water_m3",
  "grid_connection", "electric_power_mw", "abatement_cost", "public_cost_20y", "last_update"
)

# Identifier usable in an HTML attribute and in a JavaScript string.
safe_id <- function(x) gsub("[^A-Za-z0-9_.-]", "_", as.character(x))

column_or_na <- function(d, col) if (is.null(d[[col]])) rep(NA, nrow(d)) else d[[col]]

iso_date <- function(x) {
  out <- suppressWarnings(as.character(as.Date(x)))
  out[is.na(out)] <- NA_character_
  out
}

ademe_projects <- function(tables) {
  links <- tables$site_aids
  aids <- tables$ademe_aids
  if (is.null(links) || is.null(aids)) return(NULL)
  links <- links[!is.na(links$site_id), c("aid_id", "site_id"), drop = FALSE]
  d <- merge(links, aids, by = "aid_id")
  if (nrow(d) == 0) return(NULL)
  study <- column_or_na(d, "is_study") %in% TRUE
  date <- iso_date(d$agreement_date)
  data.frame(
    project_id = safe_id(paste0("ademe-", d$aid_id)), site_id = d$site_id, source = "ADEME",
    title = d$purpose, lever = column_or_na(d, "lever"), scheme = column_or_na(d, "scheme"),
    date = date, year = as.integer(substr(date, 1, 4)), amount_eur = as.numeric(d$amount_eur),
    status = ifelse(study, "Étude aidée", "Aide accordée"), is_study = study,
    aid_family = column_or_na(d, "aid_family"), agreement_ref = column_or_na(d, "agreement_ref"),
    stringsAsFactors = FALSE
  )
}

# ADEME aids already described by an internal project of the same site (same
# ADEME agreement number): the internal project is kept, the aid row dropped.
drop_known_aids <- function(ademe, internal) {
  if (is.null(ademe) || is.null(internal) || is.null(internal$ademe_agreement)) return(ademe)
  known <- !is_blank(internal$ademe_agreement)
  keys <- paste(internal$site_id[known], normalize_text(internal$ademe_agreement[known]))
  dup <- !is_blank(ademe$agreement_ref) &
    paste(ademe$site_id, normalize_text(ademe$agreement_ref)) %in% keys
  ademe[!dup, , drop = FALSE]
}

innovation_projects <- function(tables) {
  p <- tables$innovation_fund_projects
  if (is.null(p)) return(NULL)
  p <- p[!is.na(p$site_id), , drop = FALSE]
  if (nrow(p) == 0) return(NULL)
  date <- iso_date(p$start_date)
  data.frame(
    project_id = safe_id(paste0("if-", p$acronym)), site_id = p$site_id,
    source = "Innovation Fund", title = ifelse(is_blank(p$title), p$acronym, p$title),
    lever = p$sector, scheme = p$topic, date = date, year = as.integer(substr(date, 1, 4)),
    amount_eur = as.numeric(p$grant_meur) * 1e6, status = "Lauréat Innovation Fund",
    is_study = FALSE, acronym = p$acronym, participants = column_or_na(p, "participants"),
    avoided_10y_t = as.numeric(p$expected_avoidance_t), stringsAsFactors = FALSE
  )
}

internal_projects <- function(projects) {
  if (is.null(projects)) return(NULL)
  p <- projects[!is.na(projects$site_id), , drop = FALSE]
  if (nrow(p) == 0) return(NULL)
  ref <- ifelse(is_blank(p$project_ref), seq_len(nrow(p)), p$project_ref)
  out <- data.frame(
    project_id = make.unique(safe_id(paste0("int-", ref)), sep = "-"), site_id = p$site_id,
    source = "Interne",
    title = ifelse(is_blank(p$process), "Procédé non renseigné", p$process),
    lever = p$process, scheme = column_or_na(p, "aid_fr_name"), date = NA_character_,
    year = p$commissioning_year, amount_eur = p$aid_total, status = as.character(p$status),
    is_study = FALSE, stringsAsFactors = FALSE
  )
  cbind(out, p[, intersect(INTERNAL_PROJECT_FIELDS, names(p)), drop = FALSE])
}

empty_projects <- function() {
  data.frame(project_id = character(), site_id = character(), source = character(),
             title = character(), lever = character(), scheme = character(),
             date = character(), year = integer(), amount_eur = numeric(),
             status = character(), is_study = logical(), stringsAsFactors = FALSE)
}

#' Decarbonisation projects of the sites, from every source
#'
#' One row per project: the ADEME aids attributed to a site (`site_aids`), the
#' Innovation Fund grants linked to a site and, when given, the internal
#' projects linked to a public site (an ADEME aid whose agreement number is
#' the one of an internal project of the site is left to that project). Common
#' columns: `project_id`, `site_id`,
#' `source` (see [PROJECT_SOURCES]), `title`, `lever`, `scheme`, `date`
#' (ISO text), `year` (agreement, start or commissioning year), `amount_eur`
#' (aid or grant; for internal projects the laureate aids), `status`,
#' `is_study`. Source-specific columns are NA elsewhere. Sorted by site, then
#' internal projects by status, Innovation Fund, then ADEME aids (studies last).
#' @param tables curated tables
#' @param private_projects result of [clean_private_projects()] (optional)
#' @return data.frame
#' @export
site_projects <- function(tables, private_projects = NULL) {
  internal <- internal_projects(private_projects)
  parts <- list(internal, innovation_projects(tables),
                drop_known_aids(ademe_projects(tables), internal))
  parts <- Filter(function(p) !is.null(p) && nrow(p) > 0, parts)
  if (length(parts) == 0) return(empty_projects())
  cols <- unique(unlist(lapply(parts, names)))
  parts <- lapply(parts, function(p) {
    for (col in setdiff(cols, names(p))) p[[col]] <- NA
    p[, cols, drop = FALSE]
  })
  out <- do.call(rbind, parts)
  status_rank <- match(out$status, names(PROJECT_STATUS_PROBABILITY)[c(2, 1, 3, 4, 5)])
  amount <- ifelse(is.na(out$amount_eur), 0, out$amount_eur)
  ord <- order(out$site_id, match(out$source, PROJECT_SOURCES), out$is_study %in% TRUE,
               status_rank, -amount, na.last = TRUE)
  out <- out[ord, , drop = FALSE]
  rownames(out) <- NULL
  out
}

#' Most advanced decarbonisation project of each site
#'
#' The best internal status (commissioned, certain, potential, at risk) when the
#' private overlay is loaded; otherwise "Aide publique" for a site with an ADEME
#' aid (feasibility studies left out) or an Innovation Fund grant; otherwise
#' "Aucun projet". Abandoned projects do not count.
#' @param site_ids public site ids
#' @param projects result of [site_projects()]
#' @return factor with the levels of [PROJECT_STAGE_COLORS]
#' @export
project_stage <- function(site_ids, projects) {
  levels <- names(PROJECT_STAGE_COLORS)
  out <- rep("Aucun projet", length(site_ids))
  if (!is.null(projects) && nrow(projects) > 0) {
    public <- projects$source %in% c("ADEME", "Innovation Fund") & !(projects$is_study %in% TRUE)
    out[site_ids %in% projects$site_id[public]] <- "Aide publique"
    internal <- projects[projects$source %in% "Interne" & projects$status %in% levels[1:4], ,
                         drop = FALSE]
    if (nrow(internal) > 0) {
      best <- tapply(match(internal$status, levels), internal$site_id, min)
      hit <- site_ids %in% names(best)
      out[hit] <- levels[best[site_ids[hit]]]
    }
  }
  factor(out, levels = levels)
}

#' Labels of the emission series of a site
#' @export
SITE_EMISSION_SOURCES <- c(eu_ets = "EU ETS, vérifié", irep_co2_total = "IREP, CO2 total",
                           irep_co2_fossil = "IREP, CO2 fossile",
                           irep_co2_biomass = "IREP, CO2 biomasse")

#' Yearly emission series of one site, by source
#'
#' Sums the installations of the site for each source and year; zero and
#' missing values are left out (never a real zero).
#' @param emissions table `emissions`
#' @param site_id public site id
#' @return data.frame(year, source, value_t), sorted by source and year
#' @export
site_emissions <- function(emissions, site_id) {
  empty <- data.frame(year = integer(), source = character(), value_t = numeric())
  if (is.null(emissions)) return(empty)
  sources <- names(SITE_EMISSION_SOURCES)
  e <- emissions[emissions$site_id %in% site_id & emissions$source %in% sources &
                   !is.na(emissions$value_t) & emissions$value_t > 0, , drop = FALSE]
  if (nrow(e) == 0) return(empty)
  agg <- stats::aggregate(value_t ~ year + source, data = e, FUN = sum)
  agg$year <- as.integer(agg$year)
  agg[order(match(agg$source, sources), agg$year), c("year", "source", "value_t")]
}
