# Charts (ggplot2). French labels, tonnes shown in Mt or kt.
# Interactive geoms (ggiraph) carry the tooltips: the charts print as plain
# ggplots, and `ggiraph::girafe()` makes them interactive in the app.

theme_decarbo <- function() {
  ggplot2::theme_minimal(base_size = 11) +
    ggplot2::theme(plot.title = ggplot2::element_text(face = "bold"),
                   # aligned on the whole plot, not on the panel that long labels push right
                   plot.title.position = "plot", plot.caption.position = "plot",
                   panel.grid.minor = ggplot2::element_blank(),
                   plot.caption = ggplot2::element_text(colour = "grey40"))
}

#' Observed emissions against a target trajectory
#'
#' Optionally with a second reference (another target, rebased the same way)
#' and the level reachable with the roadmap projects ([project_projection()]):
#' a step line weighted by the commissioning probability, within a band from
#' the certain projects only to every active project.
#' @param sites prepared sites
#' @param trajectory one element of [load_trajectories()]
#' @param keep logical filter
#' @param title chart title
#' @param until last year shown
#' @param projects internal projects ([clean_private_projects()]), or NULL
#' @param secondary a second trajectory to show, or NULL
#' @return ggplot
#' @export
chart_trajectory <- function(sites, trajectory, keep = TRUE, title = "Trajectoire des émissions",
                             until = 2030, projects = NULL, secondary = NULL) {
  d <- trajectory_vs_target(sites, trajectory, keep, until)
  gap <- gap_to_target(sites, trajectory, keep)
  cov <- coverage(sites, keep)
  low <- cov[cov$share < 1 & cov$year %in% d$year[!is.na(d$observed_t)], , drop = FALSE]
  incomplete <- if (nrow(low) > 3) {
    sprintf("%d années entre %d et %d", nrow(low), min(low$year), max(low$year))
  } else {
    paste(low$year, collapse = ", ")
  }
  caption <- paste0(
    "Sites actifs uniquement. Sources : EU ETS (vérifié), IREP.",
    if (nrow(low)) sprintf("\nAnnées incomplètes : %s (%d %% des sites au minimum).",
                           incomplete, round(100 * min(low$share))) else ""
  )
  obs <- d[!is.na(d$observed_t), , drop = FALSE]
  obs$tooltip <- paste0(obs$year, " : ", format_tonnes(obs$observed_t),
                        ifelse(is.na(obs$target_t), "",
                               paste0(" (cible ", format_tonnes(obs$target_t), ")")))
  proj <- project_projection(sites, projects, keep, until)
  second <- if (!is.null(secondary) && !identical(secondary$name, trajectory$name)) {
    s2 <- trajectory_vs_target(sites, secondary, keep, until)
    s2[!is.na(s2$target_t), , drop = FALSE]
  }
  # one key per line: colour and line type both carry it (legend below)
  keys <- c(obs = "Émissions observées", target = trajectory$label,
            second = if (!is.null(second)) secondary$label,
            proj = if (!is.null(proj)) "Avec les projets (pondéré)")
  colours <- stats::setNames(c(obs = SERIES_COLOR, target = "grey35", second = "#8e5ea2",
                               proj = "#b8432a")[names(keys)], keys)
  linetypes <- stats::setNames(c(obs = "solid", target = "dashed", second = "dotted",
                                 proj = "longdash")[names(keys)], keys)
  g <- ggplot2::ggplot(d, ggplot2::aes(x = .data$year))
  if (!is.null(proj)) {
    proj$tooltip <- sprintf("%d avec les projets : %s\n(certains seuls : %s ; tous : %s)",
                            proj$year, format_tonnes(proj$weighted_t),
                            format_tonnes(proj$certain_t), format_tonnes(proj$all_t))
    note <- paste0(
      "\nProjets (données internes) : %d mis en service après %d, abattement pondéré par la ",
      "probabilité ; zone : projets certains seuls à tous les projets. FiD renseignée : %d/%d."
    )
    caption <- paste0(caption, sprintf(note, attr(proj, "n_projects"), min(proj$year),
                                       attr(proj, "n_fid"), attr(proj, "n_projects")))
    g <- g +
      ggplot2::geom_ribbon(ggplot2::aes(x = .data$year, ymin = .data$all_t / 1e6,
                                        ymax = .data$certain_t / 1e6),
                           data = proj, fill = "#b8432a", alpha = 0.12, inherit.aes = FALSE) +
      ggplot2::geom_step(ggplot2::aes(y = .data$weighted_t / 1e6, colour = keys[["proj"]],
                                      linetype = keys[["proj"]]), data = proj, linewidth = 0.8) +
      ggiraph::geom_point_interactive(
        ggplot2::aes(y = .data$weighted_t / 1e6, tooltip = .data$tooltip,
                     data_id = paste0("p", .data$year)),
        data = proj, colour = "#b8432a", size = 1
      )
  }
  if (!is.null(second)) {
    g <- g + ggplot2::geom_line(ggplot2::aes(y = .data$target_t / 1e6, colour = keys[["second"]],
                                             linetype = keys[["second"]]),
                                data = second, linewidth = 0.7)
  }
  g +
    ggplot2::geom_line(ggplot2::aes(y = .data$target_t / 1e6, colour = keys[["target"]],
                                    linetype = keys[["target"]]),
                       data = d[!is.na(d$target_t), ]) +
    ggplot2::geom_line(ggplot2::aes(y = .data$observed_t / 1e6, colour = keys[["obs"]],
                                    linetype = keys[["obs"]]), data = obs, linewidth = 1) +
    ggiraph::geom_point_interactive(
      ggplot2::aes(y = .data$observed_t / 1e6, tooltip = .data$tooltip, data_id = .data$year),
      data = obs, colour = SERIES_COLOR
    ) +
    ggplot2::scale_colour_manual(NULL, values = colours, breaks = unname(keys)) +
    ggplot2::scale_linetype_manual(NULL, values = linetypes, breaks = unname(keys)) +
    ggplot2::labs(title = title, x = NULL, y = "Mt CO2e", caption = caption,
                  subtitle = sprintf("Cible : %s · %s · écart %s %%", trajectory$label,
                                     gap$label, formatC(gap$gap_pct, format = "f", digits = 1,
                                                        decimal.mark = ","))) +
    ggplot2::expand_limits(y = 0) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Emissions of the active sites by filière (latest year)
#' @param sites prepared sites
#' @param title chart title
#' @return ggplot
#' @export
chart_filieres <- function(sites, title = "Émissions par filière") {
  chart_breakdown(sites, sites$filiere, title, FILIERE_COLORS)
}

#' Group of each site for a breakdown
#'
#' `zone`: the industrial zone of the site ("Hors zone industrielle" otherwise);
#' any other value is a column of the sites (`filiere`, `inventory_sector`, or
#' the internal `private_secten`, `private_citepa`, `private_basin`).
#' @param sites prepared sites
#' @param by breakdown
#' @param zones result of [industrial_zones()], for `zone`
#' @return character vector, "Non renseigné" when unknown
#' @export
site_groups <- function(sites, by, zones = NULL) {
  if (by == "zone") {
    g <- rep("Hors zone industrielle", nrow(sites))
    for (i in seq_len(nrow(zones))) {
      g[sites$insee_code %in% zones$insee_codes[[i]]] <- zones$zone_name[i]
    }
    return(g)
  }
  g <- if (is.null(sites[[by]])) rep(NA_character_, nrow(sites)) else as.character(sites[[by]])
  g[is_blank(g)] <- "Non renseigné"
  g
}

#' Emissions of the active sites by group (latest year)
#' @param sites prepared sites
#' @param groups group of each site ([site_groups()])
#' @param title chart title
#' @param palette named colours of the groups; NULL: one colour for every bar
#' @return ggplot
#' @export
chart_breakdown <- function(sites, groups, title, palette = NULL) {
  keep <- sites$active %in% TRUE & !is.na(sites$ges)
  s <- data.frame(group = groups[keep], ges = sites$ges[keep])
  d <- stats::aggregate(ges ~ group, s, sum)
  d$n <- as.integer(table(s$group)[d$group])
  d$sites <- paste(d$n, ifelse(d$n > 1, "sites", "site"))
  d$tooltip <- sprintf("%s\n%s · %s", d$group, format_tonnes(d$ges), d$sites)
  d$group <- stats::reorder(d$group, d$ges)
  fill <- if (is.null(palette)) {
    ggplot2::scale_fill_manual(values = stats::setNames(rep(SERIES_COLOR, nrow(d)), d$group))
  } else {
    ggplot2::scale_fill_manual(values = colors_for(as.character(d$group), palette))
  }
  ggplot2::ggplot(d, ggplot2::aes(x = .data$ges / 1e6, y = .data$group, fill = .data$group)) +
    ggiraph::geom_col_interactive(ggplot2::aes(tooltip = .data$tooltip, data_id = .data$group),
                                  show.legend = FALSE) +
    ggplot2::geom_text(ggplot2::aes(label = .data$sites), hjust = -0.1, size = 3) +
    fill +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.15))) +
    ggplot2::labs(title = title, x = "Mt CO2e", y = NULL,
                  caption = "Sites actifs, dernière année disponible") +
    theme_decarbo()
}

