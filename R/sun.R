# R/sun.R — sunset/dusk computation and darkness classification.
#
# Public functions:
#   attach_darkness(sample, centroids)  — adds sunset_min, dusk_min, dark flag,
#                                         drops the ~30-min twilight band
#   inter_twilight_window(centroids)    — earliest/latest dusk clock-time per
#                                         county (across a reference year)
#   restrict_inter_twilight(sample, w)  — keep only stops whose clock-time falls
#                                         in [earliest_dusk, latest_dusk]

suppressPackageStartupMessages({
  library(data.table)
  library(suncalc)
  library(lubridate)
})

TX_TZ <- "America/Chicago"  # ~99% of TX stops are Central; El Paso/Hudspeth
                            # introduce <~10 min sunset error, well inside the
                            # 30-min twilight band we drop.

# ---- internal helpers -----

.minutes_of_day <- function(x) {
  # x is POSIXct in TX_TZ; return minutes since local midnight as numeric.
  # Use as.POSIXlt to avoid lubridate's seconds() ambiguity.
  lt <- as.POSIXlt(x, tz = TX_TZ)
  60 * lt$hour + lt$min + lt$sec / 60
}

# ---- attach sunset & dusk per (date, county) ----

attach_darkness <- function(sample, centroids,
                            drop_twilight = TRUE,
                            twilight_definition = c("civil_dusk", "sunset_only")) {
  twilight_definition <- match.arg(twilight_definition)

  # Join centroids
  s <- data.table::merge.data.table(
    sample,
    centroids[, .(county_name, lat, lon)],
    by = "county_name", all.x = TRUE
  )
  unmatched <- s[is.na(lat), unique(county_name)]
  if (length(unmatched)) {
    message("attach_darkness: dropping ", length(unmatched),
            " county_name values without centroids (",
            sum(s[, is.na(lat)]), " rows): ",
            paste(head(unmatched, 10), collapse = ", "),
            if (length(unmatched) > 10) ", …" else "")
    s <- s[!is.na(lat)]
  }

  # Compute sunset & dusk once per unique (date, lat, lon)
  uniq <- unique(s[, .(date, lat, lon)])
  message("computing sunset/dusk for ", format(nrow(uniq), big.mark = ","),
          " unique (date, county) combos …")

  suns <- suncalc::getSunlightTimes(
    data = data.frame(date = as.Date(uniq$date),
                      lat  = uniq$lat,
                      lon  = uniq$lon),
    keep = c("sunset", "dusk"),
    tz   = TX_TZ
  )
  uniq[, sunset_min := .minutes_of_day(suns$sunset)]
  uniq[, dusk_min   := .minutes_of_day(suns$dusk)]

  s <- data.table::merge.data.table(
    s, uniq, by = c("date", "lat", "lon"), all.x = TRUE
  )

  # Classify
  if (twilight_definition == "civil_dusk") {
    s[, dark_class := data.table::fcase(
      time_min <  sunset_min, "light",
      time_min >= dusk_min,   "dark",
      default = "twilight"
    )]
  } else {  # sunset_only — collapse twilight into the dark side
    s[, dark_class := data.table::fcase(
      time_min <  sunset_min, "light",
      default                  = "dark"
    )]
  }

  s[, dark := data.table::fifelse(dark_class == "dark", 1L,
              data.table::fifelse(dark_class == "light", 0L, NA_integer_))]

  if (drop_twilight && twilight_definition == "civil_dusk") {
    n_before <- nrow(s)
    s <- s[dark_class != "twilight"]
    message("dropped ", format(n_before - nrow(s), big.mark = ","),
            " twilight rows; ", format(nrow(s), big.mark = ","), " remain")
  }

  s[]
}

# ---- inter-twilight window ----

#' For each county, find the earliest and latest dusk clock-time across a year.
#' Astronomy is near-identical year to year; one reference year is fine.
inter_twilight_window <- function(centroids, reference_year = 2014L) {
  dates <- seq(as.Date(paste0(reference_year, "-01-01")),
               as.Date(paste0(reference_year, "-12-31")), by = "day")
  big <- data.table::CJ(date = dates, i = seq_len(nrow(centroids)))
  big[, `:=`(county_name = centroids$county_name[i],
             lat         = centroids$lat[i],
             lon         = centroids$lon[i])]
  big[, i := NULL]

  s <- suncalc::getSunlightTimes(
    data = data.frame(date = big$date, lat = big$lat, lon = big$lon),
    keep = "dusk",
    tz   = TX_TZ
  )
  big[, dusk_min := .minutes_of_day(s$dusk)]

  big[, .(earliest_dusk_min = min(dusk_min, na.rm = TRUE),
          latest_dusk_min   = max(dusk_min, na.rm = TRUE)),
      by = county_name]
}

restrict_inter_twilight <- function(sample, window) {
  s <- data.table::merge.data.table(sample, window, by = "county_name", all.x = TRUE)
  n_before <- nrow(s)
  s <- s[time_min >= earliest_dusk_min & time_min <= latest_dusk_min]
  message("inter-twilight filter:  ", format(n_before, big.mark = ","),
          " → ", format(nrow(s), big.mark = ","))
  s[]
}
