test_that("sites are prepared without filling missing years", {
  s <- make_sites()
  expect_equal(levels(s$perimeter), PERIMETERS)
  expect_equal(ges_years(s), c(2015L, 2019L, 2025L))
  expect_equal(s$ges, c(60, 40, 15, 10, 30))
  expect_equal(s$ges_year, c(2025L, 2025L, 2025L, 2019L, 2025L))
  expect_true(is.na(s$ges_2019[3]))  # no interpolation
})

test_that("territories select their sites", {
  s <- make_sites()
  hdf <- territory("region", "32", dir = refs_dir())
  expect_equal(hdf$name, "Hauts-de-France")
  expect_equal(in_territory(s, hdf), c(TRUE, TRUE, FALSE, TRUE, TRUE))
  expect_equal(in_territory(s, territory("department", "62", refs_dir())),
               c(FALSE, TRUE, FALSE, FALSE, TRUE))
  dk <- territory("zone", "dunkerque", refs_dir())
  expect_equal(dk$name, "Dunkerque")
  expect_equal(which(in_territory(s, dk)), c(1L, 4L))
  expect_true(all(in_territory(s, territory("france", dir = refs_dir()))))
  expect_error(territory("zone", "nowhere", refs_dir()), "unknown industrial zone")
})

test_that("bounding box and zones of a territory", {
  s <- make_sites()
  hdf <- territory("region", "32", dir = refs_dir())
  bb <- territory_bbox(s, hdf, margin = 0)
  expect_equal(unname(bb), c(2.12, 2.30, 50.71, 51.03))
  z <- territory_zones(s, hdf, refs_dir())
  expect_equal(z$zone_id, "dunkerque")
  expect_equal(z$n_sites, 2L)
})
