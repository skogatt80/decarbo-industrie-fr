# Territory selector (above every tab): level, then region, department or
# industrial zone; reference SNBC version. Returns the context shared by every
# tab, and `go_to()` for the tabs that move to another territory.

LEVELS <- c("France" = "france", "Région" = "region", "Département" = "department",
            "Zone industrielle" = "zone")

# Choices of a level, limited to the codes that have sites.
territory_choices <- function(data, level) {
  s <- data$sites
  switch(level,
    france = character(0),
    region = {
      codes <- intersect(sort(unique(s$region_code)), names(data$regions))
      out <- stats::setNames(codes, data$regions[codes])
      out[order(names(out))]
    },
    department = {
      codes <- intersect(sort(unique(s$department)), names(data$departments))
      stats::setNames(codes, paste(codes, "-", data$departments[codes]))
    },
    zone = stats::setNames(data$zones$zone_id, data$zones$zone_name)
  )
}

mod_territory_ui <- function(id, data) {
  ns <- NS(id)
  snbc <- c("snbc2", "snbc3")
  labels <- vapply(data$trajectories[snbc], function(t) sub(" — industrie", "", t$label),
                   character(1))
  htmltools::div(
    class = "context-bar",
    htmltools::div(class = "context-title", uiOutput(ns("title"))),
    htmltools::div(
      class = "context-controls",
      htmltools::div(class = "segmented",
                     radioButtons(ns("level"), "Territoire", LEVELS, inline = TRUE)),
      conditionalPanel("input.level != 'france'", ns = ns,
                       selectizeInput(ns("code"), "Nom", choices = NULL)),
      htmltools::div(class = "segmented",
                     radioButtons(ns("snbc"), "Référence nationale",
                                  stats::setNames(snbc, labels), inline = TRUE))
    )
  )
}

mod_territory_server <- function(id, data) {
  moduleServer(id, function(input, output, session) {
    # code to select once the choices of a new level are sent (see go_to())
    pending <- reactiveVal(NULL)
    observeEvent(input$level, {
      choices <- territory_choices(data, input$level)
      selected <- if (isTRUE(pending() %in% choices)) pending()
      pending(NULL)
      updateSelectizeInput(session, "code", choices = choices, selected = selected)
    })
    go_to <- function(level, code) {
      if (identical(isolate(input$level), level)) {
        updateSelectizeInput(session, "code", selected = code)
      } else {
        pending(code)
        updateRadioButtons(session, "level", selected = level)
      }
    }
    terr <- reactive({
      level <- input$level %||% "france"
      if (level == "france") return(territory("france"))
      req(input$code %in% territory_choices(data, level))
      territory(level, input$code)
    })
    sites <- reactive(data$sites[in_territory(data$sites, terr()), , drop = FALSE])
    snbc <- reactive(input$snbc %||% "snbc2")
    output$title <- renderUI({
      s <- sites()
      n_active <- sum(s$active %in% TRUE)
      htmltools::tagList(
        htmltools::h1(terr()$name),
        htmltools::p(class = "context-summary",
                     sprintf("%s, dont %s %s", plural(nrow(s), "site"), fmt_int(n_active),
                             if (n_active > 1) "actifs" else "actif"))
      )
    })
    list(terr = terr, sites = sites, snbc = snbc, go_to = go_to)
  })
}
