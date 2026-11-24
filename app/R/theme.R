# Visual identity "industriel technique": steel greys, condensed capitals for
# headings and labels, fixed-width figures, a safety-orange signal kept for the
# navigation and the corner marks (never for data: the data colours are the
# palettes of the package). Typefaces under the SIL Open Font License, files and
# licences in www/fonts: IBM Plex Sans Condensed (headings, labels, charts),
# Inter (text), IBM Plex Mono (figures). The CSS tokens of www/styles.css repeat
# these values.

INK <- "#15191c"
MUTED <- "#55606a"
RULE <- "#b9c1c8"
RULE_SOFT <- "#d5dadf"
PAPER <- "#e3e7ea"
SURFACE <- "#f6f7f8"
STEEL <- "#23292e"
SIGNAL <- "#f26b1d"
ACCENT <- "#0f4c75"

CHART_FONT <- "IBM Plex Sans Condensed"

# Fonts of the charts (systemfonts), once per R session.
register_app_fonts <- function(dir = "www/fonts") {
  families <- systemfonts::registry_fonts()$family
  if (!CHART_FONT %in% families) {
    systemfonts::register_font(CHART_FONT,
                               plain = file.path(dir, "IBMPlexSansCondensed-Regular.ttf"),
                               bold = file.path(dir, "IBMPlexSansCondensed-SemiBold.ttf"))
  }
  if (!"IBM Plex Mono" %in% families) {
    systemfonts::register_font("IBM Plex Mono", plain = file.path(dir, "IBMPlexMono-Regular.ttf"),
                               bold = file.path(dir, "IBMPlexMono-Medium.ttf"))
  }
  invisible()
}

app_theme <- function() {
  bslib::bs_theme(
    version = 5, primary = ACCENT, secondary = MUTED,
    success = "#23794a", warning = "#7a5300", danger = "#a61b1b",
    base_font = c("Inter", "system-ui", "Segoe UI", "sans-serif"),
    heading_font = c(CHART_FONT, "Arial Narrow", "sans-serif"),
    code_font = c("IBM Plex Mono", "Consolas", "monospace"),
    "body-bg" = PAPER, "body-color" = INK, "border-color" = RULE, "border-radius" = "2px",
    "border-radius-sm" = "2px", "border-radius-lg" = "3px",
    "card-bg" = SURFACE, "card-cap-bg" = "#eceff1", "card-border-color" = RULE,
    "modal-content-bg" = SURFACE, "modal-header-border-color" = RULE,
    # below this width the tabs fold into a menu rather than wrap on two lines
    "navbar-expand-breakpoint" = "xl"
  )
}

# Added to every chart of the app: typeface, ink and recessive grid.
chart_theme <- function() {
  ggplot2::theme(
    text = ggplot2::element_text(family = CHART_FONT, colour = INK),
    geom = ggplot2::element_geom(family = CHART_FONT),
    axis.text = ggplot2::element_text(colour = MUTED, size = 10),
    axis.title = ggplot2::element_text(colour = MUTED, size = 10),
    legend.text = ggplot2::element_text(size = 10),
    strip.text = ggplot2::element_text(face = "bold", hjust = 0),
    panel.grid.major = ggplot2::element_line(colour = RULE_SOFT, linewidth = 0.4),
    plot.background = ggplot2::element_rect(fill = SURFACE, colour = NA),
    panel.background = ggplot2::element_rect(fill = SURFACE, colour = NA)
  )
}
