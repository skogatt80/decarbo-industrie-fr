# Where the repository data lives. The package reads the files produced by the
# Python ingestion; it never writes into them.

#' Repository root (the folder that holds `referentiels/`)
#'
#' Option `decarbo.root` wins; otherwise the folders above `start` are searched.
#' @param start folder to search from
#' @return path
#' @export
find_root <- function(start = getwd()) {
  root <- getOption("decarbo.root")
  if (!is.null(root)) return(normalizePath(root, winslash = "/", mustWork = TRUE))
  dir <- normalizePath(start, winslash = "/", mustWork = TRUE)
  repeat {
    if (dir.exists(file.path(dir, "referentiels"))) return(dir)
    parent <- dirname(dir)
    if (identical(parent, dir)) {
      stop("referentiels/ not found above ", start, ": set options(decarbo.root = ...)",
           call. = FALSE)
    }
    dir <- parent
  }
}

#' Folder of the versioned reference tables
#' @param root repository root
#' @return path
#' @export
referentials_dir <- function(root = find_root()) file.path(root, "referentiels")

#' Folder of the curated Parquet tables
#'
#' `DECARBO_DATA_DIR` (same variable as the Python ingestion) points to the data
#' folder; the curated tables are in its `curated/` subfolder.
#' @param root repository root
#' @return path
#' @export
curated_dir <- function(root = find_root()) {
  data_dir <- Sys.getenv("DECARBO_DATA_DIR")
  if (nzchar(data_dir)) return(file.path(data_dir, "curated"))
  file.path(root, "data", "curated")
}

#' Folder of the optional private overlay (gitignored, `zone: local`)
#' @param root repository root
#' @return path
#' @export
private_dir <- function(root = find_root()) file.path(root, "prive")
