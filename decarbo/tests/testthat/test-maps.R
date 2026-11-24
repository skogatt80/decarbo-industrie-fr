test_that("colours are looked up by name", {
  expect_equal(names(PERIMETER_COLORS), PERIMETERS)
  pal <- colors_for(c("Verre", "Acier et fonte", "Inconnue", NA), FILIERE_COLORS)
  expect_equal(unname(pal), c("#09775a", "#1b4965", "#bdbdbd"))
  # adding a filière never changes the colour of another one
  expect_equal(colors_for("Verre", FILIERE_COLORS)[["Verre"]],
               colors_for(c("Aaa", "Verre"), FILIERE_COLORS)[["Verre"]])
})

test_that("map specifications are consistent", {
  expect_false(anyDuplicated(map_specs()$id) > 0)
  expect_true(all(map_specs()$color_by %in% c("perimeter", "filiere", "carbon_leakage", "aid",
                                              "pnc")))
  expect_type(map_specs()$private, "logical")
  expect_equal(map_specs()$id[map_specs()$private], c("pnc", "pnc_taille_fixe"))
  expect_false(any(is.na(map_specs()$group)))
  expect_true(all(map_specs()$size_by %in% c("ges", "fixed")))
  expect_true(all(map_specs()$labels %in% c("none", "all", "top")))
  perims <- unlist(strsplit(map_specs()$perimeters[!is.na(map_specs()$perimeters)], ";"))
  expect_true(all(perims %in% PERIMETERS))
  expect_error(map_spec("nope"), "unknown map")
})

test_that("map data selects, colours and labels the sites", {
  s <- make_sites()
  md <- map_data(s, map_spec("ets_top"))
  expect_equal(md$data$site_id, "b")
  top <- map_data(s, list(perimeters = NA, color_by = "aid", labels = "top", label_n = 2))
  expect_equal(sum(!is.na(top$data$label)), 2)
  expect_equal(top$data$label[1], "Aciérie")  # largest emitter first
  expect_equal(top$data$color[top$data$site_id == "a"], "Oui")
  expect_equal(top$data$color[top$data$site_id == "b"], "Non")
  expect_equal(names(map_data(s, map_spec("tous_sites"))$palette), PERIMETERS)  # legend order
  leak <- map_data(s, map_spec("fuite_carbone"))
  expect_equal(leak$data$color[leak$data$site_id == "c"], "n.d.")
})

background_for_tests <- function() {
  square <- function(x0, y0) {
    corners <- rbind(c(x0, y0), c(x0 + 2e5, y0), c(x0 + 2e5, y0 + 2e5), c(x0, y0 + 2e5),
                     c(x0, y0))
    sf::st_polygon(list(corners))
  }
  deps <- sf::st_sf(code_insee = c("59", "62"), nom_officiel = c("Nord", "Pas-de-Calais"),
                    geometry = sf::st_sfc(square(5.5e5, 6.95e6), square(5.5e5, 7.0e6),
                                          crs = 2154))
  list(departments = deps, outline = sf::st_sf(geometry = sf::st_union(deps)))
}

test_that("every static map builds", {
  s <- make_sites()
  hdf <- territory("region", "32", dir = refs_dir())
  for (id in map_specs()$id) {
    g <- map_static(s, id, hdf, background = background_for_tests(), dir = refs_dir())
    expect_s3_class(g, "ggplot")
    expect_no_error(ggplot2::ggplot_build(g))
  }
  zoom <- map_static(s, "zone_taille_fixe", hdf, dir = refs_dir())
  expect_match(zoom$labels$title, "Dunkerque")
  expect_no_error(ggplot2::ggplot_build(map_static(s, "tous_sites", hdf, dir = refs_dir())))
  expect_null(load_background(hdf, gpkg = "missing.gpkg"))
})

test_that("interactive map", {
  s <- make_sites()
  m <- map_leaflet(s, "filiere", territory("region", "32", dir = refs_dir()))
  expect_s3_class(m, "leaflet")
  expect_equal(m$x$options$zoomSnap, 0.25)
  markers <- Filter(function(call) call$method == "addCircleMarkers", m$x$calls)[[1]]
  expect_length(markers$args[[1]], 4)
  expect_equal(markers$args[[4]], c("a", "b", "e", "d"))  # layerId, largest emitters first
  popups <- site_popups(s)
  expect_match(popups[1], "Aciérie")
  expect_match(popups[1], "Contrat TOP 50 : −50 % en 2030", fixed = TRUE)
  expect_match(popups[1], "<svg class='dc-spark'", fixed = TRUE)
  expect_equal(format_tonnes(c(5362700, 40000, 12, NA)), c("5,36 Mt", "40 kt", "12 t", "n.d."))
})

