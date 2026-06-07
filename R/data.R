# R/data.R — download, prepare, and cache the Texas State Patrol VOD sample.
#
# Public functions:
#   ensure_tx_csv()        — make sure the unzipped TX CSV is on disk
#   ensure_centroids()     — build data/tx_county_centroids.csv from Census gaz.
#   load_tx_vod_sample()   — return the analysis-ready data.table
#
# All downloads are idempotent and cached under data/raw/.

suppressPackageStartupMessages({
  library(data.table)
})

TX_URL  <- "https://stacks.stanford.edu/file/druid:yg821jf8611/yg821jf8611_tx_statewide_2020_04_01.csv.zip"
TX_ZIP  <- file.path("data", "raw", "tx_statewide_2020_04_01.csv.zip")
TX_CSV_GUESSES <- c(
  file.path("data", "raw", "yg821jf8611_tx_statewide_2020_04_01.csv"),
  file.path("data", "raw", "tx_statewide_2020_04_01.csv")
)
TX_RDS  <- file.path("data", "processed", "tx_vod_sample.rds")

GAZ_URL <- "https://www2.census.gov/geo/docs/maps-data/data/gazetteer/2020_Gazetteer/2020_Gaz_counties_national.zip"
GAZ_ZIP <- file.path("data", "raw", "2020_Gaz_counties_national.zip")
GAZ_TXT <- file.path("data", "raw", "2020_Gaz_counties_national.txt")
CEN_CSV <- file.path("data", "tx_county_centroids.csv")

# --- internal helpers ----------

.locate_tx_csv <- function() {
  for (p in TX_CSV_GUESSES) if (file.exists(p)) return(p)
  NA_character_
}

ensure_tx_zip <- function() {
  if (file.exists(TX_ZIP) && file.size(TX_ZIP) > 1e8) return(invisible(TX_ZIP))
  dir.create(dirname(TX_ZIP), showWarnings = FALSE, recursive = TRUE)
  message("downloading TX dataset (1.5–2 GB) …")
  utils::download.file(TX_URL, TX_ZIP, mode = "wb")
  invisible(TX_ZIP)
}

ensure_tx_csv <- function() {
  existing <- .locate_tx_csv()
  if (!is.na(existing)) return(invisible(existing))
  ensure_tx_zip()
  message("unzipping ", TX_ZIP, " (this takes a minute) …")
  utils::unzip(TX_ZIP, exdir = "data/raw")
  existing <- .locate_tx_csv()
  if (is.na(existing)) stop("unzip did not produce the expected TX csv under data/raw/")
  invisible(existing)
}

ensure_gazetteer <- function() {
  if (file.exists(GAZ_TXT)) return(invisible(GAZ_TXT))
  if (!file.exists(GAZ_ZIP)) {
    message("downloading 2020 Census Gazetteer …")
    utils::download.file(GAZ_URL, GAZ_ZIP, mode = "wb", quiet = TRUE)
  }
  paths <- utils::unzip(GAZ_ZIP, exdir = "data/raw")
  txt <- paths[grepl("counties.*national.*\\.txt$", paths, ignore.case = TRUE)][1]
  if (is.na(txt)) stop("expected a counties .txt in ", GAZ_ZIP)
  if (txt != GAZ_TXT) file.rename(txt, GAZ_TXT)
  invisible(GAZ_TXT)
}

# Build TX county lat/lon table from the Census gazetteer (one-time, cached as CSV)
ensure_centroids <- function() {
  if (file.exists(CEN_CSV)) return(invisible(CEN_CSV))
  ensure_gazetteer()
  # Census gazetteer is tab-separated, columns include
  #   USPS, GEOID, ANSICODE, NAME, ALAND, AWATER, ALAND_SQMI, AWATER_SQMI,
  #   INTPTLAT, INTPTLONG
  gz <- data.table::fread(GAZ_TXT, sep = "\t", header = TRUE, encoding = "UTF-8")
  data.table::setnames(gz, trimws(names(gz)))
  if (!all(c("USPS", "NAME", "INTPTLAT", "INTPTLONG") %in% names(gz))) {
    stop("gazetteer is missing expected columns; got: ",
         paste(names(gz), collapse = ", "))
  }
  tx <- gz[USPS == "TX",
           .(county_name = tolower(sub(" County$", "", NAME)),
             lat = as.numeric(INTPTLAT),
             lon = as.numeric(INTPTLONG))]
  data.table::fwrite(tx, CEN_CSV)
  invisible(CEN_CSV)
}

