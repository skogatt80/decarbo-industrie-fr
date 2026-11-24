# Site sheet (fiche entreprise, site et projet), a modal opened from the map
# popups, the table of sites or a direct link ?site=<id>. Three tabs as in the
# original dashboard: the selected project, the company and site (overview map,
# key facts, emission chart), the other projects of the site. Public projects
# (ADEME, Innovation Fund) are always shown; internal ones only with the private
# overlay, and never its personal columns.

# Colour of each family of facts (border and icon only, the text stays in ink).
# (literal values: this file is sourced before theme.R)
FACT_COLORS <- c(identity = "#0f4c75", date = "#55606a", money = "#9a6a00", emissions = "#23794a",
                 technical = "#3570b8", admin = "#6b4c9a", regulatory = "#b8432a")

# INSEE headcount bands of SIRENE (tranche d'effectifs).
EMPLOYEE_BANDS <- c("00" = "0 salarié", "01" = "1 ou 2", "02" = "3 à 5", "03" = "6 à 9",
                    "11" = "10 à 19", "12" = "20 à 49", "21" = "50 à 99", "22" = "100 à 199",
                    "31" = "200 à 249", "32" = "250 à 499", "41" = "500 à 999",
                    "42" = "1 000 à 1 999", "51" = "2 000 à 4 999", "52" = "5 000 à 9 999",
                    "53" = "10 000 et plus")

# One small card: icon, label, value. NULL when the value is blank.
fact <- function(label, value, icon, family = "identity", num = FALSE) {
  if (is.null(value) || length(value) == 0) return(NULL)
  is_tag <- inherits(value, c("shiny.tag", "shiny.tag.list", "html"))
  if (!is_tag && all(is_blank(value))) return(NULL)
  htmltools::div(
    class = "fact", style = sprintf("--fact-color:%s", FACT_COLORS[[family]]),
    htmltools::div(class = "fact-label", bsicons::bs_icon(icon), label),
    htmltools::div(class = if (num) "fact-value num" else "fact-value", value)
  )
}

fact_grid <- function(...) {
  items <- Filter(Negate(is.null), list(...))
  if (length(items) == 0) return(NULL)
  htmltools::div(class = "fiche-grid", items)
}

pct_label <- function(x) if (is.na(x)) NA else paste0(format_pct_fr(x), " %")
format_pct_fr <- function(x) sub("-", "−", formatC(x, format = "f", digits = 0))
num_label <- function(x, unit) {
  if (is.null(x) || is.na(x)) return(NA)
  paste(formatC(x, format = "f", digits = 0, big.mark = " "), unit)
}
siret_label <- function(x) {
  if (is_blank(x)) return(NA)
  sub("^(\\d{3})(\\d{3})(\\d{3})(\\d{5})$", "\\1 \\2 \\3 \\4", x)
}

# "DECARB IND — Lauréat (40,0 M€)"
aid_label <- function(name, status, amount) {
  if (all(is_blank(c(name, status))) && (is.na(amount) || amount == 0)) return(NA)
  paste0(if (is_blank(name)) "n.d." else name, " — ", if (is_blank(status)) "n.d." else status,
         if (!is.na(amount) && amount > 0) paste0(" (", format_eur(amount), ")") else "")
}

energy_label <- function(p) {
  carriers <- c("Électricité" = "electricity", "Biomasse" = "biomass", "CSR" = "srf",
                "Hydrogène" = "hydrogen", "Biogaz" = "biogas", "Gaz naturel" = "natural_gas",
                "Coke" = "coke", "Fioul" = "fuel_oil")
  v <- vapply(carriers, function(col) as.numeric(p[[col]] %||% NA), numeric(1))
  v <- v[!is.na(v) & v != 0]
  if (length(v) == 0) return(NA)
  htmltools::HTML(paste(htmltools::htmlEscape(paste0(
    names(v), " : ", formatC(v, format = "f", digits = 0, big.mark = " "), " MWh/an"
  )), collapse = "<br>"))
}