test_that("static maps: names, furniture and internal PNC map", {
  s <- make_sites()
  expect_equal(map_labels(c("TEREOS", "TEREOS", "ARC"), c("ATTIN", "ORIGNY", "ARQUES")),
               c("TEREOS (Attin)", "TEREOS (Origny)", "ARC"))
  hdf <- territory("region", "32", dir = refs_dir())
  bg <- background_for_tests()
  lille <- sf::st_sfc(sf::st_point(c(7.04e5, 7.06e6)), crs = 2154)
  bg$towns <- sf::st_sf(name = "Lille", geometry = lille)
  g <- map_static(s, "tous_sites", hdf, background = bg, dir = refs_dir())
  expect_no_error(ggplot2::ggplot_build(g))
  layers <- vapply(g$layers, function(l) class(l$geom)[1], "")
  expect_true(all(c("GeomSegment", "GeomText") %in% layers))  # scale bar, north arrow
  expect_match(g$labels$caption, "fond IGN")
  expect_false(grepl("fond IGN", map_static(s, "tous_sites", hdf, dir = refs_dir())$labels$caption))
  s$pnc <- c(TRUE, FALSE, NA, NA, NA)
  pnc <- map_data(s, map_spec("pnc"))
  expect_equal(pnc$legend, "Plan de neutralité climatique")
  expect_equal(pnc$data$color[pnc$data$site_id == "a"], "Oui")
  expect_equal(unique(map_data(make_sites(), map_spec("pnc"))$data$color), "n.d.")
})

test_that("background of a territory from the IGN GeoPackage", {
  gpkg <- default_background_gpkg(find_root(testthat::test_path()))
  skip_if(is.null(gpkg), "IGN GeoPackage not in data/fond_carte")
  hdf <- load_background(territory("region", "32", dir = refs_dir()), gpkg = gpkg)
  expect_equal(nrow(hdf$departments), 5)
  expect_true(all(c("Lille", "Dunkerque", "Amiens") %in% hdf$towns$name))
  expect_equal(nrow(hdf$department_labels), 5)
  zone <- load_background(territory("zone", "dunkerque", dir = refs_dir()), gpkg = gpkg)
  expect_true("Grande-Synthe" %in% zone$towns$name)
  fr <- load_background(territory("france", dir = refs_dir()), gpkg = gpkg)
  expect_null(fr$department_labels)
  expect_equal(nrow(fr$towns), 13)  # mainland regional capitals
})

test_that("the map of France leaves overseas sites out", {
  s <- make_sites()
  s$region_code[3] <- "04"
  s$lon[3] <- 55.5
  s$lat[3] <- -21.1
  g <- map_static(s, "tous_sites", territory("france", dir = refs_dir()), dir = refs_dir())
  expect_false("c" %in% ggplot2::ggplot_build(g)$plot$layers[[1]]$data$site_id)
})

test_that("maps of an empty selection", {
  s <- make_sites()
  hdf <- territory("region", "32", dir = refs_dir())
  g <- map_static(s, "top_regional", hdf, dir = refs_dir())  # no regional TOP site in HDF here
  expect_no_warning(ggplot2::ggplot_build(g))
  expect_s3_class(map_leaflet(s[0, ], terr = hdf), "leaflet")
})

test_that("popups show the private columns only when present", {
  s <- make_sites()
  expect_false(any(grepl("Périmètre interne", site_popups(s))))
  s$private_perimeter <- c("TOP 40 régional", NA, NA, NA, NA)
  s$pnc <- c(TRUE, FALSE, NA, NA, NA)
  p <- site_popups(s)
  expect_match(p[1], "Périmètre interne : TOP 40 régional", fixed = TRUE)
  expect_match(p[1], "PNC : Oui", fixed = TRUE)
  expect_match(p[2], "PNC : Non", fixed = TRUE)
  expect_false(grepl("PNC", p[3]))
})

test_that("the interactive map opens on mainland France, overseas sites kept", {
  s <- make_sites()
  s$region_code[3] <- "02"  # Martinique
  s$lon[3] <- -61
  s$lat[3] <- 14.6
  m <- map_leaflet(s)
  expect_equal(m$x$fitBounds[[2]], min(s$lon[-3]))   # western bound: mainland sites only
  expect_equal(length(m$x$calls[[2]]$args[[1]]), 5)  # 5 markers, Martinique included
  only_overseas <- map_leaflet(s[3, ])
  expect_equal(only_overseas$x$fitBounds[[2]], -61)
})