# --- main loader ----------

#' Load the Texas VOD analysis sample.
#'
#' @param sample_frac    fraction of rows to keep (default 1.0). Useful on tight
#'                       memory. Sampling happens after all filters.
#' @param year_range     two-element integer vector. Default c(2011, 2017),
#'                       matching the paper's TX window.
#' @param use_cache      if TRUE and a previously cached RDS exists, load it.
#' @return data.table with columns date, time, time_min, county_name,
#'         subject_race, black, year.
load_tx_vod_sample <- function(sample_frac = 1.0,
                               year_range  = c(2011L, 2017L),
                               use_cache   = TRUE) {

  if (use_cache && sample_frac == 1.0 && file.exists(TX_RDS)) {
    message("loading cached sample from ", TX_RDS)
    return(readRDS(TX_RDS))
  }

  csv <- ensure_tx_csv()
  message("reading raw TX CSV (~25M rows; data.table is multi-threaded) …")
  dt <- data.table::fread(
    csv,
    select       = c("date", "time", "county_name", "subject_race"),
    showProgress = TRUE,
    na.strings   = c("", "NA"),
    blank.lines.skip = TRUE
  )
  raw_n <- nrow(dt)
  message(sprintf("raw rows:                 %s", format(raw_n, big.mark = ",")))

  # Coerce + early drops
  dt[, date := suppressWarnings(as.IDate(date))]
  dt <- dt[!is.na(date) & !is.na(time) & !is.na(county_name) & !is.na(subject_race)]
  message(sprintf("after dropping NAs:       %s", format(nrow(dt), big.mark = ",")))

  dt[, year := data.table::year(date)]
  dt <- dt[year >= year_range[1] & year <= year_range[2]]
  message(sprintf("after year filter:        %s", format(nrow(dt), big.mark = ",")))

  dt <- dt[subject_race %in% c("white", "black")]
  message(sprintf("after race filter:        %s", format(nrow(dt), big.mark = ",")))

  # Normalise county names for centroid join
  dt[, county_name := tolower(trimws(county_name))]
  dt[, county_name := sub(" county$", "", county_name)]

  # Convert HH:MM (and HH:MM:SS) to minutes since midnight. The Stanford OPP
  # schema documents HH:MM, but some rows may ship with seconds — parse
  # defensively, treating missing seconds as 0.
  tparts <- data.table::tstrsplit(dt$time, ":", fixed = TRUE, type.convert = TRUE)
  hh <- tparts[[1]]
  mm <- tparts[[2]]
  ss <- if (length(tparts) >= 3) data.table::nafill(tparts[[3]], fill = 0) else 0
  dt[, time_min := hh * 60 + mm + ss / 60]
  dt <- dt[!is.na(time_min) & time_min >= 0 & time_min < 24 * 60]
  message(sprintf("after time parse:         %s", format(nrow(dt), big.mark = ",")))

  dt[, black := as.integer(subject_race == "black")]

  if (sample_frac < 1.0) {
    set.seed(20260522)
    n_keep <- ceiling(nrow(dt) * sample_frac)
    dt <- dt[sample(.N, n_keep)]
    message(sprintf("sampled to %s (sample_frac=%.3f)",
                    format(nrow(dt), big.mark = ","), sample_frac))
  }

  if (sample_frac == 1.0) {
    dir.create(dirname(TX_RDS), showWarnings = FALSE, recursive = TRUE)
    saveRDS(dt, TX_RDS, compress = "gzip")
    message("cached to ", TX_RDS)
  }

  dt[]
}
