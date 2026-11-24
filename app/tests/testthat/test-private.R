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
  testServer(mod_aids_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    k <- html_of(output$project_kpis)
    expect_match(k, "Abattement pondéré")
    expect_match(k, "12 MW")
    expect_no_error(output$projects_table)
  })
  testServer(mod_trajectories_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    expect_match(html_of(output$kpis), "TOP 50 : écart restant en 2030")
  })
  testServer(mod_regulatory_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(pnc_by = "perimeter", price = 70)
    expect_no_error(output$pnc)
  })
  testServer(mod_sources_server, args = list(data = d, ctx = ctx_for(d)), {
    expect_match(html_of(output$private), "2 sites publics enrichis, 0 lignes internes")
  })
})
