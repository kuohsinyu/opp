# R/setup.R — install + load all packages needed for the VOD replication.
#
# Called once from setup.sh (full install) and again from each chunk in
# vod_replication.qmd to load (already installed) libraries.

REQUIRED <- c(
  "data.table", "dplyr", "lubridate", "hms",
  "suncalc", "fixest", "ggplot2", "scales", "modelsummary",
  "glue", "here", "knitr", "rmarkdown"
)

is_installed <- function(p) requireNamespace(p, quietly = TRUE)

missing <- REQUIRED[!vapply(REQUIRED, is_installed, logical(1))]

if (length(missing)) {
  message("installing ", length(missing), " package(s): ",
          paste(missing, collapse = ", "))

  # Bootstrap pak itself if it isn't there yet
  if (!is_installed("pak")) {
    install.packages(
      "pak",
      repos = sprintf(
        "https://r-lib.github.io/p/pak/stable/%s/%s/%s",
        .Platform$pkgType,
        R.Version()$os,
        R.Version()$arch
      )
    )
  }

  # pak handles compiled deps gracefully and parallelises downloads
  pak::pkg_install(missing, ask = FALSE, upgrade = FALSE)
}

# Load everything so callers can rely on the namespaces
invisible(lapply(REQUIRED, function(p) suppressPackageStartupMessages(library(p, character.only = TRUE))))

# Quietly export project paths so all modules agree on them
PATHS <- list(
  raw_dir       = "data/raw",
  processed_dir = "data/processed",
  output_dir    = "output",
  fig_dir       = "output/figures"
)
for (p in PATHS) dir.create(p, showWarnings = FALSE, recursive = TRUE)

invisible(TRUE)
