# Projects, emission series, popup and chart of a site, on synthetic tables.

detail_tables <- function() {
  list(
    site_aids = data.frame(aid_id = c("A1-x", "A2-y", "A3-z", "A4-w"),
                           site_id = c("a", "a", "e", NA), stringsAsFactors = FALSE),
    ademe_aids = data.frame(
      aid_id = c("A1-x", "A2-y", "A3-z", "A4-w"), agreement_ref = c("A1", "A2", "A3", "A4"),
      agreement_date = as.Date(c("2023-05-01", "2024-02-01", "2026-06-12", "2022-01-01")),
      purpose = c("Four <électrique>", "Étude chaleur fatale", "Four oxyfuel-ready", "Autre"),
      scheme = c("AAP DECARB IND", "Études de faisabilité", "AAP DECARB IND", "BCIAT"),
      amount_eur = c(4e5, 5719, 4e7, 1e5), aid_family = "Décarbonation de l'industrie",
      lever = c("Électrification", "Chaleur fatale", "Changement de procédé", NA),
      is_study = c(FALSE, TRUE, FALSE, FALSE), stringsAsFactors = FALSE
    ),
    innovation_fund_projects = data.frame(
      acronym = c("K6", "OTHER"), title = c("K6 Program", "Ailleurs"), topic = "LSC",
      sector = "Cement & lime", start_date = c("2022-04-01", "2023-01-01"),
      participants = "CIMENT SA", expected_avoidance_t = c(8e6, 1e5), grant_meur = c(153.4, 2),
      in_country_totals = TRUE, site_id = c("e", NA), stringsAsFactors = FALSE
    ),
    emissions = data.frame(
      site_id = "e", source = c("eu_ets", "eu_ets", "eu_ets", "irep_co2_total", "irep_co2_total",
                                "irep_co2_biomass", "eu_ets", "other"),
      source_id = c("1", "2", "1", "x", "x", "x", "1", "y"),
      year = c(2019L, 2019L, 2025L, 2019L, 2025L, 2025L, 2024L, 2025L),
      value_t = c(30, 5, 30, 40, 36, 6, 0, 99), stringsAsFactors = FALSE
    )
  )
}

internal_fixture <- function() {
  private_sites <- data.frame(site_ref = c("acier", "verre"),
                              name = c("Aciérie", "Verrerie d'Arques"),
                              siret = c("56209442500468", "11111111100011"),
                              stringsAsFactors = FALSE)
  p <- clean_private_projects(detect_columns(raw_projects(), PROJECT_COLUMNS), private_sites,
                              make_sites())
  p$ademe_agreement <- c("A1", NA, NA, NA, NA)  # the ADEME aid A1 is internal project p1
  p
}

test_that("projects of every source, one row each, in display order", {
  pr <- site_projects(detail_tables())
  expect_setequal(pr$source, c("ADEME", "Innovation Fund"))
  expect_false("A4" %in% sub("ademe-", "", pr$project_id))  # aid without a site
  expect_equal(pr$project_id[pr$site_id == "e"], c("if-K6", "ademe-A3-z"))
  a <- pr[pr$site_id == "a", ]
  expect_equal(a$status, c("Aide accordée", "Étude aidée"))  # studies last
  expect_equal(pr$amount_eur[pr$project_id == "if-K6"], 153.4e6)
  expect_equal(pr$avoided_10y_t[pr$project_id == "if-K6"], 8e6)
  expect_equal(pr$year[pr$project_id == "ademe-A3-z"], 2026L)

  with_internal <- site_projects(detail_tables(), internal_fixture())
  a <- with_internal[with_internal$site_id %in% "a", ]
  expect_equal(a$source, c("Interne", "ADEME"))  # A1 is described by internal project p1
  expect_equal(a$project_id[2], "ademe-A2-y")
  expect_equal(a$capex[1], 1e6)
  expect_false(any(c("author", "contact_dreets") %in% names(with_internal)))
  expect_false(any(is.na(with_internal$site_id)))  # unlinked internal projects left out

  expect_equal(nrow(site_projects(list())), 0)
  expect_equal(names(site_projects(list()))[1:3], c("project_id", "site_id", "source"))
})

test_that("most advanced project of each site", {
  pr <- site_projects(detail_tables(), internal_fixture())
  st <- project_stage(c("a", "b", "c", "e", "z"), pr)
  expect_equal(as.character(st), c("Certain", "Potentiel", "Mis en service", "Aide publique",
                                   "Aucun projet"))
  expect_equal(levels(st), names(PROJECT_STAGE_COLORS))
  # a feasibility study alone is not a project
  only_study <- site_projects(list(site_aids = detail_tables()$site_aids[2, ],
                                   ademe_aids = detail_tables()$ademe_aids))
  expect_equal(as.character(project_stage("a", only_study)), "Aucun projet")
  expect_equal(as.character(project_stage("a", NULL)), "Aucun projet")
})

test_that("emission series of a site", {
  e <- site_emissions(detail_tables()$emissions, "e")
  expect_equal(e$source, c("eu_ets", "eu_ets", "irep_co2_total", "irep_co2_total",
                           "irep_co2_biomass"))
  expect_equal(e$value_t[1], 35)  # two installations summed
  expect_false(2024L %in% e$year[e$source == "eu_ets"])  # zero left out
  expect_equal(nrow(site_emissions(detail_tables()$emissions, "nope")), 0)
  g <- chart_site_emissions(e)
  expect_s3_class(g, "ggplot")
  expect_no_error(ggplot2::ggplot_build(g))
  expect_match(g$labels$caption, "biomasse \\(6 t en 2025\\)")
  expect_null(chart_site_emissions(e[0, ]))
})

