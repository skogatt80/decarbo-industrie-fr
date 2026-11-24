# Server logic of each tab, on synthetic data (shiny::testServer, no browser).

test_that("territory selector", {
  d <- fixture_data()
  expect_setequal(names(territory_choices(d, "region")),
                  c("Hauts-de-France", "Île-de-France", "Provence-Alpes-Côte d'Azur"))
  expect_equal(unname(territory_choices(d, "department")), c("13", "59", "62", "75"))
  testServer(mod_territory_server, args = list(data = d), {
    ctx <- session$returned
    session$setInputs(level = "france", snbc = "snbc2")
    expect_equal(nrow(ctx$sites()), 6)
    session$setInputs(level = "region", code = "32")
    expect_equal(ctx$terr()$name, "Hauts-de-France")
    expect_equal(ctx$sites()$site_id, c("a", "b", "d", "e"))
    session$setInputs(level = "department")  # code of the previous level: waits
    expect_error(ctx$terr(), class = "shiny.silent.error")
    session$setInputs(code = "62")
    expect_equal(ctx$sites()$site_id, c("b", "e"))
    session$setInputs(level = "zone", code = "dunkerque")
    expect_equal(ctx$sites()$site_id, c("a", "d"))
    title <- html_of(output$title)
    expect_match(title, "Dunkerque")
    expect_match(title, "2 sites, dont 1 actif<")
    # moving to another level: the code is selected once the new choices are sent
    ctx$go_to("region", "11")
    expect_equal(pending(), "11")
    session$setInputs(level = "region")
    expect_null(pending())
  })
})

test_that("synthesis tab", {
  d <- fixture_data()
  testServer(mod_synthesis_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    # active sites of the region in 2025: 60 + 40 + 30 t
    expect_match(gsub("\\s+", " ", html_of(output$headline)),
                 "hero-figure\"> 130 <span class=\"hero-unit\">t CO<sub>2</sub>e", fixed = TRUE)
    k <- html_of(output$kpis)
    expect_match(k, "1,0 M€")
    expect_false(grepl("Projets", k))
    expect_no_error(output$map)
    session$setInputs(map_marker_click = list(id = "e", lat = 50.71, lng = 2.12))
    expect_no_error(output$map)
    expect_no_error(output$trajectory)
    expect_match(html_of(output$trajectory_foot), "Sources : EU ETS")
    # a click on an industrial zone of the territory makes it the territory
    expect_match(html_of(output$zones), "Dunkerque")
    session$setInputs(zone = "dunkerque")
    expect_equal(ctx$moves$calls, list(c("zone", "dunkerque")))
  })
  zone <- ctx_for(d, "zone", "dunkerque")
  testServer(mod_synthesis_server, args = list(data = d, ctx = zone), {
    expect_equal(html_of(output$zones), "")
  })
})

test_that("maps tab: filters, interactive map and table", {
  d <- fixture_data()
  testServer(mod_maps_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(color_by = "filiere", labels = "top10", perimeters = PERIMETERS,
                      filieres = NULL, active_only = TRUE)
    expect_equal(filtered()$site_id, c("a", "b", "e"))
    expect_no_error(output$map)
    for (by in unlist(COLOR_BY)) {
      session$setInputs(color_by = by)
      expect_no_error(output$map)
    }
    session$setInputs(map_marker_click = list(id = "e", lat = 50.71, lng = 2.12),
                      search = "a")
    expect_no_error(output$map)
    expect_no_error(output$table)
    session$setInputs(perimeters = "TOP 50 national", filieres = "Ciment")
    expect_equal(filtered()$site_id, "e")
  })
})

test_that("map gallery: every map of every group, zoomed maps on the chosen zone", {
  d <- fixture_data()
  places <- gallery_placements(d)
  expect_setequal(unique(places$group), GALLERY_GROUPS)
  expect_false(any(c("pnc", "pnc_taille_fixe") %in% places$spec))  # no private overlay
  expect_false(anyDuplicated(places$output) > 0)
  expect_true(all(c("Par type", "ETS détaillé") %in% places$group[places$spec == "ets"]))
  ui <- as.character(mod_gallery_ui("gallery", d))
  expect_match(ui, "TOP 50 + TOP régional", fixed = TRUE)
  testServer(mod_gallery_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(zone = "dunkerque")
    expect_equal(zone_id(), "dunkerque")
    map <- session$returned
    expect_s3_class(map("tous_sites"), "ggplot")
    expect_match(map("zone_taille_fixe")$labels$title, "Dunkerque")
    for (out in places$output[1:3]) expect_no_error(output[[out]])
  })
  private <- gallery_placements(fixture_data(private = TRUE))
  expect_true(all(c("pnc", "pnc_taille_fixe") %in% private$spec))
})

test_that("trajectories tab", {
  d <- fixture_data()
  testServer(mod_trajectories_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(perimeter = "TOP 50 national")
    k <- html_of(output$kpis)
    expect_match(k, "1 / 2")  # Dunkerque ahead, Lumbres behind
    expect_equal(progress()$status, c("en avance", "en retard"))
    expect_no_error(output$trajectory)
    expect_no_error(output$contracts)
    expect_no_error(output$contracts_table)
    expect_no_error(output$top)
    # both contracts of the territory, the one without transcribed objectives included
    expect_equal(nrow(overview()), 2)
    expect_match(html_of(output$ambition_block), "ambition")
    for (id in c("ambition", "curves", "levers")) expect_no_error(output[[id]])
    expect_gt(curves_height(), 1)
  })
})

