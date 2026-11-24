# Private overlay: internal Excel files in prive/ (gitignored, `zone: local`).
# Nothing here is ever written back to the Excel files (the original dashboard
# rewrote them, `ecrire_excel = TRUE`), and nothing leaves the local machine.
# Personal data of the project file (contacts, author of the last update) is
# not read.

# Header patterns (normalised headers), MOST SPECIFIC FIRST: a column is taken
# by the first pattern that matches it and is then out of the pool.
SITE_COLUMNS <- list(
  ets_activity_label = "libelle activite ets", nace_label = "libelle nace",
  nace_nodot = c("nace sans point", "code nace sans"), ape2_label = "libelle ape2",
  perimeter_raw = "perim", siret_raw = "siret", site_ref = c("id.*site", "^id$"),
  site_name = c("name.*site", "nom.*site", "libelle.*site"),
  company = c("entreprise", "raison", "denomination"), filiere = "filiere",
  basin = "bassin", zibac = "zibac", region = c("^region$", "region"),
  address = c("adresse.*princip", "^adresse$"), address_2 = c("adresse.*sec", "adresse 2"),
  postal_code = c("code postal", "^cp$", "postal"), commune = c("commune", "ville"),
  latitude = c("^lat", "latitude"), longitude = c("^lon", "^lng", "longitude"),
  account_close = c("account.*close", "cloture", "fermeture"),
  coord_check = c("verif.*coord", "controle.*coord", "coord.*verif"),
  ets_activity = "activite ets", nace = "code nace", ape2 = c("^ape2$", "ape2"),
  secten = "secten", citepa = "citepa", pnc = c("neutralite climatique", "pnc"),
  carbon_leakage = c("fuite", "carbon leakage"),
  decarbonisation_total = c("total projet", "projet de decarbon"),
  site_situation = "situation", headcount = c("effectif", "salari", "^emploi", "nb.*emploi")
)

PROJECT_COLUMNS <- list(
  project_ref = "id projet", description = "description", process = "procede",
  site_ref = c("id.*site", "^id$"), perimeter_raw = "perim",
  company = c("entreprise", "raison", "denomination"),
  postal_code = c("code postal", "^cp$", "postal"), region = c("^region$", "region"),
  filiere = "filiere", siret_raw = "siret",
  site_name = c("nom du site", "nom.*site", "libelle.*site"),
  # the "... date" columns are authoritative and must be taken before the older ones
  commissioning_year = c("annee mes prevue date", "annee mes prevue", "mes prevue"),
  fid_year = c("annee fid date", "annee fid", "^fid$"),
  status = c("probabilite.*mes", "statut du projet"), comment = "commentaire",
  # taken before `last_update` (its header also contains "derniere mise a jour")
  author = c("auteur.*mise.*jour", "auteur.*maj"),
  last_update = c("derniere.*mise.*jour", "derniere.*maj"),
  abatement = c("emissions abattues", "emission.*abattue"),
  capex = c("^capex", "capex prevu"), opex = c("^opex", "opex prevu"),
  capacity_impact = "impact.*capacite",
  aid_fr_name = "aid fr.*nom|aide fr.*nom", aid_fr_status = "aide fr.*situation",
  aid_fr_amount = "aide fr.*montant", aid_eu_name = "aide ue.*nom",
  aid_eu_status = "aide ue.*situation", aid_eu_amount = "aide ue.*montant",
  aid_other_name = "aide autre.*nom",
  aid_other_status = c("aide autre.*statut", "aide autre.*situation"),
  aid_other_amount = "aide autre.*montant", ademe_agreement = "convention ademe",
  electricity = "conso elec", biomass = "conso biomasse", srf = "conso csr",
  hydrogen = "conso h2", biogas = "conso biogaz", natural_gas = "conso gaz nat",
  coke = "conso coke", fuel_oil = "conso fioul", water = "conso eau",
  grid_connection = "besoin raccordement", electric_power = "puissance elec",
  contact_dreets = "contact dreets", contact_sector = "contact sectoriel",
  contact_techno = "contact techno"
)

