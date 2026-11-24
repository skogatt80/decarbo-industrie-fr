# Shiny app: industrial decarbonisation of a French territory, from public data
# (plus the optional private overlay of prive/, never deployed).
# Launch from the repository root: Rscript scripts/run_app.R
# Environment variables:
#   DECARBO_DATA_DIR        data folder (default: data/), tables in <dir>/curated
#   DECARBO_PRIVATE         "false" to ignore prive/ (always for a public deployment)
#   DECARBO_BACKGROUND_GPKG IGN ADMIN EXPRESS GeoPackage, background of the static maps

# The package sources of the repository when present (development), else the
# installed package. The modules in R/ are loaded by Shiny before this file.
local({
  src <- file.path("..", "decarbo")
  if ("package:decarbo" %in% search()) return(invisible())
  if (file.exists(file.path(src, "DESCRIPTION"))) {
    pkgload::load_all(src, quiet = TRUE, export_all = FALSE)
  } else {
    library(decarbo)
  }
})
library(shiny)
register_app_fonts("www/fonts")

gpkg <- Sys.getenv("DECARBO_BACKGROUND_GPKG")
if (is.null(getOption("decarbo.background_gpkg")) && nzchar(gpkg)) {
  options(decarbo.background_gpkg = gpkg)
}

data <- app_data()
shinyApp(app_ui(data), app_server(data))
