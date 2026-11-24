# Sources: state of the last ingestion run, reporting coverage,
# how aids were attached, sources and licences, private overlay status.

SOURCES <- data.frame(
  source = c("Registre de l'Union (EU ETS)", "IREP", "Géorisques (ICPE)",
             "SIRENE (API Recherche d'entreprises)", "Aides financières de l'ADEME",
             "Innovation Fund", "Contrats de transition écologique (50 sites)",
             "Plan IGN v2, ADMIN EXPRESS"),
  producer = c("Commission européenne", "Ministère de la Transition écologique",
               "Ministère de la Transition écologique", "INSEE, DINUM", "ADEME",
               "CINEA (Commission européenne)", "Direction générale des Entreprises", "IGN"),
  use = c("Émissions vérifiées et quotas gratuits, 2008-2025",
          "CO2 déclaré des établissements (≥ 10 kt/an)", "Identifiants et attributs ICPE",
          "Entreprise, NAF, tranche d'effectif", "Aides depuis 2021",
          "Projets financés en France (transcrits)", "Objectifs 2030 (transcrits)",
          "Fonds de carte")
)

mod_sources_ui <- function(id, data) {
  ns <- NS(id)
  tagList(
    uiOutput(ns("kpis")),
    bslib::layout_columns(
      col_widths = c(6, 6),
      bslib::card(bslib::card_header("Dernière ingestion"),
                  reactable::reactableOutput(ns("journal"))),
      bslib::card(bslib::card_header("Sites déclarant chaque année (sites actifs)"),
                  reactable::reactableOutput(ns("coverage")))
    ),
    bslib::layout_columns(
      col_widths = c(6, 6),
      bslib::card(bslib::card_header("Rattachement des aides ADEME"),
                  reactable::reactableOutput(ns("methods"))),
      bslib::card(bslib::card_header("Sources"), reactable::reactableOutput(ns("sources")))
    ),
    if (!is.null(data$private)) {
      bslib::card(bslib::card_header("Calque privé (prive/, jamais diffusé)"),
                  uiOutput(ns("private")))
    },
    htmltools::div(
      class = "note",
      htmltools::h2("Méthode"),
      htmltools::p(
        "Un site est identifié par son code AIOT, commun au registre EU ETS, à l'IREP et à",
        "Géorisques. Les émissions sont celles de l'EU ETS (vérifiées) pour les sites soumis au",
        "marché, celles de l'IREP sinon. Une année non déclarée reste manquante : rien n'est",
        "reporté ni extrapolé. Détails : docs/sources.md et docs/data-model.md du dépôt."
      )
    )
  )
}

mod_sources_server <- function(id, data, ctx) {
  moduleServer(id, function(input, output, session) {
    output$kpis <- renderUI({
      s <- ctx$sites()
      j <- data$tables$journal
      # The reference year is complete by construction (active = reported that
      # year): the weakest year says more.
      cov <- coverage(s)
      cov <- cov[!is.na(cov$share), , drop = FALSE]
      weakest <- cov[which.min(cov$share), , drop = FALSE]
      ok <- all(j$status == "ok")
      stats_row(
        stat("Sites du territoire", fmt_int(nrow(s)),
             sprintf("%s soumis à l'EU ETS", fmt_int(sum(s$is_ets %in% TRUE)))),
        stat("Sources à jour", sprintf("%d / %d", sum(j$status == "ok"), nrow(j)),
             paste("Dernier run :", substr(j$run_at[1] %||% "", 1, 10)),
             if (ok) status("ahead", "ingestion complète") else
               status("near", "voir la dernière ingestion")),
        stat("Couverture la plus faible",
             if (nrow(weakest)) paste(round(100 * weakest$share), "%") else "n.d.",
             if (nrow(weakest)) {
               sprintf("des sites actifs ont déclaré leurs émissions en %d", weakest$year)
             })
      )
    })

    output$journal <- reactable::renderReactable({
      data_table(data$tables$journal[, c("source", "status", "rows", "detail")],
                 searchable = FALSE, columns = list(
                   source = reactable::colDef(name = "Source"),
                   status = reactable::colDef(name = "Statut"),
                   rows = number_col("Lignes"),
                   detail = reactable::colDef(name = "Détail", minWidth = 200)
                 ))
    })

    output$coverage <- reactable::renderReactable({
      cov <- coverage(ctx$sites())
      cov$share <- 100 * cov$share
      data_table(cov[order(-cov$year), ], searchable = FALSE, defaultPageSize = 10, columns = list(
        year = reactable::colDef(name = "Année"),
        n_reporting = reactable::colDef(name = "Sites déclarants"),
        n_sites = reactable::colDef(name = "Sites actifs"),
        share = number_col("Part (%)")
      ))
    })

    output$methods <- reactable::renderReactable({
      sa <- data$tables$site_aids
      s <- ctx$sites()
      sa <- sa[sa$site_id %in% s$site_id | (is.na(sa$site_id) & sa$siren %in% siren_of(s$siret)), ]
      labels <- c(siren_commune = "Commune du site citée dans l'objet", siret = "SIRET du site",
                  siren_location = "Établissement aidé situé sur le site (SIRENE)",
                  siren_single_site = "Site unique de l'entreprise",
                  company = "Non rattachée (niveau entreprise)")
      d <- as.data.frame(table(method = sa$method), stringsAsFactors = FALSE)
      d$method <- ifelse(d$method %in% names(labels), labels[d$method], d$method)
      data_table(d, searchable = FALSE, columns = list(
        method = reactable::colDef(name = "Méthode", minWidth = 220),
        Freq = reactable::colDef(name = "Aides")
      ))
    })

    output$sources <- reactable::renderReactable({
      data_table(SOURCES, searchable = FALSE, columns = list(
        source = reactable::colDef(name = "Source", minWidth = 160),
        producer = reactable::colDef(name = "Producteur"),
        use = reactable::colDef(name = "Usage", minWidth = 160)
      ))
    })

    # Counts only: nothing of the internal files is shown here.
    output$private <- renderUI({
      p <- data$private
      req(!is.null(p))
      matched <- sum(!is.na(p$sites$private_perimeter))
      htmltools::p(sprintf(
        "%s sites publics enrichis, %s lignes internes sans site public, %s projets.",
        fmt_int(matched), fmt_int(NROW(p$unmatched_sites)), fmt_int(NROW(p$projects))
      ))
    })
  })
}
