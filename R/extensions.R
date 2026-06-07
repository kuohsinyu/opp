# R/extensions.R — robustness probes around the core VOD result.
#
# Each function returns a tidy data.table of estimates so the .qmd can render
# them as a small table or facet plot.

suppressPackageStartupMessages({
  library(data.table)
  library(fixest)
  library(splines)
})

# ---- spline df sweep ----

#' Re-fit the main spec varying the spline degrees of freedom.
#' Demonstrates β_d stability across time-control flexibility.
sweep_spline_df <- function(sample, df_values = c(3L, 6L, 9L, 12L)) {
  rows <- lapply(df_values, function(d) {
    m <- fit_vod(sample, location_var = "county_name", df = d)
    co <- summary(m)$coeftable
    data.table::data.table(
      df = d,
      coef = co["dark", "Estimate"],
      se   = co["dark", "Std. Error"],
      z    = co["dark", "z value"],
      n    = nobs(m)
    )
  })
  data.table::rbindlist(rows)
}

# ---- per-year ----

#' Per-year β_d, to see whether the effect is stable over time within Texas.
yearly_vod <- function(sample, years = NULL) {
  if (is.null(years)) years <- sort(unique(sample$year))
  rows <- lapply(years, function(y) {
    sub <- sample[year == y]
    if (nrow(sub) < 5e3) {
      return(data.table::data.table(year = y, coef = NA_real_, se = NA_real_,
                                    z = NA_real_, n = nrow(sub)))
    }
    m <- fit_vod(sub, location_var = "county_name", df = 6L)
    co <- summary(m)$coeftable
    data.table::data.table(
      year = y,
      coef = co["dark", "Estimate"],
      se   = co["dark", "Std. Error"],
      z    = co["dark", "z value"],
      n    = nobs(m)
    )
  })
  data.table::rbindlist(rows)
}

# ---- warm vs cold months ----

season_split_vod <- function(sample) {
  s <- data.table::copy(sample)
  s[, season := data.table::fifelse(
    data.table::month(date) %in% c(4:9), "warm (Apr–Sep)", "cold (Oct–Mar)"
  )]
  rows <- lapply(unique(s$season), function(seas) {
    sub <- s[season == seas]
    m <- fit_vod(sub, location_var = "county_name", df = 6L)
    co <- summary(m)$coeftable
    data.table::data.table(
      season = seas,
      coef   = co["dark", "Estimate"],
      se     = co["dark", "Std. Error"],
      z      = co["dark", "z value"],
      n      = nobs(m)
    )
  })
  data.table::rbindlist(rows)
}

# ---- replace spline with rounded 5-min time fixed-effects ----

#' Compare β_d under two darkness cutoffs: civil dusk (paper's choice) vs the
#' less-conservative sunset cutoff (no twilight band dropped). Pass a sample
#' that includes the twilight rows (i.e., attach_darkness(drop_twilight=FALSE)
#' then restrict_inter_twilight).
darkness_def_sensitivity <- function(sample_with_twilight) {
  s <- data.table::copy(sample_with_twilight)

  # Spec A: civil dusk (paper default) — drop the ~30-min twilight band
  sA <- s[dark_class %in% c("light", "dark")]
  mA <- fit_vod(sA, location_var = "county_name", df = 6L)

  # Spec B: sunset-only — collapse twilight into "dark"; no rows dropped
  sB <- data.table::copy(s)
  sB[, dark := as.integer(time_min >= sunset_min)]
  mB <- fit_vod(sB, location_var = "county_name", df = 6L)

  tidy_one <- function(m, label) {
    co <- summary(m)$coeftable
    data.table::data.table(
      darkness_def = label,
      coef         = co["dark", "Estimate"],
      se           = co["dark", "Std. Error"],
      z            = co["dark", "z value"],
      n            = nobs(m)
    )
  }
  data.table::rbindlist(list(
    tidy_one(mA, "civil dusk (paper default)"),
    tidy_one(mB, "sunset-only (collapses twilight)")
  ))
}

time_fe_vod <- function(sample) {
  s <- data.table::copy(sample)
  s[, time_bin5 := floor(time_min / 5) * 5L]
  m <- fixest::feglm(
    black ~ dark | county_name + time_bin5,
    data = s, family = stats::binomial("logit")
  )
  co <- summary(m)$coeftable
  data.table::data.table(
    spec = "time-FE (5-min bins) + county FE",
    coef = co["dark", "Estimate"],
    se   = co["dark", "Std. Error"],
    z    = co["dark", "z value"],
    n    = nobs(m)
  )
}
