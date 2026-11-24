builds <- function(g) {
  expect_s3_class(g, "ggplot")
  expect_no_error(ggplot2::ggplot_build(g))
}

test_that("charts build", {
  s <- make_sites()
  traj <- load_trajectories(refs_dir())
  g <- chart_trajectory(s, traj$snbc2)
  builds(g)
  expect_match(g$labels$subtitle, "SNBC 2")
  expect_match(g$labels$caption, "Années incomplètes : 2015, 2019")
  builds(chart_filieres(s))
  builds(chart_top_emitters(s, n = 3))
  builds(chart_contract_progress(contract_progress(s)))
})

test_that("aid and exposure charts", {
  s <- make_sites()
  aids <- data.frame(aid_id = c("x", "y", "z"), amount_eur = c(1e6, 2e5, 5e5),
                     lever = c("Électrification", NA, "Biomasse"),
                     aid_family = c("Décarbonation de l'industrie", "Autre", "Chaleur biomasse"))
  site_aids <- data.frame(aid_id = c("x", "y", "z"), site_id = c("a", "c", NA),
                          method = c("siret", "siret", "company"))
  g <- chart_aids(aids, site_aids, s)
  builds(g)
  expect_setequal(as.character(g$data$key), c("Électrification", "Non classé"))
  builds(chart_aids(aids, site_aids, s, by = "aid_family"))
  exposure <- data.frame(site_id = c("a", "b"), year = 2025L, verified_t = c(100, 50),
                         free_t = c(80, 60), shortfall_t = c(20, -10), cost_eur = NA)
  builds(chart_carbon_exposure(exposure, s))
})

test_that("many incomplete years are summarised in the caption", {
  s <- make_sites()
  s$ges_2020 <- s$ges_2021 <- c(80, 42, NA, NA, 33)  # site c does not report
  g <- chart_trajectory(s, load_trajectories(refs_dir())$snbc2)
  expect_match(g$labels$caption, "Années incomplètes : 4 années entre 2015 et 2021")
})

test_that("trajectory with the projects and a second reference", {
  s <- make_sites()
  s$ges_2025 <- s$ges_2025 * 1000
  traj <- load_trajectories(refs_dir())
  raw <- detect_columns(raw_projects(), PROJECT_COLUMNS)
  internal_sites <- data.frame(site_ref = c("acier", "verre"),
                               name = c("Aciérie", "Verrerie d'Arques"),
                               siret = c("56209442500468", "11111111100011"))
  p <- clean_private_projects(raw, internal_sites, s)
  g <- chart_trajectory(s, traj$snbc2, projects = p, secondary = traj$plan50)
  builds(g)
  expect_match(g$labels$caption, "Projets (données internes) : 2 mis en service après 2025",
               fixed = TRUE)
  keys <- ggplot2::ggplot_build(g)$plot$scales$get_scales("colour")$get_limits()
  expect_setequal(keys, c("Émissions observées", traj$snbc2$label, traj$plan50$label,
                          "Avec les projets (pondéré)"))
  # same trajectory twice: one line; no project: no projection
  same <- chart_trajectory(s, traj$snbc2, secondary = traj$snbc2)
  expect_length(ggplot2::ggplot_build(same)$plot$scales$get_scales("colour")$get_limits(), 2)
  expect_false(grepl("Projets", same$labels$caption))
})

test_that("breakdown by filière, inventory sector, zone or internal column", {
  s <- make_sites()
  zones <- industrial_zones(refs_dir())
  expect_equal(site_groups(s, "zone", zones),
               c("Dunkerque", "Hors zone industrielle", "Hors zone industrielle", "Dunkerque",
                 "Hors zone industrielle"))
  expect_equal(unique(site_groups(s, "private_secten")), "Non renseigné")  # column absent
  s$inventory_sector <- c("Industrie hors Energie", NA, "Energie", "", "Industrie hors Energie")
  expect_equal(site_groups(s, "inventory_sector")[2], "Non renseigné")
  g <- chart_breakdown(s, site_groups(s, "inventory_sector"), "Par secteur")
  builds(g)
  d <- ggplot2::layer_data(g)
  expect_equal(unique(d$fill), SERIES_COLOR)  # one colour without palette
  expect_true(any(grepl("Industrie hors Energie
90 t · 2 sites", d$tooltip)))
})

test_that("charts carry tooltips for the app", {
  s <- make_sites()
  traj <- load_trajectories(refs_dir())
  expect_s3_class(ggiraph::girafe(ggobj = chart_trajectory(s, traj$snbc2)), "girafe")
  d <- ggplot2::layer_data(chart_filieres(s))
  expect_true("tooltip" %in% names(d))
  expect_true(any(grepl("Acier et fonte\n60 t · 1 site", d$tooltip, fixed = TRUE)))
  expect_true("1 site" %in% ggplot2::layer_data(chart_filieres(s), 2)$label)
})

test_that("yes / no chart by perimeter or filière", {
  s <- make_sites()
  g <- chart_flag(s)
  builds(g)
  # perimeters in reference order, from the top of the chart
  expect_equal(levels(g$data$group), rev(intersect(PERIMETERS, as.character(s$perimeter))))
  expect_equal(sum(g$data$Freq), nrow(s))
  expect_equal(g$data$Freq[g$data$group == "TOP 50 national" & g$data$value == "Oui"], 2)
  builds(chart_flag(s, by = "filiere"))
  expect_error(chart_flag(s, "pnc"), "unknown column pnc")
})