# Regional COP parameters of the internal objectives file (first row only; the
# per-site objectives of that file are not read, the public contracts are).
COP_COLUMNS <- list(
  cop_base_year = "annee de reference cop", cop_target_year = c("annee obj.*cop", "annee cible"),
  cop_pct = "cop regionale"
)

# Columns never kept (personal data).
PERSONAL_COLUMNS <- c("author", "contact_dreets", "contact_sector", "contact_techno")

#' Standardise the columns of an internal Excel sheet
#' @param raw data.frame read as text
#' @param spec named list of header patterns (like `SITE_COLUMNS`)
#' @param year_prefix if not NULL, also take one column per year whose header
#'   contains this word and the year (e.g. "ges 2019")
#' @return data.frame with one column per spec entry (NA when not found);
#'   attribute `missing` lists the entries not found
#' @export
detect_columns <- function(raw, spec, year_prefix = NULL) {
  headers <- normalize_text(names(raw))
  pool <- seq_along(headers)
  take <- function(patterns) {
    for (p in patterns) {
      hit <- pool[grepl(p, headers[pool])]
      if (length(hit)) {
        pool <<- setdiff(pool, hit[1])
        return(hit[1])
      }
    }
    NA_integer_
  }
  idx <- vapply(spec, take, integer(1))
  out <- as.data.frame(lapply(idx, function(i) {
    if (is.na(i)) rep(NA_character_, nrow(raw)) else as.character(raw[[i]])
  }), stringsAsFactors = FALSE)
  if (!is.null(year_prefix)) {
    for (y in 1990:2100) {
      hit <- pool[grepl(year_prefix, headers[pool]) & grepl(as.character(y), headers[pool])]
      if (length(hit)) {
        out[[paste0("ges_", y)]] <- as.character(raw[[hit[1]]])
        pool <- setdiff(pool, hit[1])
      }
    }
  }
  attr(out, "missing") <- names(idx)[is.na(idx)]
  out
}

# Year of an Excel cell read as text: a bare year (2028) or a date serial number
# (46753 = 2028-01-01). 0 or out of [1990, 2100] -> NA.
flexible_year <- function(x) {
  v <- suppressWarnings(as.numeric(x))
  v[!is.na(v) & v <= 0] <- NA
  out <- rep(NA_integer_, length(v))
  bare <- !is.na(v) & v >= 1900 & v <= 2100
  out[bare] <- as.integer(v[bare])
  serial <- !is.na(v) & v > 20000
  out[serial] <- as.integer(format(as.Date(v[serial], origin = "1899-12-30"), "%Y"))
  out[!is.na(out) & (out < 1990 | out > 2100)] <- NA
  out
}

# Date of an Excel cell read as text: ISO string or serial number.
flexible_date <- function(x) {
  x <- as.character(x)
  out <- as.Date(rep(NA, length(x)))
  iso <- !is.na(x) & grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}", x)
  out[iso] <- as.Date(substr(x[iso], 1, 10))
  v <- suppressWarnings(as.numeric(x))
  serial <- !iso & !is.na(v) & v > 20000
  out[serial] <- as.Date(v[serial], origin = "1899-12-30")
  out
}

#' Perimeter label of the internal file
#'
#' Rules applied in cascade, the last one wins: "Hors ETS" contains "ets" and
#' must come after the ETS rule.
#' @param x raw labels
#' @return character vector, NA when not recognised
#' @export
internal_perimeter <- function(x) {
  cl <- deaccent(x)
  out <- rep(NA_character_, length(cl))
  out[grepl("top.*50", cl)] <- "TOP 50 national"
  out[grepl("top.*40", cl)] <- "TOP 40 régional"
  out[grepl("ets", cl)] <- "Industriel soumis à l'ETS"
  out[grepl("hors[^a-z]*ets|non[^a-z]*ets", cl)] <- "Hors ETS"
  out
}

