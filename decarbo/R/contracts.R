# TOP 50 ecological transition contracts (DGE, 2023-2024): one row per
# contract, its targets against the emissions observed on its sites, its
# trajectory, the levers it cites and the GPID 2025 aid of its company.
# A target applies to the whole contract scope (sometimes several sites, in
# several regions): the figures always use every site of the contract.

#' Laureates of the 2025 call for tenders « Grands projets industriels de décarbonation »
#'
#' The announcement names companies only, not sites: a laureate is linked to its
#' TOP 50 contracts (`contracts`, PDF file names), never to one site.
#' @param dir folder of the reference tables
#' @return data.frame(laureate, aid_meur, contracts, note, source)
#' @export
gpid_laureates <- function(dir = referentials_dir()) {
  g <- read_referential("gpid_2025", dir)
  g$aid_meur <- as.numeric(g$aid_meur)
  g
}

contract_file <- function(url) sub("^.*/", "", url)

#' GPID 2025 laureate of a TOP 50 contract
#' @param gpid result of [gpid_laureates()]
#' @param contract contract URL (column `contract` of the sites)
#' @return one-row data.frame, or NULL when the contract's company is not a laureate
#' @export
gpid_for_contract <- function(gpid, contract) {
  if (is.null(gpid) || length(contract) != 1 || is_blank(contract)) return(NULL)
  hit <- vapply(strsplit(gpid$contracts, ";", fixed = TRUE),
                function(f) contract_file(contract) %in% f, logical(1))
  if (any(hit)) gpid[which(hit)[1], , drop = FALSE] else NULL
}

