test_that("text helpers", {
  expect_equal(deaccent("Énergie Côte"), "energie cote")
  expect_equal(normalize_text("  Saint-Pierre  la Cour "), "saint pierre la cour")
  expect_equal(as_number(c("1 234,5", "12", "n/a", NA)), c(1234.5, 12, NA, NA))
  expect_equal(as_flag(c("Oui", "non", "X", "?", NA)), c(TRUE, FALSE, TRUE, NA, NA))
  expect_true(all(is_blank(c(NA, "", "  "))))
})

test_that("SIRET and SIREN", {
  expect_equal(normalize_siret(c("5620944250046", "562 094 425 00468", "abc")),
               c("05620944250046", "56209442500468", NA))
  expect_equal(siren_of("56209442500468"), "562094425")
})
