# Colours indexed by NAME (never by position: inserting a level must not shift the
# colours of the others, the trap described in the original MAINTENANCE.md).
# Perimeter, status and threshold palettes are checked with the validator of the
# dataviz guide (lightness band, chroma, colour vision deficiency on every pair,
# contrast) against the light map background; the ordinal ramps with its
# `--ordinal` checks. The amber of "TOP régional" is below 3:1 against the
# background: the legend, the popups and the table carry the perimeter in text.

#' Perimeter colours
#' @export
PERIMETER_COLORS <- c(
  "TOP 50 national" = "#b8432a",
  "TOP régional" = "#d4861a",
  "Industriel soumis à l'ETS" = "#3570b8",
  "Hors ETS" = "#1a8f78"
)

#' Colour of a target marker (objective of a TOP 50 contract): neutral, like the
#' target lines, never a series colour
#' @export
TARGET_COLOR <- "#3d4650"

#' Colour of a single data series (lines, bars)
#' @export
SERIES_COLOR <- "#3570b8"

#' Energy carriers of the projects (grouped, fossil first)
#' @export
ENERGY_COLORS <- c("Gaz naturel" = "#b8432a", "Coke et fioul" = "#8e5ea2", "CSR" = "#b0700f",
                   "Biomasse et biogaz" = "#1a8f78", "Électricité" = "#3570b8",
                   "Hydrogène" = "#6a9a2a")

#' Financing of the projects: the aids are validated together, self-financing is
#' the neutral rest (last, at the end of the bars)
#' @export
FINANCING_COLORS <- c("Aide FR attribuée" = "#3570b8", "Aide UE attribuée" = "#1a8f78",
                      "Autre aide attribuée" = "#8e5ea2",
                      "Aides demandées, non attribuées" = "#b0700f",
                      "Autofinancement" = "#a3abb2")

#' Site status colours (active / closed)
#' @export
STATUS_COLORS <- c("Actif" = "#1a8f78", "Fermé" = "#b8432a", "n.d." = "grey75")

#' Large emitters (latest emissions of at least 100 kt)
#' @export
BIG_EMITTER_COLORS <- c("≥ 100 kt" = "#b8432a", "< 100 kt" = "#3570b8")

#' Emission classes (ordinal ramp, light to dark)
#' @export
GES_CLASS_COLORS <- c("< 10 kt" = "#dd8b63", "10 à 100 kt" = "#c05f35",
                      "100 kt à 1 Mt" = "#98401f", "≥ 1 Mt" = "#5a220e")

#' Most advanced decarbonisation project of a site (ordinal ramp, then no project)
#'
#' Internal statuses come from the private overlay; "Aide publique" means an
#' ADEME aid (outside feasibility studies) or an Innovation Fund grant only.
#' @export
PROJECT_STAGE_COLORS <- c("Mis en service" = "#053d20", "Certain" = "#135a34",
                          "Potentiel" = "#2a784d", "A risque" = "#4a9669",
                          "Aide publique" = "#78b590", "Aucun projet" = "#bdbdbd")

#' Perimeter point shapes (ggplot2 shapes accepting a fill)
#' @export
PERIMETER_SHAPES <- c(
  "TOP 50 national" = 21, "TOP régional" = 22, "Industriel soumis à l'ETS" = 24, "Hors ETS" = 23
)

#' Filière colours
#'
#' The eleven filières of the original dashboard keep their audited colours. The
#' filières added for France as a whole (Raffinage, Métaux non ferreux, and the
#' non-industrial Énergie and Déchets) have not been audited yet.
#' @export
FILIERE_COLORS <- c(
  "Acier et fonte" = "#1b4965", "Agroalimentaire" = "#e39f00", "Aluminium" = "#838aff",
  "Autre" = "#b5471f", "Autres matériaux" = "#05698d", "Chaux" = "#4e4ecc",
  "Chimie" = "#911f15", "Ciment" = "#138a95", "Papier-carton" = "#c77a4c",
  "Plâtre" = "#03c8bb", "Verre" = "#09775a",
  "Raffinage" = "#1fa7c6", "Métaux non ferreux" = "#6b4c9a",
  "Énergie" = "#7f7f7f", "Déchets" = "#a6a6a6"
)

#' Yes / no / unknown colours (carbon leakage, aids)
#' @export
FLAG_COLORS <- c("Oui" = "#b5471f", "Non" = "#4a98c9", "n.d." = "grey75")

UNKNOWN_COLOR <- "#bdbdbd"

#' Colours for the levels present, looked up by name
#' @param levels character vector of levels
#' @param palette named palette
#' @return named character vector (unknown levels in grey)
#' @export
colors_for <- function(levels, palette) {
  levels <- unique(levels[!is_blank(levels)])
  out <- unname(palette[levels])
  out[is.na(out)] <- UNKNOWN_COLOR
  stats::setNames(out, levels)
}

# Yes / no / n.d. label of a logical column.
flag_label <- function(x) {
  factor(ifelse(is.na(x), "n.d.", ifelse(x, "Oui", "Non")), levels = names(FLAG_COLORS))
}
