# Documentation, tests and lint of the R package `decarbo` and of the Shiny app.
# Usage (from the repository root, R is not necessarily in the PATH):
#   & "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/r_check.R [document|test|lint|app]
# Without argument: the four steps. `app` runs the app tests (including a smoke
# test in Chrome through shinytest2) and lints app/.

args <- commandArgs(trailingOnly = TRUE)
steps <- if (length(args)) args else c("document", "test", "lint", "app")
pkg <- "decarbo"
status <- 0L
linters <- lintr::linters_with_defaults(
  line_length_linter = lintr::line_length_linter(100),
  object_name_linter = NULL
)

report_tests <- function(res, label) {
  res <- as.data.frame(res)
  failed <- sum(res$failed) + sum(res$error)
  cat(sprintf("\n%s: %d expectations, %d failed, %d skipped\n",
              label, sum(res$nb), failed, sum(res$skipped)))
  if (failed > 0) status <<- 1L
}

report_lints <- function(lints, label) {
  print(lints)
  cat(sprintf("%s: %d issue(s)\n", label, length(lints)))
  if (length(lints) > 0) status <<- 1L
}

if ("document" %in% steps) {
  roxygen2::roxygenise(pkg)
}
if ("test" %in% steps) {
  report_tests(testthat::test_local(pkg, reporter = "summary", stop_on_failure = FALSE), "tests")
}
if ("lint" %in% steps) {
  # object_usage_linter looks the package objects up in its namespace: without
  # it every internal function is "no visible global function".
  pkgload::load_all(pkg, quiet = TRUE)
  # The tests also use their helpers and testthat, which that linter cannot see.
  test_linters <- utils::modifyList(linters, list(object_usage_linter = NULL))
  report_lints(c(lintr::lint_dir(file.path(pkg, "R"), linters = linters),
                 lintr::lint_dir(file.path(pkg, "tests"), linters = test_linters)), "lint")
}
if ("app" %in% steps) {
  Sys.setenv(NOT_CRAN = "true")  # as test_local() does; shinytest2 skips on CRAN otherwise
  report_tests(testthat::test_dir("app/tests/testthat", reporter = "summary",
                                  stop_on_failure = FALSE), "app tests")
  # The app is not a package: its functions are spread over app/R/ and decarbo,
  # which object_usage_linter cannot see.
  app_linters <- utils::modifyList(linters, list(object_usage_linter = NULL))
  report_lints(lintr::lint_dir("app", linters = app_linters), "app lint")
}
quit(status = status)
