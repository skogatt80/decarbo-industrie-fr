# Internal project register: financing, energy, abatement cost, levers and
# site priorities, on synthetic projects.

prepared_fixture <- function() {
  private_sites <- data.frame(site_ref = c("acier", "verre"),
                              name = c("Aciérie", "Verrerie d'Arques"),
                              siret = c("56209442500468", "11111111100011"))
  raw <- detect_columns(raw_projects(), PROJECT_COLUMNS)
  p <- clean_private_projects(raw, private_sites, make_sites())
  prepare_projects(p, make_sites())
}

test_that("projects carry an id, their public site, filière and basin", {
  p <- prepared_fixture()
  expect_equal(p$project_id, paste0("int-p", 1:5))
  expect_equal(p$site, c("Aciérie", "Verrerie", "?", "Sucrerie", "CIMENT SA"))
  # public filière of the linked site, else the internal one
  expect_equal(p$filiere, c("Acier et fonte", "Verre", "Chimie", "Agroalimentaire", "Ciment"))
  expect_equal(unique(p$basin), "Bassin non renseigné")
  s <- make_sites()
  s$private_basin <- c("Dunkerque", NA, NA, NA, NA)
  expect_equal(prepare_projects(p, s)$basin[1:2], c("Dunkerque", "Bassin non renseigné"))
  expect_null(prepare_projects(NULL, s))
})

test_that("financing: awarded and requested aids apart, self-financing is the rest", {
  f <- project_financing(prepared_fixture())
  expect_equal(levels(f$group), c("Agroalimentaire", "Acier et fonte", "Verre"))
  acier <- f[f$group == "Acier et fonte", ]
  expect_equal(as.character(acier$part),
               c("Aide FR attribuée", "Aide UE attribuée", "Autofinancement"))
  expect_equal(acier$amount_eur, c(4e5, 1e5, 5e5))
  verre <- f[f$group == "Verre", ]  # candidate aid: requested, not awarded
  expect_equal(verre$amount_eur[verre$part == "Aides demandées, non attribuées"], 999999)
  # each group adds up to its CAPEX
  expect_equal(as.vector(tapply(f$amount_eur, f$group, sum)), c(1e5, 1e6, 4e6))
  expect_equal(nrow(project_financing(prepared_fixture(), "basin")), 4)
  g <- chart_project_financing(prepared_fixture())
  expect_no_error(ggplot2::ggplot_build(g))
  expect_null(chart_project_financing(prepared_fixture()[0, ]))
})

test_that("energy mix by carrier, abandoned projects left out", {
  e <- project_energy(prepared_fixture())
  expect_equal(nrow(e), 4)
  expect_equal(sum(e$mwh), 50000 - 40000 + 3000 + 100)  # 9 MWh of the abandoned p3 left out
  expect_equal(e$detail[e$carrier == "Biomasse et biogaz"], "Biomasse : 3 000 MWh/an")
  g <- chart_project_energy(prepared_fixture())
  expect_no_error(ggplot2::ggplot_build(g))
  expect_match(g$labels$caption, "consommation évitée")
  expect_null(chart_project_energy(prepared_fixture()[0, ]))
})

test_that("abatement cost: private and public, with the ADEME thresholds", {
  p <- prepared_fixture()
  private <- chart_abatement_cost(p, "private")
  expect_no_error(ggplot2::ggplot_build(private))
  expect_equal(nrow(private$data), 3)  # p5 has no CAPEX, p3 is abandoned
  public <- chart_abatement_cost(p, "public")
  expect_equal(nrow(public$data), 1)  # only p1 has an awarded aid
  expect_match(public$data$tooltip, "2,5 €/t sur 20 ans", fixed = TRUE)
  expect_true(any(vapply(public$layers, function(l) inherits(l$geom, "GeomAbline"),
                         logical(1))))
  expect_no_error(ggplot2::ggplot_build(public))
  expect_null(chart_abatement_cost(p[0, ], "public"))
})

test_that("levers and site priorities", {
  p <- prepared_fixture()
  g <- chart_project_levers(p)
  expect_no_error(ggplot2::ggplot_build(g))
  expect_equal(g$data$label[g$data$lever == "Biomasse"], "2 kt · 4,0 M€ · 1 projet")
  pr <- site_priorities(make_sites(), p)
  expect_equal(pr$site_id[1], "a")  # largest emitter first
  a <- pr[pr$site_id == "a", ]
  expect_equal(c(a$n_projects, a$n_laureates, a$quickwin_cost), c(1, 1, 100))
  expect_equal(a$quickwin_process, "Électrification")
  expect_equal(pr$quickwin_cost[pr$site_id == "c"], 200)
  expect_equal(sum(site_priorities(make_sites(), NULL)$n_projects), 0)
})
