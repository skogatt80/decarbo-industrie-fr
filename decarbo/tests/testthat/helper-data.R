# Synthetic data for the tests (never internal data).

refs_dir <- function() referentials_dir(find_root(testthat::test_path()))

make_base_sites <- function() {
  data.frame(
    site_id = c("a", "b", "c", "d", "e"),
    name = c("Aciérie", "Verrerie", "Sucrerie", "Chaufferie fermée", "Cimenterie"),
    company = c("ACIER SA", "VERRE SA", "SUCRE SA", "CHAUF SA", "CIMENT SA"),
    siret = c("56209442500468", "11111111100011", "22222222200022", "33333333300033",
              "44444444400044"),
    commune = c("DUNKERQUE", "ARQUES", "PARIS", "GRANDE-SYNTHE", "LUMBRES"),
    insee_code = c("59183", "62040", "75056", "59271", "62534"),
    department = c("59", "62", "75", "59", "62"),
    region_code = c("32", "32", "11", "32", "32"),
    lon = c(2.30, 2.29, 2.35, 2.27, 2.12), lat = c(51.03, 50.73, 48.85, 51.01, 50.71),
    perimeter = c("TOP 50 national", "Industriel soumis à l'ETS", "TOP régional", "Hors ETS",
                  "TOP 50 national"),
    filiere = c("Acier et fonte", "Verre", "Agroalimentaire", "Autre", "Ciment"),
    carbon_leakage = c(TRUE, TRUE, NA, FALSE, TRUE),
    is_ets = c(TRUE, TRUE, TRUE, FALSE, TRUE),
    active = c(TRUE, TRUE, TRUE, FALSE, TRUE),
    ref_year = 2025L,
    ref_emissions_t = c(60, 40, 15, NA, 30),
    ges_2015 = c(100, 50, 20, 10, NA),
    ges_2019 = c(90, 45, NA, 10, 35),
    ges_2025 = c(60, 40, 15, NA, 30),
    contract = c("https://x/c1.pdf", NA, NA, NA, "https://x/c2.pdf"),
    objective_scope = c("site de Dunkerque", NA, NA, NA, "site de Lumbres"),
    base_year = c(2015L, NA, NA, NA, NA),
    target_2030_central_pct = c(-50, NA, NA, NA, -61),
    target_2030_ambitious_pct = c(-55, NA, NA, NA, -61),
    n_aids = c(2L, NA, 1L, NA, NA),
    aid_eur = c(1e6, NA, 2e5, NA, NA),
    aid_decarb_eur = c(1e6, NA, 0, NA, NA),
    if_grant_meur = c(NA, NA, NA, NA, 153.4),
    if_projects = c(NA, NA, NA, NA, "K6"),
    stringsAsFactors = FALSE
  )
}

make_sites <- function() prepare_sites(make_base_sites())

# Internal-like Excel sheets, as read with col_types = "text".
raw_sites <- function() {
  data.frame(
    "N°" = 1:5,
    "Périmètre" = c("TOP 50", "TOP 40 régional", "ETS", "Hors ETS", "Autre chose"),
    "SIRET" = c("56209442500468", "11111111100011", "5555555550005", NA, "1"),
    "Id site" = c("acier", "verre", "inconnu", "hors", "x"),
    "Nom du site" = c("Aciérie", NA, "Usine inconnue", "Site hors ETS", "X"),
    "Entreprise" = c("ACIER SA", "VERRE SA", "INC SA", "HORS SA", "X SA"),
    "Filière" = c("Acier et fonte", "Verre", "Chimie", "Agroalimentaire", "Autre"),
    "Account close" = c("Open", NA, "44083", "Open", NA),
    "PNC" = c("Oui", "Non", NA, "Non", NA),
    "Fuite de carbone" = c("Oui", "Oui", "Non", NA, NA),
    "Situation du site" = c("En activité", NA, NA, NA, NA),
    "Effectif" = c("2 500", "800", NA, NA, NA),
    "GES 2015" = c("100", "-1", "0", NA, "5"),
    "GES 2019" = c("90", "", "30", "12", "5"),
    check.names = FALSE, stringsAsFactors = FALSE
  )
}

raw_projects <- function() {
  data.frame(
    "ID projet" = c("p1", "p2", "p3", "p4", "p5"),
    "Id site" = c("acier", "", "x", "", ""),
    "Nom du site" = c(NA, "Verrerie d'Arques", NA, NA, NA),
    "Entreprise" = c("ACIER SA", "VERRE SA", "?", "SUCRE SA", "CIMENT SA"),
    "SIRET" = c(NA, NA, NA, "22222222200022", NA),
    "Année MES prévue" = c("2028", "46753", "2020", "0", "2026"),
    "Année FiD" = c("2025", NA, NA, NA, NA),
    "Probabilité de mise en service (MES)/Statut du projet" =
      c("Certain", "Potentiel", "Abandonné", "Mis en service", "A risque"),
    "Emissions abattues (tCO2e/an)" = c("10 000", "2000", "5000", "500", "-100"),
    "CAPEX prévu (€)" = c("1000000", "4000000", "9", "100000", NA),
    "Aide FR - Nom" = c("DECARB IND", "BCIAT", NA, NA, NA),
    "Aide FR - Situation" = c("Lauréat", "Candidat", "Lauréat", NA, NA),
    "Aide FR - Montant" = c("400 000", "999999", "50", NA, NA),
    "Aide UE - Situation" = c("Lauréat", NA, NA, NA, NA),
    "Aide UE - Montant" = c("100000", NA, NA, NA, NA),
    "Aide autre - Statut" = c(NA, "Lauréat", NA, NA, NA),
    "Aide autre - Montant" = c(NA, NA, NA, NA, NA),
    "Procédé" = c("Électrification", "Biomasse", "CCS", "Électrification", NA),
    "Filière" = c("Acier", "Verre", "Chimie", "Agroalimentaire", "Ciment"),
    "Conso élec (MWh/an)" = c("50000", NA, "9", "100", NA),
    "Conso gaz nat (MWh/an)" = c("-40000", NA, NA, NA, NA),
    "Conso biomasse (MWh/an)" = c(NA, "3000", NA, NA, NA),
    "Conso eau (m3/an)" = c("-1000", "300", NA, "-50", NA),
    "Besoin raccordement" = c("Non", "RTE - renforcement", "#Invalid Numeric", NA, "Raccordement"),
    "Puissance élec (MW)" = c("10", "5", "320", NA, NA),
    "Contact DREETS" = c("jane.doe@example.org", NA, NA, NA, NA),
    "Auteur - Dernière mise à jour" = c("jane.doe", NA, NA, NA, NA),
    check.names = FALSE, stringsAsFactors = FALSE
  )
}
