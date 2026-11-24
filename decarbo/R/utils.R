# Small text and identifier helpers shared by every module.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

#' Lower case without French accents
#' @param x character vector
#' @return character vector
#' @export
deaccent <- function(x) {
  x <- tolower(as.character(x))
  chartr("àâäáãéèêëíìîïóòôöõúùûüçœ", "aaaaaeeeeiiiiooooouuuuco", x)
}

#' Normalised label: lower case, no accents, single spaces between words
#' @param x character vector
#' @return character vector
#' @export
normalize_text <- function(x) trimws(gsub("[^a-z0-9]+", " ", deaccent(x)))

#' Robust numeric coercion (spaces, thousands separators, French decimal comma)
#' @param x vector
#' @return numeric vector, NA when not a number
#' @export
as_number <- function(x) {
  if (is.numeric(x)) return(as.numeric(x))
  x <- gsub("[[:space:]  ]", "", as.character(x))
  suppressWarnings(as.numeric(gsub(",", ".", x, fixed = TRUE)))
}

#' TRUE for NA or blank strings
#' @param x vector
#' @return logical vector
#' @export
is_blank <- function(x) is.na(x) | !nzchar(trimws(as.character(x)))

#' Yes/no coercion (oui/non, vrai/faux, true/false, x, 1/0), NA when unknown
#' @param x vector
#' @return logical vector
#' @export
as_flag <- function(x) {
  v <- deaccent(trimws(as.character(x)))
  out <- rep(NA, length(v))
  out[v %in% c("vrai", "true", "oui", "1", "x")] <- TRUE
  out[v %in% c("faux", "false", "non", "0")] <- FALSE
  as.logical(out)
}

#' SIRET with 14 digits (leading zeros restored), NA otherwise
#' @param x vector
#' @return character vector
#' @export
normalize_siret <- function(x) {
  s <- gsub("[^0-9]", "", as.character(x))
  # Excel drops leading zeros. (The original used formatC(flag = "0"), which pads
  # character strings with spaces, so such SIRETs became NA.)
  short <- !is.na(s) & nchar(s) > 0 & nchar(s) < 14
  s[short] <- paste0(strrep("0", 14 - nchar(s[short])), s[short])
  ifelse(grepl("^[0-9]{14}$", s), s, NA_character_)
}

#' SIREN (first 9 digits) of a SIRET
#' @param siret vector
#' @return character vector
#' @export
siren_of <- function(siret) {
  s <- normalize_siret(siret)
  ifelse(is.na(s), NA_character_, substr(s, 1, 9))
}
