# Aides et projets: ADEME aids attributed to the sites, Innovation Fund and,
# with the private overlay, the internal project register.

mod_aids_ui <- function(id, data) {
  ns <- NS(id)
  tagList(
    bslib::layout_columns(
      col_widths = c(3, 9),
      htmltools::div(class = "rail", uiOutput(ns("kpis"))),
      bslib::navset_card_underline(
        full_screen = TRUE,
        bslib::nav_panel("Par levier", chart_block(ns("by_lever"), "480px")),
        bslib::nav_panel("Par famille", chart_block(ns("by_family"), "480px")),
        bslib::nav_panel("Liste des aides", reactable::reactableOutput(ns("aids_table"))),
        bslib::nav_panel("Innovation Fund", reactable::reactableOutput(ns("if_table")))
      )
    ),
    if (!is.null(data$private)) {
      bslib::card(
        full_screen = TRUE,
        bslib::card_header("Projets des feuilles de route (données internes)"),
        uiOutput(ns("project_kpis")),
        reactable::reactableOutput(ns("projects_table"))
      )
    }
  )
}

mod_aids_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    links <- reactive({
      sa <- data$tables$site_aids
      sa[sa$site_id %in% ctx$sites()$site_id, , drop = FALSE]
    })
    aids <- reactive({
      d <- merge(links(), data$tables$ademe_aids[, c("aid_id", "agreement_date", "beneficiary",
                                                     "purpose", "amount_eur", "aid_family",
                                                     "lever")], by = "aid_id")
      d$site <- data$sites$name[match(d$site_id, data$sites$site_id)]
      d[order(d$agreement_date, decreasing = TRUE), , drop = FALSE]
    })
    # Aids of the companies of the territory that could not be placed on a site.
    company_level <- reactive({
      sa <- data$tables$site_aids
      sum(is.na(sa$site_id) & sa$siren %in% siren_of(ctx$sites()$siret))
    })
    innovation <- reactive({
      p <- data$tables$innovation_fund_projects
      keep <- p$site_id %in% ctx$sites()$site_id
      if (ctx$terr()$level == "france") keep <- rep(TRUE, nrow(p))
      p <- p[keep, , drop = FALSE]
      p$site <- data$sites$name[match(p$site_id, data$sites$site_id)]
      p
    })

    output$kpis <- renderUI({
      s <- ctx$sites()
      validate(need(nrow(s) > 0, "Aucun site dans ce territoire."))
      a <- aids()
      p <- innovation()
      counted <- as.logical(p$in_country_totals) %in% TRUE
      stats_rail(
        stat("Aides ADEME rattachées aux sites", fmt_meur(sum(a$amount_eur, na.rm = TRUE)),
             sprintf("%s aides ; %s autres restent au niveau de l'entreprise",
                     fmt_int(nrow(a)), fmt_int(company_level()))),
        stat("Dont décarbonation", fmt_meur(sum(s$aid_decarb_eur, na.rm = TRUE)),
             "Décarbonation, chaleur fatale, biomasse, chaleurs renouvelables, CSR, hydrogène"),
        stat("Innovation Fund", paste(formatC(sum(p$grant_meur[counted], na.rm = TRUE),
                                              format = "f", digits = 1, decimal.mark = ","), "M€"),
             sprintf("%s projets", fmt_int(nrow(p))))
      )
    })

    aid_chart <- function(id, by) {
      render_chart(output, id, function() {
        if (nrow(links()) == 0) return("Aucune aide rattachée à un site")
        chart_aids(data$tables$ademe_aids, links(), ctx$sites(), by = by)
      }, width = 10.5, height = 4.8)
    }
    aid_chart("by_lever", "lever")
    aid_chart("by_family", "aid_family")

    output$aids_table <- reactable::renderReactable({
      d <- aids()[, c("agreement_date", "beneficiary", "site", "purpose", "amount_eur",
                      "aid_family", "lever", "method")]
      data_table(d, columns = list(
        agreement_date = reactable::colDef(name = "Date"),
        beneficiary = reactable::colDef(name = "Bénéficiaire", minWidth = 150),
        site = reactable::colDef(name = "Site", minWidth = 150),
        purpose = reactable::colDef(name = "Objet", minWidth = 300),
        amount_eur = number_col("Montant (€)"),
        aid_family = reactable::colDef(name = "Famille"),
        lever = reactable::colDef(name = "Levier"),
        method = reactable::colDef(name = "Rattachement")
      ))
    })

    output$if_table <- reactable::renderReactable({
      d <- innovation()[, c("acronym", "title", "sector", "site", "grant_meur",
                            "expected_avoidance_t")]
      data_table(d, columns = list(
        acronym = reactable::colDef(name = "Projet"),
        title = reactable::colDef(name = "Intitulé", minWidth = 250),
        sector = reactable::colDef(name = "Secteur"), site = reactable::colDef(name = "Site"),
        grant_meur = number_col("Subvention (M€)", 1),
        expected_avoidance_t = number_col("Émissions évitées attendues (t, 10 ans)")
      ))
    })

    projects <- reactive(territory_projects(data, ctx$sites(), ctx$terr()))

    output$project_kpis <- renderUI({
      p <- projects()
      req(!is.null(p))
      k <- project_indicators(p)
      if (k$n_projects == 0) return(htmltools::p("Aucun projet interne dans ce territoire."))
      aap <- aap_position(k$public_cost_laureates_20y)
      cost <- if (is.null(aap)) "n.d." else
        paste(formatC(k$public_cost_laureates_20y, format = "f", digits = 1, decimal.mark = ","),
              "€/t")
      stats_row(
        stat("Projets", fmt_int(k$n_projects),
             sprintf("%s engagés, rattachés à un site : %s %%", fmt_int(k$groups$engaged$n),
                     k$match_rate_pct)),
        stat("Abattement pondéré", paste(format_tonnes(k$abatement_weighted_t), "/ an"),
             sprintf("de %s à %s par an selon les statuts", format_tonnes(k$abatement_low_t),
                     format_tonnes(k$abatement_high_t))),
        stat("Coût public des lauréats", cost, "aide / (abattement × 20 ans)",
             if (!is.null(aap)) {
               status(switch(aap$level, median = "ahead", eligible = "near", "behind"), aap$label)
             }),
        stat("Puissance électrique appelée", paste(fmt_int(round(k$electric_power_mw)), "MW"),
             sprintf("%s raccordements à prévoir", fmt_int(k$n_grid_connection)))
      )
    })

    output$projects_table <- reactable::renderReactable({
      p <- projects()
      req(!is.null(p), nrow(p) > 0)
      d <- data.frame(
        project_ref = p$project_ref, site = data$sites$name[match(p$site_id, data$sites$site_id)],
        company = p$company, status = as.character(p$status),
        commissioning_year = p$commissioning_year, abatement_t = p$abatement_t, capex = p$capex,
        aid_total = p$aid_total, public_cost_20y = p$public_cost_20y
      )
      data_table(d, columns = list(
        project_ref = reactable::colDef(name = "Projet"),
        site = reactable::colDef(name = "Site public", minWidth = 150),
        company = reactable::colDef(name = "Entreprise"),
        status = reactable::colDef(name = "Statut"),
        commissioning_year = reactable::colDef(name = "Mise en service"),
        abatement_t = number_col("Abattement (t/an)"), capex = number_col("CAPEX (€)"),
        aid_total = number_col("Aides lauréates (€)"),
        public_cost_20y = number_col("€ public / t sur 20 ans", 1)
      ))
    })
  })
}
