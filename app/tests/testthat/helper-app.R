# Loads the package and the app modules, and builds synthetic data (never real
# data): curated Parquet tables and, for the private overlay, internal-like
# Excel files written to temporary folders.

app_dir <- normalizePath(testthat::test_path("..", ".."), winslash = "/")
repo_dir <- dirname(app_dir)
if (!"package:decarbo" %in% search()) {
  pkgload::load_all(file.path(repo_dir, "decarbo"), quiet = TRUE, export_all = FALSE)
}
library(shiny)
options(decarbo.root = repo_dir)
for (f in sort(list.files(file.path(app_dir, "R"), "\\.R$", full.names = TRUE))) {
  source(f, local = TRUE, encoding = "UTF-8")
}
register_app_fonts(file.path(app_dir, "www", "fonts"))

fixture_sites <- function() {
  data.frame(
    site_id = c("a", "b", "c", "d", "e", "f"),
    name = c("Aciérie", "Verrerie", "Sucrerie", "Chaufferie fermée", "Cimenterie", "Raffinerie"),
    company = c("ACIER SA", "VERRE SA", "SUCRE SA", "CHAUF SA", "CIMENT SA", "RAFF SA"),
    siret = c("56209442500468", "11111111100011", "22222222200022", "33333333300033",
              "44444444400044", "55555555500055"),
    commune = c("DUNKERQUE", "ARQUES", "PARIS", "GRANDE-SYNTHE", "LUMBRES", "MARTIGUES"),
    insee_code = c("59183", "62040", "75056", "59271", "62534", "13056"),
    department = c("59", "62", "75", "59", "62", "13"),
    region_code = c("32", "32", "11", "32", "32", "93"),
    lon = c(2.30, 2.29, 2.35, 2.27, 2.12, 5.05), lat = c(51.03, 50.73, 48.85, 51.01, 50.71, 43.40),
    perimeter = c("TOP 50 national", "Industriel soumis à l'ETS", "TOP régional", "Hors ETS",
                  "TOP 50 national", "Industriel soumis à l'ETS"),
    filiere = c("Acier et fonte", "Verre", "Agroalimentaire", "Autre", "Ciment", "Raffinage"),
    inventory_sector = c(rep("Industrie hors Energie", 5), "Energie"),
    carbon_leakage = c(TRUE, TRUE, NA, FALSE, TRUE, TRUE),
    is_ets = c(TRUE, TRUE, TRUE, FALSE, TRUE, TRUE),
    active = c(TRUE, TRUE, TRUE, FALSE, TRUE, TRUE),
    ref_year = 2025L,
    ref_emissions_t = c(60, 40, 15, NA, 30, 150),
    ges_2015 = c(100, 50, 20, 10, NA, 200),
    ges_2019 = c(90, 45, NA, 10, 35, 180),
    ges_2025 = c(60, 40, 15, NA, 30, 150),
    n_aids = c(1L, NA, 1L, NA, NA, NA),
    aid_eur = c(1e6, NA, 2e5, NA, NA, NA),
    aid_decarb_eur = c(1e6, NA, 0, NA, NA, NA),
    contract = c("https://x/c1.pdf", NA, NA, NA, "https://x/c2.pdf", NA),
    objective_scope = c("site de Dunkerque", NA, NA, NA, "site de Lumbres", NA),
    base_year = c(2015L, NA, NA, NA, 2019L, NA),
    target_2030_central_pct = c(-50, NA, NA, NA, -61, NA),
    target_2030_ambitious_pct = c(-55, NA, NA, NA, -61, NA),
    if_projects = c(NA, NA, NA, NA, "K6", NA),
    if_grant_meur = c(NA, NA, NA, NA, 153.4, NA)
  )
}

