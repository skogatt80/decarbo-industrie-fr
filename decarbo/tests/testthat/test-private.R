# Private overlay, on synthetic Excel files only.

test_that("internal perimeter labels, in cascade", {
  expect_equal(
    internal_perimeter(c("TOP 50", "Top 40 régional", "Industriel ETS", "Hors ETS",
                         "ETS hors top 140", "non-ETS", "autre", NA)),
    c("TOP 50 national", "TOP 40 régional", "Industriel soumis à l'ETS", "Hors ETS",
      "Industriel soumis à l'ETS", "Hors ETS", NA, NA)
  )
})

test_that("internal sites are cleaned: -1, 0 and blank are not available", {
  raw <- detect_columns(raw_sites(), SITE_COLUMNS, year_prefix = "ges")
  expect_true(all(c("ges_2015", "ges_2019") %in% names(raw)))
  expect_warning(s <- clean_private_sites(raw), "unknown perimeter dropped: Autre chose")
  expect_equal(nrow(s), 4)
  expect_equal(s$ges_2015, c(100, NA, NA, NA))
  expect_equal(s$ges_2019, c(90, NA, 30, 12))
  expect_equal(s$siret[3], "05555555550005")
  expect_equal(s$name[2], "VERRE SA")  # no site name: company
  expect_equal(s$is_open, c(TRUE, TRUE, FALSE, TRUE))
  expect_equal(s$closed_date[3], as.Date("2020-09-09"))
  expect_equal(s$headcount[1], 2500)
  expect_equal(s$pnc, c(TRUE, FALSE, NA, FALSE))
})

test_that("internal attributes are attached to public sites by SIRET", {
  raw <- detect_columns(raw_sites(), SITE_COLUMNS, year_prefix = "ges")
  private <- suppressWarnings(clean_private_sites(raw))
  identifiers <- data.frame(site_id = "c", scheme = "siret", value = "05555555550005")
  out <- attach_private(make_sites(), private, identifiers)
  expect_equal(out$private_perimeter[1:3],
               c("TOP 50 national", "TOP 40 régional", "Industriel soumis à l'ETS"))
  expect_equal(out$pnc[1], TRUE)
  expect_true(all(c("private_basin", "private_secten", "private_citepa") %in% names(out)))
  expect_equal(out$headcount[2], 800)
  expect_true(all(is.na(out$private_perimeter[4:5])))
  expect_equal(attr(out, "unmatched")$site_ref, "hors")
})

test_that("regional COP target of the objectives file", {
  raw <- function(pct, base = "2019") {
    detect_columns(data.frame("Sites" = c("Arc", "Eqiom"), "obj 2030" = c("-0.5", "-0.6"),
                              "COP régionale" = c(pct, NA), "Année de référence COP" = c(base, NA),
                              check.names = FALSE), COP_COLUMNS)
  }
  cop <- cop_trajectory(raw("-0.44"), "32")
  expect_equal(cop$points, data.frame(year = c(2019L, 2030L), pct = c(100, 56)))
  expect_true(cop$private)
  expect_equal(cop$region_code, "32")
  expect_equal(cop_trajectory(raw("-44 %"))$points$pct, c(100, 56))  # percentage written out
  expect_equal(cop_trajectory(raw("-0.44", NA))$base_year, 2019L)    # default base year
  expect_null(cop_trajectory(raw(NA)))
  typo <- detect_columns(data.frame("COP régionale" = "-0.44", "Année obj COP" = "20230",
                                    check.names = FALSE), COP_COLUMNS)
  expect_equal(cop_trajectory(typo)$points$year, c(2019L, 2030L))  # "20230" read as 2030
})

test_that("the private folder is optional", {
  skip_if_not_installed("writexl")
  dir <- withr::local_tempdir()
  expect_null(read_private(make_sites(), dir = file.path(dir, "absent")))
  expect_null(read_private(make_sites(), dir = dir))  # no site file
  writexl::write_xlsx(raw_sites(), file.path(dir, "Base_sites.xlsx"))
  raw <- raw_projects()
  raw$`Id site`[2] <- "verre"
  writexl::write_xlsx(raw, file.path(dir, "Base_projets.xlsx"))
  out <- suppressWarnings(read_private(make_sites(), dir = dir))
  expect_null(out$trajectories)  # no internal target file
  writeLines(c("trajectory,label,base_year,year,pct,provisional,source",
               "zone_x,Cible interne,2019,2019,100,false,interne",
               "zone_x,Cible interne,2019,2030,50,false,interne"),
             file.path(dir, "trajectoires.csv"))
  out <- suppressWarnings(read_private(make_sites(), dir = dir))
  expect_true(out$trajectories$zone_x$private)
  expect_null(out$trajectories$cop_region)
  writexl::write_xlsx(data.frame("COP régionale" = "-0.44", check.names = FALSE),
                      file.path(dir, "obj décarbo.xlsx"))
  out <- suppressWarnings(read_private(make_sites(), dir = dir))
  expect_equal(out$trajectories$cop_region$region_code, "32")  # region of the internal sites
  expect_true(out$trajectories$zone_x$private)
  expect_equal(out$sites$private_perimeter[1], "TOP 50 national")
  expect_equal(nrow(out$projects), 5)
  expect_equal(out$projects$site_id[1:2], c("a", "b"))
  expect_equal(project_indicators(out$projects)$n_laureates, 2)
})
