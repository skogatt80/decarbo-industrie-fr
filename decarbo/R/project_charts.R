# Internal project register (private overlay): abatement cost, financing,
# energy mix, levers and site priorities. Ported from the "Projets" page of the
# original dashboard; abandoned projects are left out everywhere except in the
# register itself.

#' Energy carriers of the project file, grouped for the charts
#'
#' The original dashboard counted CSR, biomass, biogas, hydrogen and electricity
#' as decarbonised carriers, natural gas, coke and fuel oil as fossil.
#' @export
ENERGY_CARRIERS <- c(natural_gas = "Gaz naturel", coke = "Coke et fioul",
                     fuel_oil = "Coke et fioul", srf = "CSR", biomass = "Biomasse et biogaz",
                     biogas = "Biomasse et biogaz", electricity = "Électricité",
                     hydrogen = "Hydrogène")

ENERGY_LABELS <- c(natural_gas = "Gaz naturel", coke = "Coke", fuel_oil = "Fioul", srf = "CSR",
                   biomass = "Biomasse", biogas = "Biogaz", electricity = "Électricité",
                   hydrogen = "Hydrogène")

FOSSIL_CARRIERS <- c("natural_gas", "coke", "fuel_oil")

# 1,5 ; 1 234,5
one_decimal <- function(x) formatC(x, format = "f", digits = 1, decimal.mark = ",", big.mark = " ")

not_abandoned <- function(projects) projects[!(projects$status %in% "Abandonné"), , drop = FALSE]

#' Internal projects with the attributes of their public site
#'
#' `site`: public site name, else the internal site name, else the company;
#' `filiere`: filière of the public site (the classification used by the whole
#' app), else the internal one; `basin`: internal basin of the site.
#' @param projects result of [clean_private_projects()]
#' @param sites prepared sites (with `private_basin` when the overlay is loaded)
#' @return projects with `site`, `filiere`, `basin`
#' @export
prepare_projects <- function(projects, sites) {
  if (is.null(projects)) return(NULL)
  row <- match(projects$site_id, sites$site_id)
  internal_name <- ifelse(is_blank(projects$site_name), projects$company, projects$site_name)
  projects$site <- ifelse(is.na(row), internal_name, sites$name[row])
  internal_filiere <- projects$filiere %||% rep(NA_character_, nrow(projects))
  projects$filiere <- ifelse(is.na(row), internal_filiere, sites$filiere[row])
  projects$filiere[is_blank(projects$filiere)] <- "Non renseignée"
  basin <- if (is.null(sites$private_basin)) NA_character_ else sites$private_basin[row]
  projects$basin <- ifelse(is_blank(basin), "Bassin non renseigné", basin)
  projects
}

#' Financing of the projects by group
#'
#' Self-financing = CAPEX minus every aid amount, awarded or not. An aid counts
#' as awarded only when its status says "lauréat"; the other amounts are aids
#' requested and not (yet) awarded, never mixed with the awarded ones.
#' @param projects result of [prepare_projects()]
#' @param by `filiere` or `basin`
#' @return data.frame(group, part, amount_eur, n_projects), parts in the order of
#'   `FINANCING_COLORS`, groups from the largest CAPEX
#' @export
project_financing <- function(projects, by = c("filiere", "basin")) {
  by <- match.arg(by)
  d <- not_abandoned(projects)
  d <- d[!is.na(d$capex), , drop = FALSE]
  parts <- names(FINANCING_COLORS)
  if (nrow(d) == 0) {
    return(data.frame(group = character(), part = factor(character(), parts),
                      amount_eur = numeric(), n_projects = integer()))
  }
  z <- function(x) ifelse(is.na(x), 0, x)
  awarded <- function(amount, status) ifelse(is_laureate_status(status), z(amount), 0)
  pending <- function(amount, status) ifelse(is_laureate_status(status), 0, z(amount))
  amounts <- cbind(
    "Aide FR attribuée" = awarded(d$aid_fr, d$aid_fr_status),
    "Aide UE attribuée" = awarded(d$aid_eu, d$aid_eu_status),
    "Autre aide attribuée" = awarded(d$aid_other, d$aid_other_status),
    "Aides demandées, non attribuées" = pending(d$aid_fr, d$aid_fr_status) +
      pending(d$aid_eu, d$aid_eu_status) + pending(d$aid_other, d$aid_other_status)
  )
  amounts <- cbind(amounts, "Autofinancement" = pmax(d$capex - rowSums(amounts), 0))[, parts,
                                                                                     drop = FALSE]
  group <- d[[by]]
  sums <- rowsum(amounts, group)
  n <- as.integer(table(group)[rownames(sums)])
  out <- data.frame(group = rep(rownames(sums), times = length(parts)),
                    part = factor(rep(parts, each = nrow(sums)), parts),
                    amount_eur = as.vector(sums), n_projects = rep(n, times = length(parts)))
  totals <- stats::setNames(rowSums(sums), rownames(sums))
  out$group <- factor(out$group, names(sort(totals)))
  out[out$amount_eur > 0, , drop = FALSE]
}

