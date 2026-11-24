test_that("series and coverage use active sites only", {
  s <- make_sites()
  d <- emission_series(s)
  expect_equal(d$year, c(2015L, 2019L, 2025L))
  expect_equal(d$emissions_t, c(170, 170, 145))  # the closed site (d) is left out
  expect_equal(d$n_sites, c(3, 3, 4))
  cov <- coverage(s)
  expect_equal(cov$n_reporting, c(3L, 3L, 4L))
  expect_equal(cov$share, c(0.75, 0.75, 1))
})

test_that("gap to target is rebased only when the official base year is missing", {
  s <- make_sites()
  traj <- load_trajectories(refs_dir())
  top50 <- s$perimeter == "TOP 50 national"
  # plan 50 sites: base 2019 observed (90 + 35), 2025 target = 125 * pct(2025) / 100
  g <- gap_to_target(s, traj$plan50, top50)
  expect_false(g$rebased)
  expect_equal(g$base_year, 2019L)
  expect_equal(g$target_t, 125 * target_pct(traj$plan50, 2025) / 100)
  expect_equal(g$gap_pct, 100 * (90 / g$target_t - 1))
  # Fit for 55: base 2005 not observed -> rebased on 2015, and said so
  e <- gap_to_target(s, traj$ets, s$perimeter == "Industriel soumis à l'ETS")
  expect_true(e$rebased)
  expect_equal(e$base_year, 2015L)
  expect_match(e$label, "année de référence 2005 non observée")
  expect_equal(e$target_t, 50 * target_pct(traj$ets, 2025) / target_pct(traj$ets, 2015))
  expect_equal(gap_to_target(s, traj$ets, FALSE)$label, "pas de données")
})

test_that("trajectory against target", {
  s <- make_sites()
  traj <- load_trajectories(refs_dir())
  d <- trajectory_vs_target(s, traj$snbc2, until = 2030)
  expect_equal(range(d$year), c(2015, 2030))
  expect_equal(d$target_t[d$year == 2030], 170 * 0.65)
  expect_true(is.na(d$observed_t[d$year == 2020]))
  p50 <- trajectory_vs_target(s, traj$plan50, until = 2030)
  expect_true(all(is.na(p50$target_t[p50$year < 2019])))  # no target before the base year
  expect_equal(p50$target_t[p50$year == 2019], 170)
  expect_equal(gap_color(-5), "#2e9e5b")
  expect_equal(gap_color(5), "#e9883e")
  expect_equal(gap_color(50), "#b5471f")
})

test_that("contract progress needs a stated base year", {
  p <- contract_progress(make_sites())
  c1 <- p[p$contract == "https://x/c1.pdf", ]
  expect_equal(c1$change_pct, -40)
  expect_equal(c1$expected_pct, -50 * 10 / 15)
  expect_equal(c1$status, "en avance")
  c2 <- p[p$contract == "https://x/c2.pdf", ]
  expect_equal(c2$status, "année de base non précisée")
  expect_true(is.na(c2$change_pct))
})

test_that("carbon exposure", {
  emissions <- data.frame(
    site_id = c("a", "a", "b", "b"), source = "eu_ets", year = c(2025L, 2025L, 2025L, 2024L),
    value_t = c(70, 30, 50, 99), status = "verified"
  )
  allocations <- data.frame(site_id = c("a", "b"), year = 2025L, free_allocation_t = c(80, 60))
  x <- carbon_exposure(emissions, allocations, eua_price_eur = 70)
  expect_equal(x$site_id, c("a", "b"))
  expect_equal(x$shortfall_t, c(20, -10))
  expect_equal(x$cost_eur, c(1400, 0))
  expect_true(all(is.na(carbon_exposure(emissions, allocations)$cost_eur)))
})

test_that("summary of a territory", {
  s <- make_sites()
  traj <- load_trajectories(refs_dir())
  k <- summary_indicators(s, traj, territory("region", "32", dir = refs_dir()))
  expect_equal(k$n_sites, 4)
  expect_equal(k$n_active, 3)
  expect_equal(k$emissions_t, 130)
  expect_equal(k$emissions_top50_t, 90)
  expect_equal(k$aid_eur, 1e6)
  expect_equal(k$if_grant_meur, 153.4)
  expect_equal(k$n_carbon_leakage, 3)
})