#' Clean the internal site table
#'
#' Emissions -1, 0 or blank become NA (never a real zero) and missing years
#' stay missing. Rows whose perimeter is not recognised are dropped with a
#' warning.
#' @param raw result of [detect_columns()] with `SITE_COLUMNS` and `ges` years
#' @return data.frame
#' @export
clean_private_sites <- function(raw) {
  closed <- flexible_date(raw$account_close)
  status <- deaccent(trimws(as.character(raw$account_close)))
  s <- data.frame(
    site_ref = raw$site_ref,
    name = ifelse(is_blank(raw$site_name), raw$company, raw$site_name),
    company = raw$company, siret = normalize_siret(raw$siret_raw),
    perimeter = internal_perimeter(raw$perimeter_raw), filiere = raw$filiere,
    basin = raw$basin, zibac = raw$zibac, commune = raw$commune,
    ets_activity = raw$ets_activity, nace = raw$nace, secten = raw$secten, citepa = raw$citepa,
    pnc = as_flag(raw$pnc), carbon_leakage = as_flag(raw$carbon_leakage),
    site_situation = raw$site_situation, headcount = as_number(raw$headcount),
    closed_date = closed,
    is_open = (status %in% "open" | is_blank(raw$account_close)) & is.na(closed),
    stringsAsFactors = FALSE
  )
  for (col in grep("^ges_[0-9]{4}$", names(raw), value = TRUE)) {
    v <- as_number(raw[[col]])
    v[!is.na(v) & v <= 0] <- NA  # -1 and 0 mean "not available"
    s[[col]] <- v
  }
  unknown <- is.na(s$perimeter) & !is_blank(raw$perimeter_raw)
  if (any(unknown)) {
    warning(sum(unknown), " internal site(s) with an unknown perimeter dropped: ",
            paste(unique(raw$perimeter_raw[unknown]), collapse = " | "), call. = FALSE)
  }
  s[!is.na(s$perimeter), , drop = FALSE]
}

# An aid counts only when its status says "lauréat".
is_laureate_status <- function(x) grepl("laureat", deaccent(as.character(x)))

# Public site id of each SIRET (site SIRET first, then every known SIRET).
siret_to_site <- function(sites, identifiers = NULL) {
  pairs <- data.frame(siret = sites$siret, site_id = sites$site_id)
  if (!is.null(identifiers)) {
    ids <- identifiers[identifiers$scheme == "siret", c("value", "site_id")]
    names(ids) <- c("siret", "site_id")
    pairs <- rbind(pairs, ids)
  }
  pairs <- pairs[!is.na(pairs$siret) & !duplicated(pairs$siret), ]
  stats::setNames(pairs$site_id, pairs$siret)
}

#' Add the internal attributes to the public sites (match on SIRET)
#' @param sites prepared public sites
#' @param private_sites result of [clean_private_sites()]
#' @param identifiers table `site_identifiers` (all known SIRETs of each site)
#' @return sites with `private_perimeter`, `private_filiere`, `pnc`,
#'   `site_situation`, `headcount`, `private_basin`, `private_secten`,
#'   `private_citepa`; attribute `unmatched` =
#'   internal rows without a public site
#' @export
attach_private <- function(sites, private_sites, identifiers = NULL) {
  lookup <- siret_to_site(sites, identifiers)
  private_sites$site_id <- unname(lookup[private_sites$siret])
  matched <- private_sites[!is.na(private_sites$site_id) &
                             !duplicated(private_sites$site_id), , drop = FALSE]
  cols <- c(private_perimeter = "perimeter", private_filiere = "filiere", pnc = "pnc",
            site_situation = "site_situation", headcount = "headcount",
            private_basin = "basin", private_secten = "secten", private_citepa = "citepa")
  row <- match(sites$site_id, matched$site_id)
  for (new in names(cols)) sites[[new]] <- matched[[cols[[new]]]][row]
  attr(sites, "unmatched") <- private_sites[is.na(private_sites$site_id), , drop = FALSE]
  sites
}

