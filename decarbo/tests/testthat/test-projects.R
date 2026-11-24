# Business rules of DECISIONS-METIER.md, on synthetic projects.

private_sites_fixture <- function() {
  data.frame(site_ref = c("acier", "verre"), name = c("Aciérie", "Verrerie d'Arques"),
             siret = c("56209442500468", "11111111100011"), stringsAsFactors = FALSE)
}

clean_fixture <- function() {
  raw <- detect_columns(raw_projects(), PROJECT_COLUMNS)
  clean_private_projects(raw, private_sites_fixture(), make_sites())
}

test_that("project columns are detected, personal data is not kept", {
  raw <- detect_columns(raw_projects(), PROJECT_COLUMNS)
  expect_equal(raw$status[1], "Certain")
  expect_equal(raw$commissioning_year[2], "46753")
  expect_true(all(c("author", "contact_dreets") %in% names(raw)))
  p <- clean_fixture()
  expect_false(any(c("author", "contact_dreets", "contact_sector") %in% names(p)))
  expect_false(any(grepl("jane", unlist(lapply(p, as.character)), fixed = TRUE)))
})

test_that("years, status and grid connection", {
  p <- clean_fixture()
  expect_equal(p$commissioning_year, c(2028L, 2028L, 2020L, NA, 2026L))  # serial 46753 = 2028
  expect_equal(p$probability, c(1, 0.5, 0, 1, 0.25))
  expect_equal(p$grid_connection, c(FALSE, TRUE, NA, NA, TRUE))
})

test_that("only laureate aids are counted, and the 20-year ratio", {
  p <- clean_fixture()
  expect_equal(p$is_laureate, c(TRUE, TRUE, TRUE, FALSE, FALSE))
  expect_equal(p$aid_total, c(5e5, 0, 50, 0, 0))  # the candidate BCIAT aid is not counted
  expect_equal(p$public_cost_20y[1], 5e5 / (10000 * 20))
  expect_equal(p$abatement_cost[1], 100)
  expect_true(is.na(p$public_cost_20y[5]))  # negative abatement: no ratio
})

test_that("projects are linked to public sites by reference, name, then SIRET", {
  p <- clean_fixture()
  expect_equal(p$site_id, c("a", "b", NA, "c", NA))
  expect_equal(p$site_found, c(TRUE, TRUE, FALSE, TRUE, FALSE))
})

test_that("project indicators follow the business rules", {
  k <- project_indicators(clean_fixture())
  # abandoned project (p3, 320 MW) left out of the aggregates
  expect_equal(k$electric_power_mw, 15)
  expect_equal(k$abatement_high_t, 12500)
  expect_equal(k$abatement_low_t, 10500)  # Certain + Mis en service
  weighted <- 10000 * 1 + 2000 * 0.5 + 500 * 1 + -100 * 0.25
  expect_equal(k$abatement_weighted_t, weighted)
  # sum / sum, never the mean of per-project ratios
  expect_equal(k$private_cost_per_t, (1e6 + 4e6 + 1e5) / weighted)
  # engaged = commissioned or certain, or laureate (p2 is "Potentiel" but laureate)
  expect_equal(k$groups$engaged$n, 3)
  expect_equal(k$groups$to_confirm$n, 1)
  expect_equal(k$groups$to_confirm$aid, 0)
  # water is a change: savings and extra use apart
  expect_equal(k$water_savings_m3, 1050)
  expect_equal(k$water_extra_m3, 300)
  # laureates: ADEME ratio over 20 years on gross abatement
  expect_equal(k$n_laureates, 2)
  expect_equal(k$public_cost_laureates_20y, 5e5 / ((10000 + 2000) * 20))
  expect_equal(k$n_commissioned, 0)  # "Mis en service" without a year
  expect_equal(k$n_above_aap_minimum, 2)
  expect_equal(project_indicators(NULL)$n_projects, 0L)
})

test_that("ADEME thresholds", {
  expect_equal(aap_position(25)$level, "median")
  expect_equal(aap_position(30)$level, "median")
  expect_equal(aap_position(50)$level, "eligible")
  expect_equal(aap_position(81)$level, "above")
  expect_null(aap_position(NA))
})

test_that("cumulated abatement and remaining gap to the target", {
  p <- clean_fixture()
  act <- active_projects(p)
  expect_equal(act$project_ref, c("p1", "p2"))
  expect_equal(cumulated_abatement(act, c(2027, 2028)), c(0, 12000))
  expect_equal(cumulated_abatement(act, 2030, weighted = TRUE), 11000)
  s <- make_sites()
  traj <- load_trajectories(refs_dir())
  g <- roadmap_gap(s, p, traj$snbc2, target_year = 2030)
  expect_equal(g$target_t, 170 * 0.65)
  expect_equal(g$level_t, max(145 - 11000, 0))
  expect_true(is.na(roadmap_gap(s, NULL, traj$snbc2)$level_t))
})

test_that("projects commissioned before the latest observed year are not counted twice", {
  act <- active_projects(clean_fixture())
  expect_equal(cumulated_abatement(act, 2030, after = 2028), 0)
  expect_equal(cumulated_abatement(act, 2030, after = 2027), 12000)
  s <- make_sites()
  s$ges_2025 <- s$ges_2025 * 1000  # 145 kt in 2025
  pr <- project_projection(s, clean_fixture())
  expect_equal(pr$year, 2025:2030)
  expect_equal(attr(pr, "n_projects"), 2)  # p1 and p2, commissioned in 2028
  expect_equal(attr(pr, "n_fid"), 1)
  at_2028 <- pr[pr$year == 2028, ]
  expect_equal(c(at_2028$certain_t, at_2028$weighted_t, at_2028$all_t),
               c(145000 - 10000, 145000 - 11000, 145000 - 12000))
  expect_equal(pr$weighted_t[pr$year == 2027], 145000)
  early <- clean_fixture()
  early$commissioning_year[1] <- 2020  # already in the observed emissions
  expect_equal(attr(project_projection(s, early), "n_projects"), 1)
  expect_null(project_projection(s, NULL))
  expect_null(project_projection(s, clean_fixture(), until = 2025))
})