#' Financing of the projects (stacked bars)
#' @inheritParams project_financing
#' @return ggplot, or NULL without CAPEX
#' @export
chart_project_financing <- function(projects, by = c("filiere", "basin")) {
  by <- match.arg(by)
  d <- project_financing(projects, by)
  if (nrow(d) == 0) return(NULL)
  d$tooltip <- sprintf("%s\n%s : %s M€\n%d projet(s) avec un CAPEX", d$group, d$part,
                       one_decimal(d$amount_eur / 1e6), d$n_projects)
  n <- sum(!is.na(not_abandoned(projects)$capex))
  ggplot2::ggplot(d, ggplot2::aes(x = .data$amount_eur / 1e6, y = .data$group,
                                  fill = .data$part)) +
    # explicit group: otherwise the tooltip and data_id set the stacking order
    ggiraph::geom_col_interactive(
      ggplot2::aes(tooltip = .data$tooltip, data_id = paste(.data$group, .data$part),
                   group = .data$part),
      colour = "white", linewidth = 0.4, width = 0.7,
      position = ggplot2::position_stack(reverse = TRUE)
    ) +
    ggplot2::scale_fill_manual(NULL, values = FINANCING_COLORS, drop = TRUE) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.05))) +
    ggplot2::labs(
      title = "Financement des projets de décarbonation",
      subtitle = sprintf(paste0("%d projet(s) avec un CAPEX, hors abandonnés · aide attribuée = ",
                                "situation « Lauréat »"), n),
      x = "M€", y = NULL,
      caption = "Autofinancement = CAPEX moins toutes les aides, attribuées ou demandées."
    ) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Planned energy consumption of the projects, by filière and carrier
#' @param projects result of [prepare_projects()]
#' @return data.frame(filiere, carrier, mwh, detail), negative values = consumption avoided
#' @export
project_energy <- function(projects) {
  d <- not_abandoned(projects)
  cols <- intersect(names(ENERGY_CARRIERS), names(d))
  rows <- lapply(cols, function(col) {
    keep <- !is.na(d[[col]]) & d[[col]] != 0
    if (!any(keep)) return(NULL)
    data.frame(filiere = d$filiere[keep], carrier = ENERGY_CARRIERS[[col]],
               label = ENERGY_LABELS[[col]], mwh = d[[col]][keep])
  })
  long <- do.call(rbind, rows)
  if (is.null(long)) {
    return(data.frame(filiere = character(), carrier = factor(character(), names(ENERGY_COLORS)),
                      mwh = numeric(), detail = character()))
  }
  key <- paste(long$filiere, long$carrier, long$mwh > 0)
  agg <- do.call(rbind, lapply(split(long, key), function(x) {
    by_label <- tapply(x$mwh, x$label, sum)
    data.frame(filiere = x$filiere[1], carrier = x$carrier[1], mwh = sum(x$mwh),
               detail = paste(sprintf("%s : %s MWh/an", names(by_label),
                                      formatC(by_label, format = "d", big.mark = " ")),
                              collapse = "\n"))
  }))
  agg$carrier <- factor(agg$carrier, names(ENERGY_COLORS))
  rownames(agg) <- NULL
  agg
}

