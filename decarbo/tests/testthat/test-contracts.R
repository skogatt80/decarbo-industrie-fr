# TOP 50 contracts: targets, observed change, curves, levers and GPID 2025.

objectives_fixture <- function() {
  data.frame(
    source = c("https://x/c1.pdf", "https://x/c2.pdf"), scope = c("site de Dunkerque", "Lumbres"),
    emissions_perimeter = "EU ETS", base_year = c(2015L, NA),
    target_2030_central_pct = c(-50, -61), target_2030_ambitious_pct = c(-55, -61),
    target_2050_central_pct = c(-90, -95), target_2050_ambitious_pct = c(-100, -95),
    levers = c("capture du carbone ~30 %; électrification des fours", NA), note = NA
  )
}

test_that("one row per contract, observed change on all its sites", {
  o <- contract_overview(make_sites(), objectives_fixture(), dir = refs_dir())
  expect_equal(o$contract, c("https://x/c2.pdf", "https://x/c1.pdf"))  # most ambitious first
  expect_equal(o$name, c("CIMENT SA", "ACIER SA"))
  c1 <- o[o$contract == "https://x/c1.pdf", ]
  expect_equal(round(c1$change_2019_pct, 1), -33.3)  # 60 t in 2025 against 90 t in 2019
  expect_equal(c1$change_base_pct, -40)               # against 100 t in 2015
  expect_true(is.na(o$change_base_pct[1]))           # no base year
  expect_equal(nrow(contract_overview(make_sites(), objectives_fixture(), "https://x/c1.pdf",
                                      dir = refs_dir())), 1)
  s <- make_sites()
  s$contract <- NA
  expect_null(contract_overview(s, objectives_fixture(), dir = refs_dir()))
})

test_that("GPID 2025 laureates are linked to contracts, never to a site", {
  g <- gpid_laureates(refs_dir())
  expect_equal(nrow(g), 7)
  expect_equal(sum(g$aid_meur), 1626)  # 1,6 Md€ announced
  holcim <- gpid_for_contract(g, "https://www.entreprises.gouv.fr/x/contrat-holcim.pdf")
  expect_equal(holcim$aid_meur, 170)
  vicat <- gpid_for_contract(g, "https://y/contrat-vicat-a-peille.pdf")
  expect_match(vicat$note, "site non précisé")
  expect_null(gpid_for_contract(g, "https://y/contrat-eqiom.pdf"))
  expect_null(gpid_for_contract(g, NA))
  # every contract named by a laureate exists in the TOP 50 list
  top <- read_referential("top50", refs_dir())
  named <- unlist(strsplit(g$contracts[!is.na(g$contracts)], ";"))
  expect_true(all(named %in% sub("^.*/", "", top$source)))
})

test_that("contract charts and levers", {
  s <- make_sites()
  o <- contract_overview(s, objectives_fixture(), dir = refs_dir())
  a <- chart_contract_ambition(o)
  expect_no_error(ggplot2::ggplot_build(a))
  expect_match(a$labels$subtitle, "2 contrats")
  curves <- chart_contract_trajectories(s, o)
  expect_no_error(ggplot2::ggplot_build(curves))
  expect_true(any(vapply(curves$layers, function(l) inherits(l$geom, "GeomSegment"),
                         logical(1))))  # target drawn for the contract with a base year
  l <- contract_levers(o, refs_dir())
  expect_setequal(l$lever, c("Captage du CO2", "Électrification"))
  expect_equal(unique(l$name), "ACIER SA")
  expect_no_error(ggplot2::ggplot_build(chart_contract_levers(o, refs_dir())))
  expect_null(chart_contract_ambition(NULL))
})
