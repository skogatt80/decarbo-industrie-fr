# Industrial zones: ZIBaC laureates, own targets and overview of a territory.

test_that("zones carry the confirmed ZIBaC laureates and their own target", {
  zones <- industrial_zones(refs_dir())
  expect_type(zones$zibac, "logical")
  laureates <- zones$zone_id[zones$zibac]
  expect_setequal(laureates, c("dunkerque", "fos_berre", "estuaire_seine", "estuaire_loire",
                               "bassens_ambes"))
  expect_true(all(grepl("^https://", zones$zibac_source[zones$zibac])))  # sourced
  expect_true(all(c("33004", "33032") %in%
                    zones$insee_codes[[match("bassens_ambes", zones$zone_id)]]))
  traj <- load_trajectories(refs_dir())
  # every target named by a zone exists
  named <- zones$trajectory[!is.na(zones$trajectory)]
  expect_true(all(named %in% names(traj)))
  expect_equal(traj$zibac_dunkerque$points$pct, c(100, 70, 0))
  expect_false(traj$zibac_dunkerque$private)
  expect_equal(zone_trajectory("dunkerque", zones, traj)$name, "zibac_dunkerque")
  expect_equal(zone_trajectory("lacq", zones, traj)$name, "snbc2")
  expect_equal(zone_trajectory("lacq", zones, traj, snbc = "snbc3")$name, "snbc3")
})

test_that("a private file replaces a public target of the same name", {
  dir <- withr::local_tempdir()
  path <- file.path(dir, "trajectoires.csv")
  writeLines(c("trajectory,label,base_year,year,pct,provisional,source",
               "zibac_dunkerque,ZIBaC interne,2019,2019,100,false,interne",
               "zibac_dunkerque,ZIBaC interne,2019,2030,54,false,interne"), path)
  private <- load_trajectories(file = path)
  expect_true(private$zibac_dunkerque$private)
  expect_equal(private$zibac_dunkerque$base_year, 2019L)
})

test_that("overview of the zones of a territory", {
  s <- make_sites()
  zones <- industrial_zones(refs_dir())
  traj <- load_trajectories(refs_dir())
  z <- zone_overview(s, territory("region", "32", dir = refs_dir()), zones, traj)
  expect_equal(z$zone_id, "dunkerque")  # Aciérie (Dunkerque), closed boiler (Grande-Synthe)
  expect_equal(z$n_sites, 1)            # active sites only
  expect_equal(z$emissions_t, 60)
  expect_equal(round(z$change_2019_pct, 1), -33.3)
  expect_equal(z$trajectory, "ZIBaC Dunkerque (phase 1)")
  expect_true(z$own_target)
  expect_true(z$zibac)
  empty <- zone_overview(s, territory("department", "75", dir = refs_dir()), zones, traj)
  expect_equal(nrow(empty), 0)
  expect_named(empty, names(z))
})
