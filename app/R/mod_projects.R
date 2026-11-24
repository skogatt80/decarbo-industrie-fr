# Projets (private overlay only): the roadmap projects of the internal register.
# Key figures, GHG impact and cost per tonne, abatement cost, financing, energy
# and lever charts, the register (link to the site sheet) and the sites to
# prioritise. Filters: filière, status, company.

UNKNOWN_STATUS <- "Non renseigné"

mod_projects_ui <- function(id) {
  ns <- NS(id)
  statuses <- c(names(PROJECT_STATUS_PROBABILITY), UNKNOWN_STATUS)
  tagList(
    htmltools::div(
      class = "toolbar",
      selectizeInput(ns("filiere"), "Filières", choices = NULL, multiple = TRUE, width = "280px",
                     options = list(placeholder = "Toutes")),
      selectizeInput(ns("status"), "Statuts", choices = statuses, selected = statuses,
                     multiple = TRUE, width = "420px"),
      selectizeInput(ns("company"), "Entreprises", choices = NULL, multiple = TRUE,
                     width = "280px", options = list(placeholder = "Toutes"))
    ),
    uiOutput(ns("kpis")),
    bslib::layout_columns(
      col_widths = c(6, 6),
      bslib::card(bslib::card_header("Impact GES envisagé"), uiOutput(ns("impact"))),
      bslib::card(bslib::card_header("Coût à la tonne évitée"), uiOutput(ns("cost")))
    ),
    bslib::navset_card_underline(
      full_screen = TRUE,
      bslib::nav_panel("Coût privé", chart_block(ns("private_cost"), "500px")),
      bslib::nav_panel("Coût pour l'État", chart_block(ns("public_cost"), "500px")),
      bslib::nav_panel(
        "Financement",
        chart_block(ns("financing"), "460px",
                    htmltools::div(class = "segmented",
                                   radioButtons(ns("financing_by"), NULL,
                                                c("Par filière" = "filiere",
                                                  "Par bassin" = "basin"), inline = TRUE)))
      ),
      bslib::nav_panel("Mix énergétique", chart_block(ns("energy"), "460px")),
      bslib::nav_panel("Leviers", chart_block(ns("levers"), "460px"))
    ),
    bslib::navset_card_underline(
      full_screen = TRUE,
      bslib::nav_panel("Registre des projets", reactable::reactableOutput(ns("register"))),
      bslib::nav_panel("Priorisation des sites", reactable::reactableOutput(ns("priorities")))
    )
  )
}

# Status of each project for the filter, unknown ones included.
status_label <- function(status) {
  out <- as.character(status)
  out[is.na(out)] <- UNKNOWN_STATUS
  out
}

eur_per_t <- function(x, unit = "par t/an") {
  if (length(x) == 0 || is.na(x)) return("n.d.")
  paste(formatC(round(x), format = "d", big.mark = " "), "€", unit)
}

