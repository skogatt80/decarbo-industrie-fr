# Layout helpers: key figures, status, charts.

test_that("key figures carry a status with an icon and a label", {
  expect_null(gap_status(NA))
  expect_equal(gap_status(-1)$level, "ahead")
  expect_equal(gap_status(10)$level, "near")
  expect_equal(gap_status(10.2)$level, "behind")
  h <- as.character(stat("Écart au plan TOP 50", "+10,2 %", "base 2019", gap_status(10.2)))
  expect_match(h, "status status-behind")
  expect_match(h, "en retard sur la cible")
  expect_match(h, "<svg")  # icon
  expect_false(grepl("status", as.character(stat("Sites", "125"))))
})

test_that("formatting", {
  expect_equal(tonnes_parts(10.58e6), c(value = "10,58", unit = "Mt"))
  expect_equal(tonnes_parts(NA), c(value = "n.d.", unit = ""))
  expect_equal(plural(1, "site"), "1 site")
  expect_equal(plural(1234, "site"), "1 234 sites")
})

test_that("charts: titles go to the page, the SVG uses the chart typeface", {
  g <- ggplot2::ggplot(data.frame(x = 1, y = 1), ggplot2::aes(.data$x, .data$y)) +
    ggiraph::geom_point_interactive(ggplot2::aes(tooltip = "1")) +
    ggplot2::labs(title = "Titre du graphique", caption = "Source")
  svg <- interactive_chart(g)$x$html
  expect_false(grepl("Titre du graphique", svg, fixed = TRUE))
  expect_match(svg, "font-family='IBM Plex Sans Condensed'", fixed = TRUE)
})

test_that("table of sites: one button per row opens the site sheet", {
  d <- fixture_data()
  html <- as.character(sheet_button("e"))
  expect_match(html, "setInputValue(&#39;open_sheet&#39;, {site: &#39;e&#39;", fixed = TRUE)
  expect_match(html, "Ouvrir la fiche du site", fixed = TRUE)
  project <- as.character(sheet_button("a", "int-p1", "project"))
  expect_match(project, "project: &#39;int-p1&#39;, tab: &#39;project&#39;", fixed = TRUE)
  expect_match(project, "Ouvrir la fiche du projet", fixed = TRUE)
  expect_s3_class(sites_table(d$sites), "reactable")
})