#' Planned energy consumption of the projects (stacked bars by filière)
#' @param projects result of [prepare_projects()]
#' @return ggplot, or NULL without data
#' @export
chart_project_energy <- function(projects) {
  d <- project_energy(projects)
  if (nrow(d) == 0) return(NULL)
  totals <- tapply(abs(d$mwh), d$filiere, sum)
  d$filiere <- factor(d$filiere, names(sort(totals)))
  d$tooltip <- sprintf("%s · %s\n%s GWh/an\n%s", d$filiere, d$carrier, one_decimal(d$mwh / 1e3),
                       d$detail)
  avoided <- any(d$mwh < 0)
  ggplot2::ggplot(d, ggplot2::aes(x = .data$mwh / 1e3, y = .data$filiere, fill = .data$carrier)) +
    ggplot2::geom_vline(xintercept = 0, colour = "grey60", linewidth = 0.3) +
    ggiraph::geom_col_interactive(
      ggplot2::aes(tooltip = .data$tooltip, group = .data$carrier,
                   data_id = paste(.data$filiere, .data$carrier, .data$mwh > 0)),
      colour = "white", linewidth = 0.4, width = 0.7,
      position = ggplot2::position_stack(reverse = TRUE)
    ) +
    ggplot2::scale_fill_manual(NULL, values = ENERGY_COLORS, drop = TRUE) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0.03, 0.06))) +
    ggplot2::labs(
      title = "Mix énergétique des projets de décarbonation",
      subtitle = "Consommations prévues par vecteur et par filière, hors projets abandonnés",
      x = "GWh/an", y = NULL,
      caption = paste0("Fossile : gaz naturel, coke, fioul. Décarboné : électricité, biomasse, ",
                       "biogaz, CSR, hydrogène.",
                       if (avoided) "\nValeurs négatives : consommation évitée." else "")
    ) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Abatement cost of the projects (private CAPEX or public aid against abatement)
#'
#' One point per active project with a known abatement: size = commissioning
#' probability, colour = filière. For the public cost, the two dashed lines are
#' the ADEME thresholds over 20 years (aid = threshold x 20 x annual abatement):
#' a point below a line costs less per tonne than that threshold. A negative
#' abatement means the project increases the emissions.
#' @param projects result of [prepare_projects()]
#' @param metric `private` (CAPEX) or `public` (awarded aids)
#' @return ggplot, or NULL without data
#' @export
chart_abatement_cost <- function(projects, metric = c("private", "public")) {
  metric <- match.arg(metric)
  d <- not_abandoned(projects)
  d$value <- if (metric == "private") d$capex else d$aid_total
  d <- d[!is.na(d$abatement_t) & !is.na(d$value) & (metric == "private" | d$value > 0), ,
         drop = FALSE]
  if (nrow(d) == 0) return(NULL)
  value_label <- if (metric == "private") "CAPEX" else "Aides attribuées"
  per_t <- ifelse(d$abatement_t > 0, d$value / d$abatement_t, NA)
  over_20y <- ifelse(is.na(per_t) | metric == "private", "",
                     sprintf(" · %s €/t sur 20 ans", one_decimal(per_t / AAP_DURATION_YEARS)))
  d$tooltip <- paste0(
    d$site, "\n", ifelse(is_blank(d$process), "Procédé non renseigné", d$process),
    " · ", d$status, "\nAbattement : ", format_tonnes(d$abatement_t), "/an\n", value_label,
    " : ", format_eur(d$value),
    ifelse(is.na(per_t), "", paste0("\n", format_eur(per_t), " par t/an")), over_20y
  )
  d$probability[is.na(d$probability)] <- 0
  g <- ggplot2::ggplot(d, ggplot2::aes(x = .data$abatement_t / 1e3, y = .data$value / 1e6)) +
    ggplot2::geom_vline(xintercept = 0, colour = "grey70", linewidth = 0.3)
  if (metric == "public") {
    lines <- data.frame(
      slope = c(DECARB_FLASH_CAP_EUR_T, DECARB_IND_MEDIAN_EUR_T) * AAP_DURATION_YEARS / 1e3,
      label = c(sprintf("Plafond DECARB FLASH (%d €/t sur 20 ans)", DECARB_FLASH_CAP_EUR_T),
                sprintf("Médiane DECARB IND (%d €/t sur 20 ans)", DECARB_IND_MEDIAN_EUR_T))
    )
    # named in the legend (text along steep lines collides); never stretch the axes
    lines$label <- factor(lines$label, lines$label)
    g <- g +
      ggplot2::geom_abline(ggplot2::aes(slope = .data$slope, intercept = 0,
                                        linetype = .data$label),
                           data = lines, colour = "grey35", linewidth = 0.45) +
      ggplot2::scale_linetype_manual(NULL, values = c("dashed", "dotted"))
  }
  g +
    ggiraph::geom_point_interactive(
      ggplot2::aes(fill = .data$filiere, size = .data$probability, tooltip = .data$tooltip,
                   data_id = .data$project_id),
      shape = 21, colour = "white", stroke = 0.5, alpha = 0.9
    ) +
    ggplot2::scale_fill_manual("Filière", values = colors_for(d$filiere, FILIERE_COLORS)) +
    ggplot2::scale_size_area(max_size = 7, guide = "none") +
    ggplot2::guides(fill = ggplot2::guide_legend(override.aes = list(size = 4))) +
    ggplot2::labs(
      title = if (metric == "private") "Coût d'abattement des projets (privé)" else
        "Coût pour l'État des projets (aides attribuées)",
      subtitle = paste0(value_label, " contre émissions abattues · taille = probabilité de ",
                        "mise en service · ", nrow(d), " projet(s)"),
      x = "Émissions abattues (kt CO2e/an)", y = paste(value_label, "(M€)"),
      caption = paste0("Hors projets abandonnés. Abattement négatif : le projet augmente les ",
                       "émissions.",
                       if (metric == "public") {
                         "\nSous une ligne : aide par tonne plus faible que le seuil ADEME."
                       })
    ) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom", legend.box = "vertical")
}