#' Clean the internal project table and link it to the public sites
#'
#' Link, in order: internal site reference, then internal site name, then the
#' SIRET of the project; the internal site is then mapped to the public site by
#' its SIRET. Unlinked projects are kept (`site_found = FALSE`). Aids count only
#' when their status says "lauréat".
#' @param raw result of [detect_columns()] with `PROJECT_COLUMNS`
#' @param private_sites result of [clean_private_sites()]
#' @param sites prepared public sites
#' @param identifiers table `site_identifiers`
#' @return data.frame, one row per project
#' @export
clean_private_projects <- function(raw, private_sites, sites, identifiers = NULL) {
  raw <- raw[, setdiff(names(raw), PERSONAL_COLUMNS), drop = FALSE]
  laureate_amount <- function(amount, status) {
    ifelse(!is.na(amount) & is_laureate_status(status), amount, 0)
  }
  p <- data.frame(
    project_ref = raw$project_ref, site_ref = raw$site_ref, site_name = raw$site_name,
    company = raw$company, process = raw$process, filiere = raw$filiere,
    description = raw$description, comment = raw$comment,
    commissioning_year = flexible_year(raw$commissioning_year),
    fid_year = flexible_year(raw$fid_year),
    status = factor(trimws(raw$status), levels = names(PROJECT_STATUS_PROBABILITY)),
    capex = as_number(raw$capex), opex = as_number(raw$opex),
    abatement_t = as_number(raw$abatement),
    aid_fr = as_number(raw$aid_fr_amount), aid_eu = as_number(raw$aid_eu_amount),
    aid_other = as_number(raw$aid_other_amount),
    aid_fr_name = raw$aid_fr_name, aid_eu_name = raw$aid_eu_name,
    aid_other_name = raw$aid_other_name, aid_fr_status = raw$aid_fr_status,
    aid_eu_status = raw$aid_eu_status, aid_other_status = raw$aid_other_status,
    ademe_agreement = raw$ademe_agreement,
    electricity = as_number(raw$electricity), biomass = as_number(raw$biomass),
    natural_gas = as_number(raw$natural_gas), hydrogen = as_number(raw$hydrogen),
    srf = as_number(raw$srf), biogas = as_number(raw$biogas), coke = as_number(raw$coke),
    fuel_oil = as_number(raw$fuel_oil),
    water_m3 = as_number(raw$water), electric_power_mw = as_number(raw$electric_power),
    last_update = flexible_date(raw$last_update),
    stringsAsFactors = FALSE
  )
  # identifier of the project in the app (site sheet), unique and stable
  ref <- ifelse(is_blank(p$project_ref), seq_len(nrow(p)), p$project_ref)
  p$project_id <- make.unique(safe_id(paste0("int-", ref)), sep = "-")
  p$probability <- unname(PROJECT_STATUS_PROBABILITY[as.character(p$status)])
  p$is_laureate <- is_laureate_status(raw$aid_fr_status) |
    is_laureate_status(raw$aid_eu_status) | is_laureate_status(raw$aid_other_status)
  p$aid_total <- laureate_amount(p$aid_fr, raw$aid_fr_status) +
    laureate_amount(p$aid_eu, raw$aid_eu_status) +
    laureate_amount(p$aid_other, raw$aid_other_status)
  valid <- !is.na(p$abatement_t) & p$abatement_t > 0
  p$abatement_cost <- ifelse(valid & !is.na(p$capex), p$capex / p$abatement_t, NA_real_)
  p$public_cost_per_t <- ifelse(valid & p$aid_total > 0, p$aid_total / p$abatement_t, NA_real_)
  p$public_cost_20y <- ifelse(valid & p$aid_total > 0,
                              p$aid_total / (p$abatement_t * AAP_DURATION_YEARS), NA_real_)
  grid <- deaccent(trimws(as.character(raw$grid_connection)))
  p$grid_connection <- ifelse(grid %in% "non", FALSE,
                              ifelse(!is_blank(grid) & !grepl("^#invalid", grid), TRUE, NA))

  # internal site row: reference, then name, then SIRET
  row <- match(normalize_text(p$site_ref), normalize_text(private_sites$site_ref))
  row[is_blank(p$site_ref)] <- NA
  by_name <- match(normalize_text(p$site_name), normalize_text(private_sites$name))
  row[is.na(row) & !is_blank(p$site_name)] <- by_name[is.na(row) & !is_blank(p$site_name)]
  siret <- normalize_siret(raw$siret_raw)
  by_siret <- match(siret, private_sites$siret)
  row[is.na(row) & !is.na(siret)] <- by_siret[is.na(row) & !is.na(siret)]
  lookup <- siret_to_site(sites, identifiers)
  site_siret <- ifelse(is.na(row), siret, private_sites$siret[row])
  p$site_id <- unname(lookup[site_siret])
  p$site_found <- !is.na(p$site_id)
  p
}