test_that("popup: figures, curve, projects and links", {
  s <- make_sites()
  pr <- site_projects(detail_tables())
  html <- site_popup(s[s$site_id == "a", ], pr, "open_sheet")
  expect_match(html, "Dunkerque (59)", fixed = TRUE)
  expect_match(html, "Projets de décarbonation (2)", fixed = TRUE)
  expect_match(html, "Four &lt;électrique&gt;", fixed = TRUE)  # escaped
  expect_false(grepl("<électrique>", html, fixed = TRUE))
  expect_match(html, "Shiny.setInputValue('open_sheet', {site: 'a', project: 'ademe-A1-x'",
               fixed = TRUE)
  expect_match(html, "Ouvrir la fiche entreprise", fixed = TRUE)
  expect_match(html, "−33 % depuis 2019", fixed = TRUE)  # 60 against 90
  plain <- site_popup(s[s$site_id == "a", ], pr)
  expect_false(grepl("setInputValue", plain, fixed = TRUE))
  unknown <- s[s$site_id == "d", ]
  unknown$ges <- NA
  expect_match(site_popup(unknown), "Émissions non disponibles", fixed = TRUE)
  many <- site_popup(s[s$site_id == "a", ], pr, "x", max_projects = 1)
  expect_match(many, "et 1 autre dans la fiche", fixed = TRUE)
  expect_equal(sparkline_svg(2019, 10), "")
  expect_match(sparkline_svg(c(2015, 2019, 2025), c(100, NA, 60)), "<polyline", fixed = TRUE)
  expect_equal(open_sheet_js("in';x", "a b", "p", "site"),
               paste0("Shiny.setInputValue('in__x', {site: 'a_b', project: 'p', tab: 'site', ",
                      "nonce: Math.random()}, {priority: 'event'})"))
})

test_that("2030 target of single-site contracts, on the curve and the chart", {
  s <- make_sites()
  expect_equal(s$target_2030_t, c(50, NA, NA, NA, NA))  # e: contract without base year
  shared <- s
  shared$contract[2] <- shared$contract[1]  # one contract, two sites: never split
  expect_true(all(is.na(site_contract_target(shared))))
  svg <- sparkline_svg(c(2015, 2019, 2025), c(100, 90, 60), target = 50)
  expect_match(svg, "obj. 50 t", fixed = TRUE)
  expect_match(svg, "stroke-dasharray", fixed = TRUE)
  expect_match(svg, ">2030</text>", fixed = TRUE)  # axis runs to the target year
  plain <- sparkline_svg(c(2015, 2019, 2025), c(100, 90, 60))
  expect_false(grepl("obj.", plain, fixed = TRUE))
  expect_match(plain, ">2025</text>", fixed = TRUE)
  expect_match(site_popup(s[s$site_id == "a", ]), "obj. 50 t", fixed = TRUE)
  e <- site_emissions(detail_tables()$emissions, "e")
  g <- chart_site_emissions(e, target = 14, target_pct = -61)
  expect_no_error(ggplot2::ggplot_build(g))
  text <- g$layers[[3]]$data$label
  expect_match(text, "Objectif 2030 du contrat (", fixed = TRUE)
  expect_match(text, "−61.%[)]")  # narrow no-break space before %
  expect_false(any(vapply(chart_site_emissions(e)$layers,
                          function(l) inherits(l$geom, "GeomSegment"), logical(1))))
})

test_that("map colours, labels and on-click popups", {
  s <- make_sites()
  s$project_stage <- project_stage(s$site_id, site_projects(detail_tables()))
  spec <- function(by) list(perimeters = "", color_by = by, labels = "none", label_n = 0)
  status <- map_data(s, spec("status"))$data
  expect_equal(status$color[status$site_id == "d"], "Fermé")
  expect_equal(names(map_data(s, spec("projects"))$palette), c("Aide publique", "Aucun projet"))
  expect_equal(as.character(ges_class(c(5e3, 5e4, 5e5, 5e6, NA))),
               c(names(GES_CLASS_COLORS), NA))
  big <- map_data(s, spec("big"))
  expect_equal(unique(big$data$color[!is.na(big$data$ges)]), "< 100 kt")
  expect_error(map_data(s, spec("nope")), "unknown colour variable")
  m <- map_leaflet(s, "projects", popup = "none", labels = "top10")
  methods <- vapply(m$x$calls, `[[`, "", "method")
  expect_true(all(c("addCircleMarkers", "addMarkers", "addScaleBar", "addMiniMap") %in% methods))
  markers <- m$x$calls[[which(methods == "addCircleMarkers")]]
  expect_null(markers$args[[7]])  # no popup in the widget
  expect_equal(format_eur(c(4e7, 5719, 25000, NA)), c("40,0 M€", "5 719 €", "25 k€", "n.d."))
  expect_equal(title_case(c("GRANDE-SYNTHE", "SAINT-JEAN D'ANGELY")),
               c("Grande-Synthe", "Saint-Jean D'Angely"))
})