#' ADEME aids attributed to the sites, by lever or by family
#' @param aids table `ademe_aids`
#' @param site_aids table `site_aids`
#' @param sites prepared sites (the aids of these sites only)
#' @param by `lever` or `aid_family`
#' @param title chart title
#' @return ggplot
#' @export
chart_aids <- function(aids, site_aids, sites, by = c("lever", "aid_family"),
                       title = "Aides ADEME attribuées aux sites") {
  by <- match.arg(by)
  links <- site_aids[site_aids$site_id %in% sites$site_id, , drop = FALSE]
  d <- merge(links, aids[, c("aid_id", "amount_eur", by)], by = "aid_id")
  d[[by]][is.na(d[[by]])] <- "Non classé"
  agg <- stats::aggregate(d$amount_eur, list(key = d[[by]]), sum)
  names(agg)[2] <- "amount_eur"
  agg$n <- as.integer(table(d[[by]])[agg$key])
  meur <- formatC(agg$amount_eur / 1e6, format = "f", digits = 1, decimal.mark = ",")
  agg$tooltip <- sprintf("%s\n%s M€ · %d aides", agg$key, meur, agg$n)
  agg$key <- stats::reorder(agg$key, agg$amount_eur)
  ggplot2::ggplot(agg, ggplot2::aes(x = .data$amount_eur / 1e6, y = .data$key)) +
    ggiraph::geom_col_interactive(ggplot2::aes(tooltip = .data$tooltip, data_id = .data$key),
                                  fill = SERIES_COLOR) +
    ggplot2::labs(title = title, x = "M€", y = NULL,
                  subtitle = if (by == "lever") "Levier principal cité dans l'objet de l'aide",
                  caption = "Source : ADEME, aides financières (depuis 2021)") +
    theme_decarbo()
}