#' Abatement by technological lever (process declared by the projects)
#' @param projects result of [prepare_projects()]
#' @return ggplot, or NULL without data
#' @export
chart_project_levers <- function(projects) {
  d <- not_abandoned(projects)
  d <- d[!is.na(d$abatement_t) & d$abatement_t > 0, , drop = FALSE]
  if (nrow(d) == 0) return(NULL)
  d$lever <- ifelse(is_blank(d$process), "Non renseigné", trimws(d$process))
  agg <- data.frame(lever = sort(unique(d$lever)))
  agg$abatement_t <- as.vector(tapply(d$abatement_t, d$lever, sum)[agg$lever])
  agg$capex <- as.vector(tapply(d$capex, d$lever, sum, na.rm = TRUE)[agg$lever])
  agg$n <- as.vector(table(d$lever)[agg$lever])
  agg$label <- sprintf("%s · %s · %d projet%s", format_tonnes(agg$abatement_t),
                       format_eur(agg$capex), agg$n, ifelse(agg$n > 1, "s", ""))
  agg$tooltip <- paste0(agg$lever, "\n", gsub(" · ", "\n", agg$label, fixed = TRUE))
  agg$lever <- stats::reorder(agg$lever, agg$abatement_t)
  ggplot2::ggplot(agg, ggplot2::aes(x = .data$abatement_t / 1e3, y = .data$lever)) +
    ggiraph::geom_col_interactive(ggplot2::aes(tooltip = .data$tooltip, data_id = .data$lever),
                                  fill = SERIES_COLOR, width = 0.7) +
    ggplot2::geom_text(ggplot2::aes(label = .data$label), hjust = -0.05, size = 3,
                       colour = "grey25") +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.6))) +
    ggplot2::labs(title = "Émissions abattues par levier technologique",
                  subtitle = "Procédé déclaré : abattement · CAPEX cumulé · nombre de projets",
                  x = "kt CO2e/an", y = NULL,
                  caption = "Projets non abandonnés à abattement positif.") +
    theme_decarbo()
}

#' Sites to prioritise: emissions, regulatory exposure and projects
#'
#' A plain sort by emissions, no composite score. `quickwin_cost` is the lowest
#' private cost per tonne (CAPEX / annual abatement) among the active projects
#' of the site, with its process: the cheapest tonne to go for.
#' @param sites prepared sites
#' @param projects result of [prepare_projects()] (NULL: no project columns filled)
#' @return data.frame, largest emitters first
#' @export
site_priorities <- function(sites, projects) {
  s <- sites[!is.na(sites$ges), , drop = FALSE]
  act <- if (is.null(projects)) {
    data.frame(site_id = character(), is_laureate = logical(), abatement_cost = numeric(),
               process = character())
  } else {
    not_abandoned(projects)
  }
  act <- act[!is.na(act$site_id) & act$site_id %in% s$site_id, , drop = FALSE]
  count <- function(keep) {
    n <- table(act$site_id[keep])
    out <- as.integer(n[s$site_id])
    out[is.na(out)] <- 0L
    out
  }
  costed <- act[!is.na(act$abatement_cost), , drop = FALSE]
  costed <- costed[order(costed$abatement_cost), , drop = FALSE]
  best <- match(s$site_id, costed$site_id)
  out <- data.frame(
    site_id = s$site_id, name = s$name, ges = s$ges,
    pnc = if (is.null(s$pnc)) NA else s$pnc, carbon_leakage = s$carbon_leakage,
    n_projects = count(rep(TRUE, nrow(act))), n_laureates = count(act$is_laureate %in% TRUE),
    quickwin_cost = costed$abatement_cost[best], quickwin_process = costed$process[best],
    stringsAsFactors = FALSE
  )
  out[order(-out$ges), , drop = FALSE]
}
