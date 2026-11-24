# Launch the Shiny app from the repository root:
#   & "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/run_app.R
# Environment variables: see app/app.R (DECARBO_BACKGROUND_GPKG for the IGN
# background of the static maps, DECARBO_PRIVATE=false to ignore prive/).

shiny::runApp("app", port = 3838, launch.browser = TRUE)