#' TOP 50 contracts: targets, observed change and GPID aid
#'
#' Observed change: sum of the contract's sites reporting both years, 2019 (the
#' reference of the national plan) and the latest year; since the contract's
#' base year when it states one (9 contracts out of 32).
#' @param sites prepared sites (every site, not one territory: see above)
#' @param objectives table `top50_objectives`
#' @param contracts contract URLs to keep (default: all)
#' @param dir folder of the reference tables
#' @return data.frame, one row per contract, most ambitious 2030 target first
#' @export
contract_overview <- function(sites, objectives, contracts = NULL, dir = referentials_dir()) {
  s <- sites[!is.na(sites$contract), , drop = FALSE]
  if (!is.null(contracts)) s <- s[s$contract %in% contracts, , drop = FALSE]
  if (nrow(s) == 0) return(NULL)
  top <- read_referential("top50", dir)
  gpid <- gpid_laureates(dir)
  latest <- max(ges_years(sites))
  change <- function(d, from) {
    a <- d[[paste0("ges_", from)]]
    b <- d[[paste0("ges_", latest)]]
    if (is.null(a) || is.null(b)) return(c(NA, 0))
    both <- !is.na(a) & !is.na(b) & a > 0
    if (!any(both)) return(c(NA, 0))
    c(100 * (sum(b[both]) / sum(a[both]) - 1), sum(both))
  }
  rows <- lapply(split(s, s$contract), function(d) {
    url <- d$contract[1]
    o <- objectives[objectives$source %in% url, , drop = FALSE][1, ]
    t <- top[top$source %in% url, , drop = FALSE]
    laureate <- gpid_for_contract(gpid, url)
    since_2019 <- change(d, 2019)
    since_base <- if (is.na(o$base_year)) c(NA, 0) else change(d, o$base_year)
    data.frame(
      contract = url, company = if (nrow(t)) t$company[1] else d$company[1],
      communes = paste(unique(t$commune), collapse = ", "), n_sites = nrow(d),
      scope = o$scope, emissions_perimeter = o$emissions_perimeter,
      base_year = as.integer(o$base_year),
      target_2030_central_pct = as.numeric(o$target_2030_central_pct),
      target_2030_ambitious_pct = as.numeric(o$target_2030_ambitious_pct),
      target_2050_central_pct = as.numeric(o$target_2050_central_pct),
      target_2050_ambitious_pct = as.numeric(o$target_2050_ambitious_pct),
      levers = o$levers, note = o$note, year = latest,
      change_2019_pct = since_2019[1], n_compared_2019 = since_2019[2],
      change_base_pct = since_base[1],
      gpid_meur = if (is.null(laureate)) NA_real_ else laureate$aid_meur,
      gpid_note = if (is.null(laureate)) NA_character_ else laureate$note,
      stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, rows)
  # one company, several contracts: name them by their communes
  twice <- duplicated(out$company) | duplicated(out$company, fromLast = TRUE)
  out$name <- ifelse(twice, paste0(out$company, " (", out$communes, ")"), out$company)
  rownames(out) <- NULL
  out[order(out$target_2030_central_pct, na.last = TRUE), , drop = FALSE]
}

#' Targets of the contracts against the change observed since 2019
#'
#' Per contract: the 2030 target from the central to the ambitious scenario,
#' the central 2050 target and the change observed on its sites since 2019. The
#' dashed line is the national plan for the 50 sites in 2030 (reference 2019).
#' The contract targets refer to their own base year (2015 when stated).
#' @param overview result of [contract_overview()]
#' @param national_2030_pct national plan target in 2030, % change from 2019
#' @return ggplot, or NULL without contract
#' @export
chart_contract_ambition <- function(overview, national_2030_pct = -45) {
  if (is.null(overview) || nrow(overview) == 0) return(NULL)
  d <- overview
  d$name <- factor(d$name, rev(d$name))
  keys <- c(target = "Objectif 2030 (central → ambitieux)", target_2050 = "Objectif 2050 (central)",
            observed = "Observé depuis 2019")
  colours <- stats::setNames(c("#3570b8", "#1a8f78", "#b8432a"), keys)
  shapes <- stats::setNames(c(16, 15, 18), keys)
  pct <- function(x) {
    ifelse(is.na(x), "n.d.", paste0(formatC(x, format = "f", digits = 0, flag = "+"), " %"))
  }
  d$tooltip <- paste0(
    d$name, "\n2030 : ", pct(d$target_2030_central_pct), " (central), ",
    pct(d$target_2030_ambitious_pct), " (ambitieux)\n2050 : ", pct(d$target_2050_central_pct),
    "\nBase : ", ifelse(is.na(d$base_year), "non précisée", d$base_year),
    "\nObservé ", d$year, " / 2019 : ", pct(d$change_2019_pct),
    ifelse(is.na(d$gpid_meur), "", sprintf("\nLauréat AO GPID 2025 : %s M€", d$gpid_meur))
  )
  points <- rbind(
    data.frame(name = d$name, x = d$target_2030_central_pct, key = keys[["target"]],
               tooltip = d$tooltip),
    data.frame(name = d$name, x = d$target_2050_central_pct, key = keys[["target_2050"]],
               tooltip = d$tooltip),
    data.frame(name = d$name, x = d$change_2019_pct, key = keys[["observed"]],
               tooltip = d$tooltip)
  )
  points <- points[!is.na(points$x), , drop = FALSE]
  points$key <- factor(points$key, keys)
  ggplot2::ggplot(d, ggplot2::aes(y = .data$name)) +
    ggplot2::geom_vline(xintercept = 0, colour = "grey60", linewidth = 0.3) +
    ggplot2::geom_vline(xintercept = national_2030_pct, colour = "grey35", linetype = "dashed",
                        linewidth = 0.4) +
    ggplot2::annotate("text", x = national_2030_pct, y = nrow(d) + 1, hjust = -0.03,
                      size = 3, colour = "grey30",
                      label = sprintf("Plan national 2030 : %d %% (réf. 2019)",
                                      national_2030_pct)) +
    ggplot2::geom_segment(ggplot2::aes(x = .data$target_2030_central_pct,
                                       xend = .data$target_2030_ambitious_pct,
                                       yend = .data$name),
                          colour = "#3570b8", linewidth = 2.2, alpha = 0.35, na.rm = TRUE) +
    ggiraph::geom_point_interactive(
      ggplot2::aes(x = .data$x, colour = .data$key, shape = .data$key, tooltip = .data$tooltip,
                   data_id = .data$name),
      data = points, size = 2.6
    ) +
    ggplot2::scale_colour_manual(NULL, values = colours) +
    ggplot2::scale_shape_manual(NULL, values = shapes) +
    ggplot2::scale_y_discrete(expand = ggplot2::expansion(add = c(0.6, 1.4))) +
    ggplot2::labs(
      title = "Objectifs des contrats TOP 50 et baisse observée",
      subtitle = sprintf("%d contrats · objectifs en %% de l'année de base du contrat", nrow(d)),
      x = "Évolution des émissions (%)", y = NULL,
      caption = paste0("Année de base : 2015 pour les contrats qui la précisent, non précisée ",
                       "sinon. Observé : sites du contrat déclarant 2019 et ", d$year[1], ".\n",
                       "Source : contrats de transition écologique (DGE), EU ETS, IREP.")
    ) +
    theme_decarbo() + ggplot2::theme(legend.position = "bottom")
}

#' Emissions of each contract against its 2030 targets (small multiples)
#'
#' Sum of the contract's sites year by year. The 2030 targets (central and
#' ambitious) are drawn only when the contract states its base year and that
#' year is observed; otherwise the facet title gives the target.
#' @param sites prepared sites (every site)
#' @param overview result of [contract_overview()]
#' @param from first year
#' @return ggplot, or NULL without data
#' @export
chart_contract_trajectories <- function(sites, overview, from = 2015) {
  if (is.null(overview) || nrow(overview) == 0) return(NULL)
  years <- ges_years(sites)
  years <- years[years >= from]
  sum_year <- function(d, y) {
    v <- d[[paste0("ges_", y)]]
    if (all(is.na(v))) NA_real_ else sum(v, na.rm = TRUE)
  }
  title <- function(o) {
    target <- if (is.na(o$target_2030_central_pct)) "objectif 2030 n.d." else
      sprintf("%+.0f %% en 2030", o$target_2030_central_pct)
    base <- if (is.na(o$base_year)) " (base non précisée)" else sprintf(" (base %d)", o$base_year)
    paste0(o$name, "\n", target, base)
  }
  series <- list()
  goals <- list()
  for (i in seq_len(nrow(overview))) {
    o <- overview[i, ]
    d <- sites[sites$contract %in% o$contract, , drop = FALSE]
    facet <- title(o)
    v <- vapply(years, function(y) sum_year(d, y), numeric(1))
    series[[i]] <- data.frame(facet = facet, year = years, t = v)
    base <- if (is.na(o$base_year)) NA else sum_year(d, o$base_year)
    if (!is.na(base) && base > 0) {
      goals[[i]] <- data.frame(
        facet = facet, from_year = o$base_year, from_t = base, year = 2030,
        central_t = base * (1 + o$target_2030_central_pct / 100),
        ambitious_t = base * (1 + o$target_2030_ambitious_pct / 100)
      )
    }
  }
  long <- do.call(rbind, series)
  long <- long[!is.na(long$t), , drop = FALSE]
  if (nrow(long) == 0) return(NULL)
  levels <- vapply(seq_len(nrow(overview)), function(i) title(overview[i, ]), "")
  long$facet <- factor(long$facet, levels)
  long$tooltip <- paste0(sub("\n.*", "", long$facet), "\n", long$year, " : ",
                         format_tonnes(long$t))
  g <- ggplot2::ggplot(long, ggplot2::aes(x = .data$year, y = .data$t / 1e3)) +
    ggplot2::geom_line(colour = SERIES_COLOR, linewidth = 0.7) +
    ggiraph::geom_point_interactive(ggplot2::aes(tooltip = .data$tooltip), colour = SERIES_COLOR,
                                    size = 0.9)
  goal <- do.call(rbind, goals)
  if (!is.null(goal)) {
    goal$facet <- factor(goal$facet, levels)
    goal$tooltip <- paste0("Objectif 2030 : ", format_tonnes(goal$central_t), " (central), ",
                           format_tonnes(goal$ambitious_t), " (ambitieux)")
    g <- g +
      ggplot2::geom_segment(ggplot2::aes(x = .data$from_year, y = .data$from_t / 1e3,
                                         xend = .data$year, yend = .data$central_t / 1e3),
                            data = goal, colour = TARGET_COLOR, linetype = "dashed",
                            linewidth = 0.5) +
      ggplot2::geom_linerange(ggplot2::aes(x = .data$year, ymin = .data$ambitious_t / 1e3,
                                           ymax = .data$central_t / 1e3),
                              data = goal, colour = TARGET_COLOR, linewidth = 1.6, alpha = 0.4,
                              inherit.aes = FALSE) +
      ggiraph::geom_point_interactive(
        ggplot2::aes(x = .data$year, y = .data$central_t / 1e3, tooltip = .data$tooltip),
        data = goal, shape = 21, fill = "white", colour = TARGET_COLOR, size = 1.8, stroke = 1,
        inherit.aes = FALSE
      )
  }
  g +
    ggplot2::facet_wrap(~facet, scales = "free_y", ncol = 4) +
    ggplot2::scale_x_continuous(limits = c(from, 2030), breaks = c(from, 2020, 2025, 2030)) +
    ggplot2::expand_limits(y = 0) +
    ggplot2::labs(title = "Émissions des sites de chaque contrat TOP 50",
                  subtitle = paste0("Objectif 2030 tracé quand le contrat précise son année de ",
                                    "base (point creux : central ; trait : jusqu'à l'ambitieux)"),
                  x = NULL, y = "kt CO2e",
                  caption = "Somme des sites du contrat. Sources : EU ETS, IREP, contrats DGE.") +
    theme_decarbo() +
    ggplot2::theme(strip.text = ggplot2::element_text(size = 7.5, hjust = 0),
                   axis.text = ggplot2::element_text(size = 7))
}

#' Lever families cited by each contract
#'
#' The patterns of `referentiels/levers.csv` (the families used for the ADEME
#' aids) applied to the lever text of the contract.
#' @param overview result of [contract_overview()]
#' @param dir folder of the reference tables
#' @return data.frame(name, lever, text), one row per contract and family
#' @export
contract_levers <- function(overview, dir = referentials_dir()) {
  patterns <- read_referential("levers", dir)
  text <- gsub("[[:punct:]]", " ", normalize_text(overview$levers))
  rows <- lapply(seq_len(nrow(patterns)), function(i) {
    hit <- !is.na(text) & grepl(patterns$pattern[i], text, perl = TRUE)
    if (!any(hit)) return(NULL)
    data.frame(name = overview$name[hit], lever = patterns$lever[i],
               text = overview$levers[hit])
  })
  out <- do.call(rbind, rows)
  if (is.null(out)) return(data.frame(name = character(), lever = character(), text = character()))
  out[!duplicated(out[, c("name", "lever")]), , drop = FALSE]
}

#' Number of contracts citing each lever family
#' @param overview result of [contract_overview()]
#' @param dir folder of the reference tables
#' @return ggplot, or NULL without lever
#' @export
chart_contract_levers <- function(overview, dir = referentials_dir()) {
  if (is.null(overview) || nrow(overview) == 0) return(NULL)
  l <- contract_levers(overview, dir)
  if (nrow(l) == 0) return(NULL)
  agg <- data.frame(lever = sort(unique(l$lever)))
  agg$n <- as.vector(table(l$lever)[agg$lever])
  agg$tooltip <- vapply(agg$lever, function(x) {
    paste0(x, " (", sum(l$lever == x), " contrats)\n",
           paste(sort(l$name[l$lever == x]), collapse = "\n"))
  }, "")
  agg$lever <- stats::reorder(agg$lever, agg$n)
  unclassified <- sum(!overview$name %in% l$name)
  ggplot2::ggplot(agg, ggplot2::aes(x = .data$n, y = .data$lever)) +
    ggiraph::geom_col_interactive(ggplot2::aes(tooltip = .data$tooltip, data_id = .data$lever),
                                  fill = SERIES_COLOR, width = 0.7) +
    ggplot2::geom_text(ggplot2::aes(label = .data$n), hjust = -0.4, size = 3.2) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.1))) +
    ggplot2::labs(
      title = "Leviers cités par les contrats TOP 50",
      subtitle = sprintf("Nombre de contrats citant chaque famille de leviers (%d contrats)",
                         nrow(overview)),
      x = "Contrats", y = NULL,
      caption = paste0("Familles des aides ADEME (referentiels/levers.csv) appliquées au texte ",
                       "des contrats.",
                       if (unclassified) sprintf(" %d contrat(s) sans levier reconnu.",
                                                 unclassified) else "")
    ) +
    theme_decarbo()
}
