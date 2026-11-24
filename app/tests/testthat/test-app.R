# Smoke test in a real browser (shinytest2 + Chrome): the app starts on
# synthetic data and every tab renders without error.

TABS <- c("Synthèse", "Cartographie", "Filières et secteurs", "Trajectoires",
          "Zones industrielles", "Réglementation", "Aides et projets", "Sources")

test_that("the app starts and every tab renders without error", {
  skip_if_not_installed("shinytest2")
  skip_if(is.null(chromote::find_chrome()), "Chrome not found")
  dir <- withr::local_tempdir()
  write_fixture(file.path(dir, "curated"))
  withr::local_envvar(DECARBO_DATA_DIR = dir, DECARBO_PRIVATE = "false",
                      DECARBO_BACKGROUND_GPKG = "")
  # shinytest2 navigates with chromote's default timeout (10 s), too short for the
  # first page on Windows (bslib compiles the theme).
  chrome <- chromote::default_chromote_object()
  timeout <- chrome$default_timeout
  chrome$default_timeout <- 60
  withr::defer(chrome$default_timeout <- timeout)
  app <- shinytest2::AppDriver$new(app_dir, name = "smoke", load_timeout = 120 * 1000,
                                   timeout = 60 * 1000)
  withr::defer(app$stop())
  errors <- paste0("document.querySelectorAll(",
                   "'.shiny-output-error:not(.shiny-output-error-validation)').length")
  check_tabs <- function(territory) {
    for (tab in TABS) {
      app$set_inputs(nav = tab)
      app$wait_for_idle(timeout = 60 * 1000)
      expect_equal(app$get_js(errors), 0, info = paste(territory, "/", tab))
    }
  }
  check_tabs("France")
  app$set_inputs(`territory-level` = "region")
  app$set_inputs(`territory-code` = "32")
  app$wait_for_idle(timeout = 60 * 1000)
  expect_equal(app$get_value(input = "territory-code"), "32")
  check_tabs("Hauts-de-France")

  # Site sheet: from a popup or table link, then from a direct link ?site=<id>.
  modal <- "document.querySelectorAll('#shiny-modal .fiche-grid').length"
  app$run_js(paste0("Shiny.setInputValue('open_sheet', {site: 'e', project: '', tab: 'site', ",
                    "nonce: 1}, {priority: 'event'})"))
  app$wait_for_idle(timeout = 60 * 1000)
  expect_gt(app$get_js(modal), 0)
  expect_match(app$get_text("#shiny-modal .modal-title"), "Cimenterie")
  expect_equal(app$get_js(errors), 0, info = "site sheet")
  browser <- app$get_chromote_session()
  loaded <- browser$Page$loadEventFired(wait_ = FALSE)
  browser$Page$navigate(paste0(app$get_url(), "?site=a"), wait_ = FALSE)
  browser$wait_for(loaded)
  app$wait_for_js(paste(modal, "> 0"), timeout = 60 * 1000)
  expect_match(app$get_text("#shiny-modal .modal-title"), "Aciérie")
})