# Cards of the selected project, by source.
project_detail <- function(p) {
  if (is.null(p) || nrow(p) == 0) {
    return(htmltools::p(class = "fiche-empty", "Aucun projet recensé pour ce site."))
  }
  head <- htmltools::div(class = "fiche-section-title",
                         sprintf("%s · %s", p$source, p$status %||% ""))
  cards <- switch(
    p$source,
    "ADEME" = fact_grid(
      fact("Dispositif", p$scheme, "bank", "admin"),
      fact("Levier", p$lever, "gear-fill", "technical"),
      fact("Famille d'aide", p$aid_family, "tags-fill", "admin"),
      fact("Montant de l'aide", format_eur(p$amount_eur), "cash-stack", "money", num = TRUE),
      fact("Date de la convention", p$date, "calendar-check", "date", num = TRUE),
      fact("Nature", if (isTRUE(p$is_study)) "Étude de faisabilité" else "Investissement",
           "info-circle-fill", "identity")
    ),
    "Innovation Fund" = fact_grid(
      fact("Projet", ifelse(grepl(p$acronym, p$title, fixed = TRUE), p$title,
                            paste(p$acronym, "·", p$title)), "gear-fill", "identity"),
      fact("Secteur", p$lever, "tags-fill", "technical"),
      fact("Subvention UE", format_eur(p$amount_eur), "globe", "money", num = TRUE),
      fact("Émissions évitées attendues (10 ans)", format_tonnes(p$avoided_10y_t), "cloud-fill",
           "emissions", num = TRUE),
      fact("Début", p$date, "calendar-event", "date", num = TRUE),
      fact("Participants", p$participants, "people-fill", "admin"),
      fact("Appel", p$scheme, "file-earmark-text-fill", "admin")
    ),
    {
      aap <- aap_position(p$public_cost_20y)
      power <- if (!is.na(p$electric_power_mw)) paste0(" (", p$electric_power_mw, " MW)")
      grid <- c("TRUE" = paste0("Oui", power), "FALSE" = "Non")[as.character(p$grid_connection)]
      fact_grid(
        fact("N° de projet", p$project_ref, "hash", "identity", num = TRUE),
        fact("Procédé", p$process, "gear-fill", "identity"),
        fact("Statut MES", p$status, "flag-fill", "identity"),
        fact("Probabilité MES", pct_label(100 * p$probability), "percent", "identity", num = TRUE),
        fact("Année FiD", p$fid_year, "calendar-event", "date", num = TRUE),
        fact("Année MES prévue", p$commissioning_year, "calendar-check", "date", num = TRUE),
        fact("CAPEX", format_eur(p$capex), "cash-stack", "money", num = TRUE),
        fact("Émissions abattues", num_label(p$abatement_t, "tCO2e/an"), "cloud-fill",
             "emissions", num = TRUE),
        fact("Coût privé", num_label(p$abatement_cost, "€ par t/an"), "wallet2", "money",
             num = TRUE),
        fact("Coût public sur 20 ans", num_label(p$public_cost_20y, "€/t"), "bank", "money",
             num = TRUE),
        fact("Efficacité de l'aide (seuils ADEME)", aap$label %||% NA, "bullseye", "admin"),
        fact("Raccordement électrique", grid, "plug-fill", "technical"),
        fact("Consommation d'eau", num_label(p$water_m3, "m³/an"), "droplet-fill", "technical",
             num = TRUE),
        fact("Énergie", energy_label(p), "lightning-charge-fill", "technical"),
        fact("Aide FR", aid_label(p$aid_fr_name, p$aid_fr_status, p$aid_fr), "flag", "money"),
        fact("Aide UE", aid_label(p$aid_eu_name, p$aid_eu_status, p$aid_eu), "globe", "money"),
        fact("Aide autre", aid_label(p$aid_other_name, p$aid_other_status, p$aid_other),
             "piggy-bank-fill", "money"),
        fact("Convention ADEME", p$ademe_agreement, "file-earmark-text-fill", "admin", num = TRUE),
        fact("Dernière mise à jour", format(as.Date(p$last_update %||% NA), "%d/%m/%Y"),
             "clock-history", "date", num = TRUE)
      )
    }
  )
  text <- function(label, value) {
    if (is_blank(value %||% NA)) return(NULL)
    htmltools::div(class = "fiche-text", htmltools::div(class = "fiche-section-title", label),
                   htmltools::p(value))
  }
  htmltools::tagList(
    htmltools::h3(class = "chart-title", p$title), head, cards,
    if (identical(p$source, "ADEME")) text("Objet de l'aide", p$title),
    text("Description", p$description %||% NA), text("Commentaire", p$comment %||% NA)
  )
}