#' Regional COP target of the internal objectives file
#'
#' The reduction (a fraction such as -0.44, or a percentage) is read on the
#' first filled row, with its base year (2019 by default) and target year (2030
#' by default, also when the year read is not plausible: the original file says
#' "20230").
#' @param raw result of [detect_columns()] with `COP_COLUMNS`
#' @param region_code region the target applies to
#' @return a trajectory (`cop_region`, `private = TRUE`), NULL without reduction
#' @export
cop_trajectory <- function(raw, region_code = NA_character_) {
  first <- function(x, default) {
    x <- x[!is.na(x) & x >= 1990 & x <= 2100]
    if (length(x)) x[1] else default
  }
  pct <- as_number(sub("%", "", raw$cop_pct, fixed = TRUE))
  pct <- pct[!is.na(pct)][1]
  if (is.na(pct)) return(NULL)
  if (abs(pct) <= 1) pct <- 100 * pct
  base <- first(as.integer(as_number(raw$cop_base_year)), 2019L)
  target <- first(as.integer(as_number(raw$cop_target_year)), 2030L)
  if (target <= base) target <- 2030L
  list(name = "cop_region", label = "COP régionale industrie (interne)", base_year = base,
       provisional = FALSE, source = "Fichier d'objectifs interne (prive/)", private = TRUE,
       region_code = region_code,
       points = data.frame(year = c(base, target), pct = c(100, 100 + pct)))
}

#' Read the private overlay
#'
#' Looks in `dir` for the internal site file (name containing `_site`) and the
#' project file (`_projet`), and for `trajectoires.csv` (internal targets, same
#' columns as `referentiels/trajectories.csv`). From the objectives file (name
#' starting with `obj`), only the regional COP target is read
#' ([cop_trajectory()]): the site objectives come from the public contracts
#' (`top50_objectives`).
#' Returns NULL when the folder or the site file is missing: the app then runs
#' on public data only.
#' @param sites prepared public sites
#' @param identifiers table `site_identifiers`
#' @param dir private folder
#' @return NULL or list(sites, projects, unmatched_sites, trajectories)
#' @export
read_private <- function(sites, identifiers = NULL, dir = private_dir()) {
  if (!dir.exists(dir)) return(NULL)
  files <- list.files(dir, pattern = "\\.xlsx$", full.names = TRUE)
  files <- files[!grepl("^~\\$", basename(files))]
  pick <- function(pattern) {
    hit <- files[grepl(pattern, tolower(basename(files)))]
    if (length(hit)) hit[1] else NULL
  }
  read_sheet <- function(path) {
    as.data.frame(readxl::read_excel(path, sheet = 1, col_types = "text"), check.names = FALSE)
  }
  site_file <- pick("_site")
  if (is.null(site_file)) return(NULL)
  private_sites <- clean_private_sites(
    detect_columns(read_sheet(site_file), SITE_COLUMNS, year_prefix = "ges")
  )
  enriched <- attach_private(sites, private_sites, identifiers)
  project_file <- pick("_projet")
  projects <- NULL
  if (!is.null(project_file)) {
    projects <- clean_private_projects(detect_columns(read_sheet(project_file), PROJECT_COLUMNS),
                                       private_sites, sites, identifiers)
  }
  trajectory_file <- file.path(dir, "trajectoires.csv")
  trajectories <- if (file.exists(trajectory_file)) load_trajectories(file = trajectory_file)
  objectives_file <- pick("^obj")
  if (!is.null(objectives_file)) {
    # the COP applies to the region of the internal sites
    regions <- table(enriched$region_code[!is.na(enriched$private_perimeter)])
    region <- if (length(regions)) names(regions)[which.max(regions)] else NA_character_
    cop <- cop_trajectory(detect_columns(read_sheet(objectives_file), COP_COLUMNS), region)
    if (!is.null(cop)) trajectories$cop_region <- cop
  }
  list(sites = enriched, projects = projects, unmatched_sites = attr(enriched, "unmatched"),
       trajectories = trajectories)
}
