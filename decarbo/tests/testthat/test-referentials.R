test_that("trajectories are read and interpolated", {
  traj <- load_trajectories(refs_dir())
  expect_setequal(names(traj), c("snbc2", "snbc3", "plan50", "ets", "zibac_dunkerque"))
  expect_equal(traj$snbc2$base_year, 2015L)
  expect_equal(target_pct(traj$snbc2, c(2015, 2030, 2060)), c(100, 65, 19))
  expect_equal(target_pct(traj$snbc2, 2020), 100 - 35 * 5 / 15)
  expect_true(traj$snbc3$provisional)
  t <- target_trajectory(traj$plan50, years = c(2019, 2030), base = 200)
  expect_equal(t$value, c(200, 110))
})

test_that("each perimeter has its trajectory", {
  traj <- load_trajectories(refs_dir())
  expect_equal(trajectory_for_perimeter("TOP 50 national", traj)$name, "plan50")
  expect_equal(trajectory_for_perimeter("Industriel soumis à l'ETS", traj)$name, "ets")
  expect_equal(trajectory_for_perimeter("TOP régional", traj)$name, "snbc2")
  expect_equal(trajectory_for_perimeter("Hors ETS", traj, snbc = "snbc3")$name, "snbc3")
})

test_that("geographic referentials", {
  expect_equal(region_names(refs_dir())[["32"]], "Hauts-de-France")
  expect_length(region_names(refs_dir()), 18)
  expect_equal(department_names(refs_dir())[["59"]], "Nord")
  zones <- industrial_zones(refs_dir())
  expect_true("59183" %in% zones$insee_codes[[match("dunkerque", zones$zone_id)]])
})