# Cards of the company and site.
site_facts <- function(s, gpid = NULL) {
  known <- function(x) x[!is_blank(x)]
  activity <- paste(known(c(s$naf %||% NA, s$ets_activity %||% NA)), collapse = " · ")
  rank <- s$regional_rank %||% NA
  perimeter <- paste0(as.character(s$perimeter),
                      ifelse(is.na(rank), "", sprintf(" · %se émetteur régional", rank)))
  exposure <- c(if (isTRUE(s$is_ets)) "EU ETS", if (isTRUE(s$carbon_leakage)) "fuite de carbone",
                if (isTRUE(s$pnc)) "plan de neutralité climatique")
  contract <- if (!is.na(s$target_2030_central_pct %||% NA)) {
    target <- sprintf("%s en 2030", pct_label(s$target_2030_central_pct))
    if (!is.na(s$target_2050_ambitious_pct %||% NA)) {
      target <- sprintf("%s · %s en 2050 (ambitieux)", target,
                        pct_label(s$target_2050_ambitious_pct))
    }
    if (is_blank(s$contract %||% NA)) {
      target
    } else {
      htmltools::tagList(target, " · ",
                         htmltools::a(href = s$contract, target = "_blank", rel = "noopener",
                                      "contrat (PDF)"))
    }
  }
  laureate <- gpid_for_contract(gpid, s$contract %||% NA)
  gpid_aid <- if (!is.null(laureate)) {
    paste0(laureate$laureate, " : ", laureate$aid_meur, " M€",
           if (!is_blank(laureate$note)) paste0(" (", laureate$note, ")"))
  }
  headcount <- if (!is.na(s$headcount %||% NA)) num_label(s$headcount, "salariés") else
    unname(EMPLOYEE_BANDS[as.character(s$employee_band %||% NA)])
  fact_grid(
    fact("Entreprise", s$company, "building", "identity"),
    fact("SIRET", siret_label(s$siret), "hash", "identity", num = TRUE),
    fact("Commune", paste0(title_case(s$commune), " (", s$department, ")"), "geo-alt-fill",
         "date"),
    fact("Activité", activity, "briefcase-fill", "technical"),
    fact("Filière", s$filiere, "tags-fill", "identity"),
    fact("Périmètre", perimeter, "bullseye", "identity"),
    fact("Effectif", headcount, "people-fill", "technical"),
    fact("Statut", if (isTRUE(s$active)) "Actif" else if (isFALSE(s$active)) "Inactif" else NA,
         "toggle-on", "identity"),
    fact("Exposition réglementaire", paste(exposure, collapse = " · "),
         "exclamation-triangle-fill", "regulatory"),
    fact("Situation du site", s$site_situation %||% NA, "info-circle-fill", "date"),
    fact("Dernières émissions",
         ifelse(is.na(s$ges), NA, paste0(format_tonnes(s$ges), " CO2e (", s$ges_year, ")")),
         "cloud-fill", "emissions", num = TRUE),
    fact("Contrat TOP 50", contract, "file-earmark-text-fill", "regulatory"),
    fact("Lauréat AO GPID 2025", gpid_aid, "award-fill", "money"),
    fact("Aides ADEME rattachées",
         if (!is.na(s$aid_eur %||% NA)) {
           sprintf("%s (%s)", format_eur(s$aid_eur), plural(s$n_aids %||% 0, "aide"))
         },
         "cash-stack", "money", num = TRUE)
  )
}

# Overview map of the site (zoom 13, labelled marker).
sheet_map <- function(s) {
  m <- leaflet::leaflet(options = leaflet::leafletOptions(zoomControl = TRUE,
                                                          attributionControl = FALSE))
  m <- leaflet::addTiles(m, urlTemplate = IGN_TILES)
  if (is.na(s$lon) || is.na(s$lat)) return(leaflet::setView(m, 2.5, 46.6, 5))
  m <- leaflet::addCircleMarkers(
    m, lng = s$lon, lat = s$lat, radius = 9, color = "white", weight = 2, fillOpacity = 0.95,
    fillColor = colors_for(as.character(s$perimeter), PERIMETER_COLORS)[[1]],
    label = s$name, labelOptions = leaflet::labelOptions(noHide = TRUE, direction = "right",
                                                         textOnly = TRUE,
                                                         className = "dc-map-label",
                                                         offset = c(10, 0))
  )
  leaflet::setView(m, s$lon, s$lat, 13)
}

