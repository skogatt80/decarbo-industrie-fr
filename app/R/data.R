# Data loaded once at start-up: curated tables, prepared sites, reference tables
# and, when allowed, the private overlay (prive/, `zone: local`).

# FALSE when DECARBO_PRIVATE says so: a public deployment never reads prive/.
private_allowed <- function() {
  !tolower(Sys.getenv("DECARBO_PRIVATE", "true")) %in% c("false", "0", "no", "non")
}

app_data <- function(dir = curated_dir(), private = private_allowed(),
                     private_folder = private_dir()) {
  tables <- read_curated(dir)
  if (is.null(tables$base_sites)) {
    stop("table base_sites introuvable dans ", dir, " : lancer `uv run decarbo all`",
         call. = FALSE)
  }
  sites <- prepare_sites(tables$base_sites)
  overlay <- if (private) read_private(sites, tables$site_identifiers, private_folder) else NULL
  if (!is.null(overlay)) sites <- overlay$sites
  # Projects of every source, for the popups, the site sheet and the map colours.
  projects <- site_projects(tables, overlay$projects)
  sites$project_stage <- project_stage(sites$site_id, projects)
  # internal targets (prive/trajectoires.csv) replace the public ones of the same name
  trajectories <- load_trajectories()
  trajectories[names(overlay$trajectories)] <- overlay$trajectories
  list(
    sites = sites, tables = tables, projects = projects, trajectories = trajectories,
    regions = region_names(), departments = department_names(), zones = industrial_zones(),
    gpid = gpid_laureates(),
    private = overlay
  )
}

# Regional COP target (private overlay) when the territory is its region.
regional_target <- function(data, terr) {
  cop <- data$trajectories$cop_region
  if (is.null(cop) || terr$level != "region" || !identical(terr$code, cop$region_code)) return(NULL)
  cop
}

# Projects of the private overlay in a territory (unlinked ones count for France).
territory_projects <- function(data, sites, terr) {
  p <- data$private$projects
  if (is.null(p)) return(NULL)
  keep <- p$site_id %in% sites$site_id
  if (terr$level == "france") keep <- keep | is.na(p$site_id)
  p[keep, , drop = FALSE]
}