mod_projects_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    in_territory <- reactive({
      prepare_projects(territory_projects(data, ctx$sites(), ctx$terr()), data$sites)
    })
    observeEvent(in_territory(), {
      p <- in_territory()
      keep <- function(choices, current) intersect(current, choices)
      filieres <- sort(unique(p$filiere))
      companies <- sort(unique(p$company[!is.na(p$company) & nzchar(trimws(p$company))]))
      updateSelectizeInput(session, "filiere", choices = filieres,
                           selected = keep(filieres, isolate(input$filiere)))
      updateSelectizeInput(session, "company", choices = companies,
                           selected = keep(companies, isolate(input$company)))
    })
    projects <- reactive({
      p <- in_territory()
      keep <- status_label(p$status) %in% input$status
      if (length(input$filiere)) keep <- keep & p$filiere %in% input$filiere
      if (length(input$company)) keep <- keep & p$company %in% input$company
      p[keep, , drop = FALSE]
    })
    indicators <- reactive(project_indicators(projects()))

    output$kpis <- renderUI({
      k <- indicators()
      validate(need(k$n_projects > 0, "Aucun projet pour ce territoire et ces filtres."))
      epr <- formatC(k$epr_units, format = "f", digits = 1, decimal.mark = ",")
      g <- k$groups
      stats_row(
        stat("Puissance électrique appelée", paste(fmt_int(round(k$electric_power_mw)), "MW"),
             sprintf("soit %s tranche(s) d'EPR de %s MW", epr, fmt_int(EPR_MW))),
        stat("Projets à raccorder", fmt_int(k$n_grid_connection),
             "besoin de raccordement électrique déclaré"),
        stat("Économies d'eau", paste(fmt_int(round(k$water_savings_m3)), "m³/an"),
             if (k$water_extra_m3 > 0) {
               sprintf("et %s m³/an de consommation en plus", fmt_int(round(k$water_extra_m3)))
             }),
        stat("CAPEX engagés", format_eur(g$engaged$capex),
             sprintf("%s : mis en service, certains ou lauréats", plural(g$engaged$n, "projet"))),
        stat("CAPEX à confirmer", format_eur(g$to_confirm$capex),
             sprintf("%s potentiels ou à risque", plural(g$to_confirm$n, "projet")))
      )
    })

    output$impact <- renderUI({
      k <- indicators()
      req(k$n_projects > 0)
      s <- ctx$sites()
      recent <- sum(s$ges[s$active %in% TRUE], na.rm = TRUE)
      share <- if (recent > 0) {
        sprintf("soit %s %% des émissions actuelles des sites du territoire",
                formatC(100 * k$abatement_weighted_t / recent, format = "f", digits = 1,
                        decimal.mark = ","))
      }
      stats_row(
        stat("Baisse pondérée par la probabilité de mise en service",
             paste(format_tonnes(k$abatement_weighted_t), "/ an"), share),
        stat("Fourchette", sprintf("%s à %s / an", format_tonnes(k$abatement_low_t),
                                   format_tonnes(k$abatement_high_t)),
             "projets certains ou mis en service ; tous projets actifs"),
        stat("Projets au-dessus du seuil DECARB IND", fmt_int(k$n_above_aap_minimum),
             sprintf("abattement d'au moins %s t/an", fmt_int(AAP_MIN_ABATEMENT_T)))
      )
    })

    output$cost <- renderUI({
      k <- indicators()
      req(k$n_projects > 0)
      g <- k$groups
      aap <- aap_position(k$public_cost_laureates_20y)
      stats_row(
        stat("Engagés", eur_per_t(g$engaged$private_cost),
             sprintf("coût privé ; public : %s", eur_per_t(g$engaged$public_cost))),
        stat("À confirmer", eur_per_t(g$to_confirm$private_cost),
             "coût privé (aucun lauréat dans ce groupe)"),
        stat("Coût public des lauréats",
             eur_per_t(k$public_cost_laureates_20y, "par t sur 20 ans"),
             sprintf("%s ; aide / (abattement × 20 ans), seuils %d et %d €/t",
                     plural(k$n_laureates, "lauréat"), DECARB_IND_MEDIAN_EUR_T,
                     DECARB_FLASH_CAP_EUR_T),
             if (!is.null(aap)) {
               status(switch(aap$level, median = "ahead", eligible = "near", "behind"), aap$label)
             })
      )
    })

    project_chart <- function(id, build, empty, height = 5) {
      render_chart(output, id, function() {
        p <- projects()
        if (nrow(p) == 0) return("Aucun projet pour ce territoire et ces filtres")
        build(p) %||% empty
      }, width = 10.5, height = height)
    }
    project_chart("private_cost", function(p) chart_abatement_cost(p, "private"),
                  "Aucun projet avec un CAPEX et un abattement")
    project_chart("public_cost", function(p) chart_abatement_cost(p, "public"),
                  "Aucun projet lauréat avec un abattement")
    project_chart("financing", function(p) chart_project_financing(p, input$financing_by),
                  "Aucun projet avec un CAPEX", height = 4.6)
    project_chart("energy", chart_project_energy, "Aucune consommation d'énergie renseignée",
                  height = 4.6)
    project_chart("levers", chart_project_levers, "Aucun projet à abattement positif",
                  height = 4.6)

    output$register <- reactable::renderReactable({
      p <- projects()
      req(nrow(p) > 0)
      d <- data.frame(
        sheet = p$site_id, project = p$project_ref, site = p$site, process = p$process,
        status = status_label(p$status), fid_year = p$fid_year,
        commissioning_year = p$commissioning_year, abatement_t = p$abatement_t,
        capex = p$capex, aid_total = p$aid_total, abatement_cost = p$abatement_cost,
        public_cost_20y = p$public_cost_20y
      )
      ids <- p$project_id
      sortable <- function(col) {
        col$sortNALast <- TRUE
        col
      }
      data_table(d, defaultSorted = list(abatement_cost = "asc"), columns = list(
        sheet = reactable::colDef(
          name = "", sortable = FALSE, minWidth = 64, maxWidth = 70,
          cell = function(value, index) {
            if (is.na(value)) "" else sheet_button(value, ids[index], "project")
          }
        ),
        project = reactable::colDef(name = "Projet", minWidth = 70),
        site = reactable::colDef(name = "Site", minWidth = 160),
        process = reactable::colDef(name = "Procédé", minWidth = 140),
        status = reactable::colDef(name = "Statut"),
        fid_year = reactable::colDef(name = "FiD"),
        commissioning_year = reactable::colDef(name = "Mise en service"),
        abatement_t = sortable(number_col("Abattement (t/an)")),
        capex = sortable(number_col("CAPEX (€)")),
        aid_total = number_col("Aides attribuées (€)"),
        abatement_cost = sortable(number_col("Coût privé (€ par t/an)")),
        public_cost_20y = sortable(number_col("€ public / t sur 20 ans", 1))
      ))
    })

    output$priorities <- reactable::renderReactable({
      pr <- site_priorities(ctx$sites(), projects())
      req(nrow(pr) > 0)
      quickwin <- ifelse(is.na(pr$quickwin_cost), "—",
                         ifelse(pr$quickwin_cost < 1, "< 1 € par t/an",
                                vapply(pr$quickwin_cost, eur_per_t, "")))
      d <- data.frame(
        sheet = pr$site_id, name = pr$name, ges = pr$ges, pnc = yes_no(pr$pnc),
        carbon_leakage = yes_no(pr$carbon_leakage), n_projects = pr$n_projects,
        n_laureates = pr$n_laureates, quickwin = quickwin,
        quickwin_process = ifelse(is.na(pr$quickwin_process), "", pr$quickwin_process)
      )
      data_table(d, columns = list(
        sheet = reactable::colDef(name = "", sortable = FALSE, minWidth = 64, maxWidth = 70,
                                  cell = function(value) sheet_button(value)),
        name = reactable::colDef(name = "Site", minWidth = 200),
        ges = number_col("Émissions (t CO2e)"),
        pnc = reactable::colDef(name = "PNC"),
        carbon_leakage = reactable::colDef(name = "Fuites de carbone"),
        n_projects = reactable::colDef(name = "Projets actifs"),
        n_laureates = reactable::colDef(name = "Projets lauréats"),
        quickwin = reactable::colDef(name = "Coût privé le plus bas", sortable = FALSE),
        quickwin_process = reactable::colDef(name = "Procédé correspondant", minWidth = 140)
      ))
    })
  })
}