test_that("industrial zones tab: overview of a territory, then one zone", {
  d <- fixture_data()
  france <- ctx_for(d, "france")
  testServer(mod_zones_server, args = list(data = d, ctx = france), {
    expect_match(html_of(output$page), "Zones industrielles du territoire")
    expect_no_error(output$overview)
    session$setInputs(zone = "dunkerque")
    expect_equal(france$moves$calls, list(c("zone", "dunkerque")))
  })
  testServer(mod_zones_server, args = list(data = d, ctx = ctx_for(d, "zone", "dunkerque")), {
    expect_equal(trajectory()$name, "zibac_dunkerque")
    k <- html_of(output$kpis)
    expect_match(k, "ZIBaC Dunkerque (phase 1)", fixed = TRUE)
    expect_match(k, "Lauréat")
    expect_match(k, "presse.economie.gouv.fr", fixed = TRUE)
    expect_match(k, "-33,3 %", fixed = TRUE)  # 60 t in 2025 against 90 t in 2019
    expect_no_error(output$trajectory)
    expect_no_error(output$sites)
  })
  testServer(mod_zones_server, args = list(data = d, ctx = ctx_for(d, "zone", "lacq")), {
    expect_equal(trajectory()$name, "snbc2")  # no own target
    expect_error(output$kpis, "Aucun site")
  })
})

test_that("filières and sectors tab", {
  d <- fixture_data()
  f <- breakdown_summary(d$sites, d$sites$filiere)
  expect_equal(f$group[1], "Raffinage")
  expect_equal(sum(f$emissions_t), 295)
  expect_equal(f$share_pct[1], 100 * 150 / 295)
  expect_equal(unname(breakdown_choices(d$sites)), c("filiere", "inventory_sector", "zone"))
  testServer(mod_filieres_server, args = list(data = d, ctx = ctx_for(d)), {
    for (by in c("filiere", "inventory_sector", "zone")) {
      session$setInputs(by = by)
      expect_no_error(output$chart)
      expect_no_error(output$table)
    }
    session$setInputs(by = "zone")
    expect_equal(sort(unique(groups())), c("Dunkerque", "Fos-Berre", "Hors zone industrielle"))
    expect_equal(output$table_title, "Détail par zone industrielle")
  })
})

test_that("regulatory tab", {
  d <- fixture_data()
  testServer(mod_regulatory_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    session$setInputs(price = 100, leakage_by = "filiere")
    expect_equal(exposure()$shortfall_t, c(10, -10, -10))
    k <- html_of(output$kpis)
    expect_match(k, "Déficit de quotas gratuits")
    expect_match(k, "1 sites ETS en déficit, 2025")
    expect_no_error(output$leakage)
    expect_no_error(output$exposure)
  })
})

test_that("aids tab", {
  d <- fixture_data()
  testServer(mod_aids_server, args = list(data = d, ctx = ctx_for(d, "region", "32")), {
    expect_equal(aids()$aid_id, "x")
    expect_equal(company_level(), 1L)
    k <- html_of(output$kpis)
    expect_match(k, "1 aides ; 1 autres restent au niveau de l'entreprise")
    expect_match(k, "153,4 M€")
    expect_no_error(output$by_lever)
    expect_no_error(output$by_family)
    expect_no_error(output$aids_table)
    expect_no_error(output$if_table)
  })
})

test_that("sources tab", {
  d <- fixture_data()
  testServer(mod_sources_server, args = list(data = d, ctx = ctx_for(d)), {
    k <- html_of(output$kpis)
    expect_match(k, "2 / 2")
    expect_match(k, "80 %")  # 4 of the 5 active sites reported in 2015
    expect_match(k, "émissions en 2015")
    expect_no_error(output$journal)
    expect_no_error(output$coverage)
    expect_no_error(output$methods)
    expect_no_error(output$sources)
  })
})

test_that("site sheet: project, company and site, other projects", {
  expect_equal(fixture_data()$sites$target_2030_t[5], 35 * (1 - 0.61))  # Lumbres, base 2019
  d <- fixture_data()
  expect_equal(as.character(d$sites$project_stage),
               c("Aide publique", "Aucun projet", "Aide publique", "Aucun projet",
                 "Aide publique", "Aucun projet"))
  testServer(mod_sheet_server, args = list(data = d), {
    sheet <- session$returned
    expect_false(sheet$show("nope"))
    expect_true(sheet$show("e", NULL, NULL))
    expect_equal(current(), list(site = "e", project = "if-K6"))
    project <- html_of(output$project)
    expect_match(project, "Ciment bas carbone")
    expect_match(project, "153,4 M€")
    expect_match(project, "8,00 Mt")
    facts <- html_of(output$site_facts)
    expect_match(facts, "CIMENT SA")
    expect_match(facts, "444 444 444 00044", fixed = TRUE)
    expect_match(facts, "contrat (PDF)", fixed = TRUE)
    expect_no_error(output$map)
    expect_no_error(output$chart)
    expect_match(html_of(output$others), "Aucun projet recensé")
    # a site without project opens on the company and site
    expect_true(sheet$show("b"))
    session$flushReact()
    expect_match(html_of(output$project), "Aucun projet recensé pour ce site.", fixed = TRUE)
  })
})

test_that("site sheet with the private overlay: internal fields, never personal ones", {
  d <- fixture_data(private = TRUE)
  testServer(mod_sheet_server, args = list(data = d), {
    sheet <- session$returned
    expect_true(sheet$show("a", "int-p1", "project"))
    project <- html_of(output$project)
    expect_match(project, "Certain")
    expect_match(project, "1,0 M€")  # CAPEX
    expect_match(project, "20 tCO2e/an", fixed = TRUE)
    expect_match(html_of(output$others), "Électrification du four")
    session$setInputs(project = "ademe-x")
    expect_equal(current()$project, "ademe-x")
    expect_match(html_of(output$project), "Électrification")
  })
})