fixture_tables <- function() {
  s <- fixture_sites()
  years <- c(2015L, 2019L, 2025L)
  grid <- expand.grid(i = which(s$is_ets), year = years)
  emissions <- data.frame(
    site_id = s$site_id[grid$i], source = "eu_ets", source_id = paste0("FR", grid$i),
    year = grid$year, value_t = mapply(function(i, y) s[[paste0("ges_", y)]][i], grid$i, grid$year),
    status = "verified"
  )
  free <- c(50, 50, 40, 100)
  list(
    base_sites = s,
    emissions = emissions[!is.na(emissions$value_t), ],
    allocations = data.frame(site_id = c("a", "b", "e", "f"), installation_id = "1", year = 2025L,
                             allocation_t = free, allocation_reserve_t = 0,
                             allocation_transitional_t = 0, free_allocation_t = free),
    site_aids = data.frame(aid_id = c("x", "y", "z"),
                           siren = c("562094425", "222222222", "562094425"),
                           site_id = c("a", "c", NA),
                           method = c("siret", "siren_commune", "company")),
    ademe_aids = data.frame(
      aid_id = c("x", "y", "z"), agreement_date = c("2023-05-01", "2022-01-10", "2024-03-02"),
      beneficiary = c("ACIER SA", "SUCRE SA", "ACIER SA"),
      purpose = c("Électrification du four", "Étude", "Chaudière biomasse"),
      amount_eur = c(1e6, 2e5, 5e5),
      aid_family = c("Décarbonation de l'industrie", "Autre", "Chaleur biomasse"),
      lever = c("Électrification", NA, "Biomasse"),
      siren = c("562094425", "222222222", "562094425")
    ),
    site_identifiers = data.frame(site_id = s$site_id, scheme = "siret", value = s$siret,
                                  source = "irep", method = "declared"),
    innovation_fund_projects = data.frame(
      acronym = "K6", title = "Ciment bas carbone", topic = "LSC", sector = "Ciment",
      start_date = "2023-01-01", participants = "CIMENT SA", expected_avoidance_t = 8e6,
      grant_meur = 153.4, in_country_totals = TRUE, site_id = "e", note = NA, source = "CINEA"
    ),
    top50_objectives = data.frame(
      source = "https://x/c1.pdf", scope = "site de Dunkerque", emissions_perimeter = "scope 1",
      base_year = 2015L, target_2030_central_pct = -50, target_2030_ambitious_pct = -55,
      target_2050_central_pct = NA, target_2050_ambitious_pct = NA, levers = NA, note = NA
    ),
    journal = data.frame(source = c("eu_ets", "irep"), status = "ok", rows = c(10L, 20L),
                         detail = c("workbook 2025", "years 2015-2025"),
                         run_at = "2026-10-28T16:33:35+00:00")
  )
}

write_fixture <- function(dir) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  tables <- fixture_tables()
  for (name in names(tables)) {
    arrow::write_parquet(tables[[name]], file.path(dir, paste0(name, ".parquet")))
  }
  invisible(dir)
}

write_private_fixture <- function(dir) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  writexl::write_xlsx(data.frame(
    "Périmètre" = c("TOP 50", "TOP 40 régional"),
    "SIRET" = c("56209442500468", "11111111100011"),
    "Id site" = c("acier", "verre"), "Nom du site" = c("Aciérie", "Verrerie"),
    "PNC" = c("Oui", "Non"), "GES 2019" = c("90", "45"), "Bassin" = c("Dunkerque", NA),
    "SECTEN" = c("Métallurgie", "Minéraux non métalliques"), check.names = FALSE
  ), file.path(dir, "Base_sites.xlsx"))
  writexl::write_xlsx(data.frame(
    "ID projet" = c("p1", "p2", "p3"), "Id site" = c("acier", "verre", ""),
    "Entreprise" = c("ACIER SA", "VERRE SA", "X SA"),
    "Année MES prévue" = c("2028", "2027", "2030"),
    "Probabilité de mise en service (MES)/Statut du projet" =
      c("Certain", "Potentiel", "A risque"),
    "Emissions abattues (tCO2e/an)" = c("20", "10", "5"),
    "CAPEX prévu (€)" = c("1000000", "500000", NA),
    "Aide FR - Situation" = c("Lauréat", NA, NA), "Aide FR - Montant" = c("100000", NA, NA),
    "Puissance élec (MW)" = c("10", "2", NA), check.names = FALSE
  ), file.path(dir, "Base_projets.xlsx"))
  writexl::write_xlsx(data.frame("COP régionale" = "-0.44", "Année de référence COP" = "2019",
                                 check.names = FALSE), file.path(dir, "obj decarbo.xlsx"))
  invisible(dir)
}

# App data built from the fixtures (with the private overlay on demand).
fixture_data <- function(private = FALSE) {
  root <- tempfile("decarbo-app-")
  write_fixture(file.path(root, "curated"))
  if (private) write_private_fixture(file.path(root, "prive"))
  app_data(file.path(root, "curated"), private = private,
           private_folder = file.path(root, "prive"))
}

# Context returned by the territory selector, for a fixed territory; go_to()
# records the requested moves in `moves`.
ctx_for <- function(data, level = "france", code = NULL, snbc = "snbc2") {
  terr <- territory(level, code)
  moves <- new.env()
  moves$calls <- list()
  list(terr = reactive(terr),
       sites = reactive(data$sites[in_territory(data$sites, terr), , drop = FALSE]),
       snbc = reactive(snbc),
       go_to = function(level, code) moves$calls <- c(moves$calls, list(c(level, code))),
       moves = moves)
}

html_of <- function(rendered) paste(as.character(rendered$html), collapse = "")