project_buttons <- function(projects, selected, input_id) {
  if (nrow(projects) == 0) return(htmltools::p(class = "fiche-empty", "Aucun projet recensé."))
  colors <- c("Interne" = INK, "Innovation Fund" = "#3570b8", "ADEME" = "#c05f35")
  htmltools::div(class = "fiche-projects", lapply(seq_len(nrow(projects)), function(i) {
    p <- projects[i, , drop = FALSE]
    meta <- paste(Filter(function(x) !is_blank(x), c(
      p$source, p$status, if (!is.na(p$amount_eur) && p$amount_eur > 0) format_eur(p$amount_eur),
      p$year
    )), collapse = " · ")
    js <- sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'})", input_id, p$project_id)
    htmltools::tags$button(
      type = "button", class = if (identical(p$project_id, selected)) "active", onclick = js,
      htmltools::tags$i(style = sprintf("background:%s", colors[[p$source]])),
      htmltools::span(class = "t", p$title), htmltools::span(class = "m", meta)
    )
  }))
}

sheet_modal <- function(ns, s, n_projects, tab) {
  same <- is_blank(s$company) || normalize_text(s$company) == normalize_text(s$name)
  sub <- paste(c(if (!same) s$company, paste0(title_case(s$commune), " (", s$department, ")")),
               collapse = " · ")
  modalDialog(
    title = htmltools::div(htmltools::div(s$name), htmltools::div(class = "fiche-sub", sub)),
    size = "xl", easyClose = TRUE, footer = modalButton("Fermer"),
    bslib::navset_underline(
      id = ns("tab"), selected = tab,
      bslib::nav_panel(sprintf("Projets (%d)", n_projects), value = "project",
                       uiOutput(ns("project"))),
      bslib::nav_panel(
        "Entreprise & site", value = "site",
        htmltools::div(class = "fiche-layout",
                       uiOutput(ns("site_facts")),
                       htmltools::div(class = "fiche-map",
                                      leaflet::leafletOutput(ns("map"), height = 260))),
        chart_block(ns("chart"), height = "300px")
      ),
      bslib::nav_panel(sprintf("Autres projets du site (%d)", max(n_projects - 1L, 0L)),
                       value = "others", uiOutput(ns("others")))
    )
  )
}

mod_sheet_server <- function(id, data) {
  moduleServer(id, function(input, output, session) {
    current <- reactiveVal(NULL)
    site <- reactive({
      req(current())
      data$sites[data$sites$site_id %in% current()$site, , drop = FALSE][1, ]
    })
    projects <- reactive({
      req(current())
      data$projects[data$projects$site_id %in% current()$site, , drop = FALSE]
    })
    selected <- reactive({
      p <- projects()
      p[p$project_id %in% current()$project, , drop = FALSE]
    })

    show <- function(site_id, project_id = NULL, tab = NULL) {
      site_id <- as.character(site_id %||% "")
      if (!site_id %in% data$sites$site_id) return(invisible(FALSE))
      p <- data$projects[data$projects$site_id %in% site_id, , drop = FALSE]
      if (is_blank(project_id %||% NA) || !project_id %in% p$project_id) {
        project_id <- if (nrow(p)) p$project_id[1] else NA_character_
      }
      if (!isTRUE(tab %in% c("project", "site", "others"))) {
        tab <- if (nrow(p)) "project" else "site"
      }
      current(list(site = site_id, project = project_id))
      s <- data$sites[data$sites$site_id == site_id, , drop = FALSE][1, ]
      showModal(sheet_modal(session$ns, s, nrow(p), tab))
      invisible(TRUE)
    }

    # A project picked in the list of the other projects.
    observeEvent(input$project, {
      req(input$project %in% projects()$project_id)
      current(utils::modifyList(current(), list(project = input$project)))
      bslib::nav_select("tab", "project")
    })

    output$project <- renderUI(project_detail(selected()))
    output$others <- renderUI({
      p <- projects()
      project_buttons(p[!p$project_id %in% current()$project, , drop = FALSE],
                      current()$project, session$ns("project"))
    })
    output$site_facts <- renderUI(site_facts(site(), data$gpid))
    output$map <- leaflet::renderLeaflet(sheet_map(site()))
    render_chart(output, "chart", function() {
      s <- site()
      g <- chart_site_emissions(site_emissions(data$tables$emissions, current()$site),
                                target = s$target_2030_t %||% NA_real_,
                                target_pct = s$target_2030_central_pct %||% NA_real_)
      g %||% "Pas d'émissions déclarées pour ce site"
    }, width = 10, height = 3.2)

    list(show = show, current = current)
  })
}