#' Carbon exposure of the largest ETS emitters
#' @param exposure result of [carbon_exposure()]
#' @param sites prepared sites (names, and the sites to keep)
#' @param n number of sites
#' @return ggplot
#' @export
chart_carbon_exposure <- function(exposure, sites, n = 15) {
  d <- merge(exposure, sites[, c("site_id", "name")], by = "site_id")
  d <- utils::head(d[order(-d$verified_t), , drop = FALSE], n)
  d$tooltip <- sprintf("%s\nÉmissions vérifiées : %s\nQuotas gratuits : %s\nSolde : %s", d$name,
                       format_tonnes(d$verified_t), format_tonnes(d$free_t),
                       format_tonnes(d$shortfall_t))
  d$name <- stats::reorder(d$name, d$shortfall_t)
  d$side <- ifelse(d$shortfall_t > 0, "Déficit de quotas gratuits", "Excédent")
  ggplot2::ggplot(d, ggplot2::aes(x = .data$shortfall_t / 1e3, y = .data$name, fill = .data$side)) +
    ggiraph::geom_col_interactive(ggplot2::aes(tooltip = .data$tooltip, data_id = .data$site_id)) +
    ggplot2::scale_fill_manual(NULL, values = c("Déficit de quotas gratuits" = "#b5471f",
                                                "Excédent" = "#4a98c9")) +
    ggplot2::labs(title = "Exposition carbone des plus gros émetteurs ETS",
                  subtitle = sprintf("Émissions vérifiées moins quotas gratuits, %d",
                                     d$year[1]),
                  x = "kt CO2e", y = NULL, caption = "Source : registre de l'Union (EU ETS)") +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Emission series of the largest active emitters (small multiples)
#' @param sites prepared sites
#' @param n number of sites
#' @return ggplot
#' @export
chart_top_emitters <- function(sites, n = 12) {
  s <- sites[sites$active %in% TRUE & !is.na(sites$ges), , drop = FALSE]
  s <- utils::head(s[order(-s$ges), , drop = FALSE], n)
  years <- ges_years(sites)
  long <- do.call(rbind, lapply(years, function(y) {
    data.frame(name = s$name, year = y, t = s[[paste0("ges_", y)]])
  }))
  long <- long[!is.na(long$t), , drop = FALSE]
  long$tooltip <- paste0(long$name, "\n", long$year, " : ", format_tonnes(long$t))
  long$name <- factor(long$name, levels = s$name)
  ggplot2::ggplot(long, ggplot2::aes(x = .data$year, y = .data$t / 1e3)) +
    ggplot2::geom_line(colour = SERIES_COLOR) +
    ggiraph::geom_point_interactive(ggplot2::aes(tooltip = .data$tooltip), colour = SERIES_COLOR,
                                    size = 0.8) +
    ggplot2::facet_wrap(~name, scales = "free_y") +
    ggplot2::expand_limits(y = 0) +
    ggplot2::labs(title = sprintf("Les %d plus gros émetteurs", nrow(s)), x = NULL,
                  y = "kt CO2e") +
    theme_decarbo()
}

#' TOP 50 contracts: observed change against the straight path to 2030
#' @param progress result of [contract_progress()]
#' @return ggplot
#' @export
chart_contract_progress <- function(progress) {
  d <- progress[!is.na(progress$change_pct), , drop = FALSE]
  pct <- function(x) formatC(x, format = "f", digits = 1, decimal.mark = ",", flag = "+")
  d$tooltip <- sprintf("%s\nÉvolution %d-%d : %s %%\nChemin vers l'objectif : %s %%\n%s",
                       d$objective_scope, d$base_year, d$year, pct(d$change_pct),
                       pct(d$expected_pct), d$status)
  d$scope <- stats::reorder(d$objective_scope, d$change_pct)
  ggplot2::ggplot(d, ggplot2::aes(y = .data$scope)) +
    ggplot2::geom_segment(ggplot2::aes(x = .data$expected_pct, xend = .data$change_pct,
                                       yend = .data$scope), colour = "grey70") +
    ggplot2::geom_point(ggplot2::aes(x = .data$expected_pct), shape = 124, size = 5,
                        colour = "grey30") +
    ggiraph::geom_point_interactive(
      ggplot2::aes(x = .data$change_pct, colour = .data$status, tooltip = .data$tooltip,
                   data_id = .data$contract), size = 3
    ) +
    ggplot2::geom_vline(xintercept = 0, colour = "grey60") +
    ggplot2::scale_colour_manual(NULL, values = c("en avance" = "#2e9e5b",
                                                  "en retard" = "#b5471f")) +
    ggplot2::labs(title = "Contrats TOP 50 : évolution depuis l'année de base",
                  subtitle = paste("Point : évolution observée ·",
                                   "trait : chemin linéaire vers l'objectif 2030"),
                  x = "%", y = NULL,
                  caption = paste("Contrats précisant leur année de base ;",
                                  "sites déclarant les deux années")) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Sites by a yes / no flag (carbon leakage, PNC...), by perimeter or filière
#' @param sites prepared sites
#' @param flag name of a logical column
#' @param by `perimeter` or `filiere`
#' @param title chart title
#' @return ggplot
#' @export
chart_flag <- function(sites, flag = "carbon_leakage", by = c("perimeter", "filiere"),
                       title = "Sites exposés aux fuites de carbone") {
  by <- match.arg(by)
  if (is.null(sites[[flag]])) stop("unknown column ", flag, call. = FALSE)
  d <- data.frame(group = as.character(sites[[by]]), value = flag_label(sites[[flag]]))
  d <- d[!is.na(d$group), , drop = FALSE]
  agg <- as.data.frame(table(group = d$group, value = d$value), stringsAsFactors = FALSE)
  agg <- agg[agg$Freq > 0, , drop = FALSE]
  levels <- if (by == "perimeter") {
    rev(intersect(PERIMETERS, agg$group))
  } else {
    names(sort(tapply(agg$Freq, agg$group, sum)))
  }
  agg$tooltip <- sprintf("%s\n%s : %d sites", agg$group, agg$value, agg$Freq)
  agg$group <- factor(agg$group, levels = levels)
  agg$value <- factor(agg$value, levels = names(FLAG_COLORS))
  ggplot2::ggplot(agg, ggplot2::aes(x = .data$Freq, y = .data$group, fill = .data$value)) +
    ggiraph::geom_col_interactive(ggplot2::aes(tooltip = .data$tooltip),
                                  position = ggplot2::position_stack(reverse = TRUE)) +
    ggplot2::scale_fill_manual(NULL, values = FLAG_COLORS) +
    ggplot2::labs(title = title, x = "Nombre de sites", y = NULL) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Emission series of one site (EU ETS and IREP)
#'
#' One axis (kt CO2e), the two declarations side by side, labelled at their
#' last point. The gap between them is mostly the biomass CO2, counted in the
#' IREP total but zero-rated in the EU ETS: the caption gives it when known.
#' @param series result of [site_emissions()]
#' @param title chart title
#' @param target 2030 target of the site's contract in tonnes ([site_contract_target()]), or NA
#' @param target_pct the reduction it stands for, for the label
#' @return ggplot, or NULL without data
#' @export
chart_site_emissions <- function(series, title = "Émissions de CO2 du site", target = NA_real_,
                                 target_pct = NA_real_) {
  shown <- SITE_EMISSION_SOURCES[c("eu_ets", "irep_co2_total")]
  colors <- stats::setNames(c(SERIES_COLOR, "#b8432a"), shown)
  d <- series[series$source %in% c("eu_ets", "irep_co2_total"), , drop = FALSE]
  if (nrow(d) == 0) return(NULL)
  d$serie <- factor(SITE_EMISSION_SOURCES[d$source], levels = names(colors))
  d$tooltip <- sprintf("%s\n%d : %s", d$serie, d$year, format_tonnes(d$value_t))
  last <- do.call(rbind, lapply(split(d, d$serie, drop = TRUE), function(x) x[which.max(x$year), ]))
  last$label <- sub(",.*$", "", as.character(last$serie))
  bio <- series[series$source == "irep_co2_biomass", , drop = FALSE]
  bio <- bio[bio$year == max(c(bio$year, -Inf)), , drop = FALSE]
  caption <- paste0(
    "Sources : EU ETS (émissions vérifiées), IREP (déclarations annuelles).",
    if (nrow(bio)) sprintf(paste0("\nL'IREP compte le CO2 biomasse (%s en %d), ",
                                  "compté à zéro dans l'EU ETS."),
                           format_tonnes(bio$value_t), bio$year) else ""
  )
  g <- ggplot2::ggplot(d, ggplot2::aes(x = .data$year, y = .data$value_t / 1e3,
                                       colour = .data$serie))
  if (length(target) == 1 && is.finite(target) && target > 0) {
    from <- last[1, ]  # latest point of the first series (EU ETS when present)
    goal <- data.frame(year = 2030, value_t = target, from_year = from$year,
                       from_t = from$value_t,
                       label = paste0("Objectif 2030 du contrat",
                                      if (is.finite(target_pct)) {
                                        paste0(" (", signed_pct(target_pct), ")")
                                      }))
    goal$tooltip <- paste0(goal$label, " : ", format_tonnes(target))
    g <- g +
      ggplot2::geom_segment(ggplot2::aes(x = .data$from_year, y = .data$from_t / 1e3,
                                         xend = .data$year, yend = .data$value_t / 1e3),
                            data = goal, colour = TARGET_COLOR, linetype = "dashed",
                            linewidth = 0.6, inherit.aes = FALSE) +
      ggiraph::geom_point_interactive(
        ggplot2::aes(x = .data$year, y = .data$value_t / 1e3, tooltip = .data$tooltip,
                     data_id = "target"),
        data = goal, shape = 21, fill = "white", colour = TARGET_COLOR, size = 3, stroke = 1.2,
        inherit.aes = FALSE
      ) +
      ggplot2::geom_text(ggplot2::aes(x = .data$year, y = .data$value_t / 1e3,
                                      label = .data$label),
                         data = goal, colour = "grey25", size = 3.2, hjust = 0.9, vjust = 2.2,
                         inherit.aes = FALSE)
  }
  g +
    ggplot2::geom_line(linewidth = 0.9) +
    ggiraph::geom_point_interactive(ggplot2::aes(tooltip = .data$tooltip,
                                                 data_id = paste(.data$source, .data$year)),
                                    size = 1.6) +
    ggplot2::geom_text(ggplot2::aes(label = .data$label), data = last, hjust = 0, nudge_x = 0.4,
                       size = 3.4, show.legend = FALSE) +
    ggplot2::scale_colour_manual(NULL, values = colors) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0.02, 0.12))) +
    ggplot2::expand_limits(y = 0) +
    ggplot2::labs(title = title, x = NULL, y = "kt CO2e", caption = caption) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}
