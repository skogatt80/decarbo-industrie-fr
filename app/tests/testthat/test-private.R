# Private overlay in the app, on synthetic Excel files only.

test_that("the overlay can be switched off", {
  withr::local_envvar(DECARBO_PRIVATE = "false")
  expect_false(private_allowed())
  withr::local_envvar(DECARBO_PRIVATE = "")
  expect_true(private_allowed())
})

test_that("without the overlay: no badge, no internal block", {
  d <- fixture_data()
  expect_null(d$private)
  ui <- as.character(app_ui(d))
  expect_false(grepl("Données internes", ui, fixed = TRUE))
  expect_false(grepl(">Projets<", ui, fixed = TRUE))
  expect_false(grepl("neutralité climatique", ui, fixed = TRUE))
})

test_that("with the overlay: badge, internal indicators and register", {
  d <- fixture_data(private = TRUE)
  expect_equal(d$sites$private_perimeter[1:2], c("TOP 50 national", "TOP 40 régional"))
  expect_true(grepl("Données internes", as.character(app_ui(d)), fixed = TRUE))
  # unlinked projects count for France only
  expect_equal(nrow(territory_projects(d, d$sites, territory("france"))), 3)
  region <- territory("region", "32")
  expect_equal(territory_projects(d, d$sites[in_territory(d$sites, region), ], region)$project_ref,
               c("p1", "p2"))

  testServer(mod_synthesis_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    expect_match(html_of(output$kpis), "Projets (données internes)", fixed = TRUE)
  })
  expect_true(grepl(">Projets<", as.character(app_ui(d)), fixed = TRUE))
  # internal breakdowns offered when filled (no CITEPA column in the fixture)
  expect_equal(unname(breakdown_choices(d$sites)),
               c("filiere", "inventory_sector", "zone", "private_secten", "private_basin"))
  expect_equal(d$sites$private_basin[1:2], c("Dunkerque", NA))
  statuses <- c(names(PROJECT_STATUS_PROBABILITY), "Non renseigné")
  testServer(mod_projects_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(status = statuses, filiere = NULL, company = NULL, financing_by = "filiere")
    expect_equal(projects()$project_ref, c("p1", "p2"))
    expect_equal(projects()$filiere, c("Acier et fonte", "Verre"))  # public filière
    k <- html_of(output$kpis)
    expect_match(k, "12 MW")
    expect_match(k, "1,0 M€")  # engaged CAPEX (p1, certain)
    expect_match(k, "500 k€")  # to confirm (p2, potential)
    expect_match(html_of(output$impact), "25 t / an")  # 20 + 10 x 0.5
    expect_match(html_of(output$cost), "Coût public des lauréats")
    for (id in c("private_cost", "public_cost", "financing", "energy", "levers", "register",
                 "priorities")) {
      expect_no_error(output[[id]])
    }
    session$setInputs(status = "Certain")
    expect_equal(projects()$project_ref, "p1")
    expect_match(html_of(output$kpis), "10 MW")
    session$setInputs(status = statuses, filiere = "Verre")
    expect_equal(projects()$project_ref, "p2")
    session$setInputs(filiere = NULL, company = "NOPE")
    expect_error(output$kpis, "Aucun projet")
  })
  testServer(mod_trajectories_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    expect_match(html_of(output$kpis), "TOP 50 : écart restant en 2030")
    expect_match(html_of(output$kpis), "COP régionale (interne)", fixed = TRUE)
    session$setInputs(perimeter = "all")
    expect_no_error(output$trajectory)
  })
  expect_equal(d$trajectories$cop_region$region_code, "32")
  expect_null(regional_target(d, territory("region", "11")))
  testServer(mod_zones_server, args = list(data = d, ctx = ctx_for(d, "zone", "dunkerque")), {
    expect_match(html_of(output$page), "Impact des projets")
    expect_no_error(output$impact)
  })
  testServer(mod_regulatory_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(pnc_by = "perimeter", price = 70)
    expect_no_error(output$pnc)
  })
  testServer(mod_sources_server, args = list(data = d, ctx = ctx_for(d)), {
    expect_match(html_of(output$private), "2 sites publics enrichis, 0 lignes internes")
  })
})
