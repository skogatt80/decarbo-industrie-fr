# One row per map (replaces the 18 scripts R/cartes/carte_*.R of the original
# dashboard). The two maps on the « Plan de neutralité climatique » (PNC) are
# dropped: the information is not public.

#' Map specifications
#'
#' Read from `inst/extdata/map_specs.csv`. Columns: `id`; `title` and
#' `subtitle` (`{territoire}` is replaced by the territory name); `perimeters`
#' (`;`-separated labels, empty = all); `color_by` (`perimeter`, `filiere`,
#' `carbon_leakage`, `aid`); `size_by` (`ges` or `fixed`); `labels` (`none`,
#' `all`, `top`) and `label_n`; `zone` (zoom on the largest industrial zone of
#' the territory).
#' @return data.frame, one row per map
#' @export
map_specs <- function() {
  path <- system.file("extdata", "map_specs.csv", package = "decarbo", mustWork = TRUE)
  utils::read.csv(path, stringsAsFactors = FALSE, fileEncoding = "UTF-8", na.strings = "")
}

#' One map specification
#' @param id map id (see [map_specs()])
#' @return one-row data.frame
#' @export
map_spec <- function(id) {
  specs <- map_specs()
  spec <- specs[specs$id == id, , drop = FALSE]
  if (nrow(spec) != 1) stop("unknown map ", id, call. = FALSE)
  spec
}

# Sites selected by a specification, with the colour variable and its palette.
map_data <- function(sites, spec) {
  perims <- if (is_blank(spec$perimeters)) PERIMETERS else strsplit(spec$perimeters, ";")[[1]]
  d <- sites[sites$perimeter %in% perims & !is.na(sites$lon) & !is.na(sites$lat), , drop = FALSE]
  d$color <- switch(spec$color_by,
    perimeter = as.character(d$perimeter),
    filiere = as.character(d$filiere),
    carbon_leakage = as.character(flag_label(d$carbon_leakage)),
    aid = as.character(flag_label(!is.na(d$aid_decarb_eur) & d$aid_decarb_eur > 0)),
    status = ifelse(is.na(d$active), "n.d.", ifelse(d$active, "Actif", "Fermé")),
    projects = as.character(d$project_stage %||% rep("Aucun projet", nrow(d))),
    ges_class = as.character(ges_class(d$ges)),
    big = ifelse(is.na(d$ges), NA_character_, ifelse(d$ges >= 1e5, "≥ 100 kt", "< 100 kt")),
    stop("unknown colour variable ", spec$color_by, call. = FALSE)
  )
  palette <- switch(spec$color_by,
    perimeter = PERIMETER_COLORS, filiere = FILIERE_COLORS, status = STATUS_COLORS,
    projects = PROJECT_STAGE_COLORS, ges_class = GES_CLASS_COLORS, big = BIG_EMITTER_COLORS,
    FLAG_COLORS
  )
  d$label <- switch(spec$labels,
    none = rep(NA_character_, nrow(d)),
    all = d$name,
    top = ifelse(rank(-d$ges, ties.method = "first", na.last = "keep") <= spec$label_n,
                 d$name, NA_character_)
  )
  present <- colors_for(d$color, palette)
  # Legend in the order of the reference palette (perimeters TOP 50 -> Hors ETS...).
  present <- present[order(match(names(present), names(palette)), names(present))]
  list(data = d[order(-d$ges), , drop = FALSE], palette = present,
       legend = switch(spec$color_by, perimeter = "Périmètre", filiere = "Filière",
                       carbon_leakage = "Exposé aux fuites de carbone",
                       aid = "Aide ADEME à la décarbonation", status = "Statut du site",
                       projects = "Projet le plus avancé",
                       ges_class = "Émissions (dernière année)", big = "Gros émetteurs"))
}

#' Emission class of the latest emissions (see [GES_CLASS_COLORS])
#' @param t tonnes
#' @return factor, NA when unknown
#' @export
ges_class <- function(t) {
  cut(t, breaks = c(-Inf, 1e4, 1e5, 1e6, Inf), labels = names(GES_CLASS_COLORS), right = FALSE)
}

fill_title <- function(text, terr) gsub("{territoire}", terr$name, text, fixed = TRUE)
