# R/vod.R — veil-of-darkness model + Figure 2 + Table 2.

suppressPackageStartupMessages({
  library(data.table)
  library(fixest)
  library(splines)
  library(ggplot2)
  library(scales)
  library(modelsummary)
})

# Treat fixest::feglm warnings as non-fatal (some specs are heavy)
options(fixest.print = FALSE)

# ---- core estimator ----

#' Fit the VOD logistic regression.
#'
#' @param sample        data.table with black, dark, time_min and the location var
#' @param location_var  column name for the location fixed-effect
#' @param df            degrees of freedom for the time spline (paper uses 6)
fit_vod <- function(sample, location_var = "county_name", df = 6L) {
  fml <- stats::as.formula(sprintf(
    "black ~ dark + splines::ns(time_min, df = %d) | %s",
    df, location_var
  ))
  fixest::feglm(fml, data = sample, family = stats::binomial("logit"))
}

# ---- Figure 2 ----

#' Reproduce Figure 2 of Pierson et al.: % black drivers stopped, by minutes
#' since dusk, in 10-minute bins, faceted over three clock-time windows.
#'
#' Expects a sample that has sunset_min, dusk_min, time_min, black already
#' (i.e., `attach_darkness()` has run) but BEFORE the inter-twilight filter,
#' because Figure 2 uses narrow clock-time windows, not the inter-twilight
#' window.
make_figure2 <- function(sample, bin_width = 10L) {

  dt <- data.table::copy(sample)
  dt[, minutes_since_dusk := time_min - dusk_min]

  panels <- data.table::data.table(
    panel = 1:3,
    panel_label = factor(
      c("7:00 pm – 7:15 pm", "7:15 pm – 7:30 pm", "7:30 pm – 7:45 pm"),
      levels = c("7:00 pm – 7:15 pm", "7:15 pm – 7:30 pm", "7:30 pm – 7:45 pm")
    ),
    lo = c(19*60,    19*60+15, 19*60+30),
    hi = c(19*60+15, 19*60+30, 19*60+45)
  )

  dt[, panel := NA_integer_]
  for (i in panels$panel) {
    dt[time_min >= panels$lo[i] & time_min < panels$hi[i], panel := i]
  }
  dt <- dt[!is.na(panel)]
  dt <- merge(dt, panels[, .(panel, panel_label)], by = "panel")

  # Drop the 30-min twilight band (sunset → dusk)
  dt <- dt[!(minutes_since_dusk >= -30 & minutes_since_dusk < 0)]

  # Restrict to a sensible x-range so the points and lines stay aligned
  dt <- dt[minutes_since_dusk >= -100 & minutes_since_dusk <= 70]

  dt[, bin_lo     := floor(minutes_since_dusk / bin_width) * bin_width]
  dt[, bin_center := bin_lo + bin_width / 2]

  # % black per bin
  bins <- dt[, .(pct_black = mean(black) * 100, n = .N),
             by = .(panel_label, bin_center)]

  # Pre-dusk and post-dusk means with 95% CIs (binomial)
  wilson <- function(x) {
    n <- length(x); k <- sum(x); phat <- k / n
    z <- 1.96
    denom <- 1 + z^2 / n
    center <- (phat + z^2 / (2 * n)) / denom
    half   <- z * sqrt(phat * (1 - phat) / n + z^2 / (4 * n^2)) / denom
    c(center - half, center + half) * 100
  }
  means <- dt[, {
    pre  <- black[minutes_since_dusk <  0]
    post <- black[minutes_since_dusk >= 0]
    pre_ci  <- wilson(pre)
    post_ci <- wilson(post)
    .(pre_mean = mean(pre)  * 100, pre_lo  = pre_ci[1],  pre_hi  = pre_ci[2],
      post_mean= mean(post) * 100, post_lo = post_ci[1], post_hi = post_ci[2])
  }, by = panel_label]

  ggplot() +
    geom_rect(data = means,
              aes(xmin = -Inf, xmax = 0, ymin = pre_lo,  ymax = pre_hi),
              fill = "grey80", alpha = 0.6) +
    geom_rect(data = means,
              aes(xmin = 0, xmax = Inf, ymin = post_lo, ymax = post_hi),
              fill = "grey80", alpha = 0.6) +
    geom_segment(data = means,
                 aes(x = -Inf, xend = 0, y = pre_mean, yend = pre_mean),
                 linetype = "dashed", colour = "navy") +
    geom_segment(data = means,
                 aes(x = 0, xend = Inf, y = post_mean, yend = post_mean),
                 linetype = "dashed", colour = "navy") +
    geom_vline(xintercept = 0,   linewidth = 0.5) +
    geom_vline(xintercept = -30, linewidth = 0.3, linetype = "dotted") +
    geom_point(data = bins, aes(x = bin_center, y = pct_black, size = n),
               alpha = 0.7) +
    facet_wrap(~ panel_label, nrow = 1) +
    scale_size_area(max_size = 6, guide = "none") +
    scale_x_continuous("Minutes since dark",
                       breaks = seq(-90, 60, 30),
                       expand = ggplot2::expansion(mult = 0.04)) +
    scale_y_continuous("Percent black",
                       breaks = seq(0, 25, 5),
                       expand = ggplot2::expansion(mult = 0.02),
                       labels = scales::label_number(suffix = "%")) +
    # coord_cartesian clips visually without dropping data outside the range
    coord_cartesian(xlim = c(-95, 65), ylim = c(0, 25)) +
    theme_minimal(base_size = 12) +
    theme(panel.grid.minor = element_blank(),
          strip.background = element_rect(fill = "grey92", colour = NA),
          strip.text       = element_text(face = "bold"))
}

# ---- Table 2 ----

#' Reproduce a Table 2-style coefficient table for TX, across several
#' specifications (single-state analogues to the paper's pooled-state specs).
#'
#' Expects the analysis sample (post inter-twilight filter, twilight band
#' already dropped).
make_table2 <- function(sample) {
  message("fitting Table 2 specs …")

  # Latitude-banded "regions" for a coarser FE alternative (4 quartiles)
  s <- data.table::copy(sample)
  s[, region4 := cut(lat, breaks = quantile(unique(lat), c(0, .25, .5, .75, 1), na.rm = TRUE),
                     include.lowest = TRUE, labels = paste0("lat_q", 1:4))]

  m1 <- fit_vod(s, location_var = "county_name", df = 6L)
  m2 <- fit_vod(s, location_var = "region4",     df = 6L)

  # time × region4 — region-specific time spline (no separate region FE because
  # the interaction term carries all region-level intercepts already)
  m3 <- fixest::feglm(
    black ~ dark + splines::ns(time_min, df = 3) * region4,
    data = s, family = stats::binomial("logit")
  )

  list(
    "time + county"     = m1,
    "time + lat-region" = m2,
    "time × lat-region" = m3
  )
}

#' Render the model list to a tidy table for the report.
render_table2 <- function(models, output_dir = "output") {
  dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)

  # Tidy coefficients: pick the "dark" or "dark_sunset_only" row
  rows <- lapply(seq_along(models), function(i) {
    m <- models[[i]]
    co <- summary(m)$coeftable
    # In feglm, the row name is the variable name
    dark_row <- co[rownames(co) == "dark", , drop = FALSE]
    data.table::data.table(
      spec = names(models)[i],
      coef = round(dark_row[1, "Estimate"], 4),
      se   = round(dark_row[1, "Std. Error"], 4),
      z    = round(dark_row[1, "z value"], 2),
      p    = signif(dark_row[1, "Pr(>|z|)"], 3),
      n    = nobs(m)
    )
  })
  tab <- data.table::rbindlist(rows)
  data.table::fwrite(tab, file.path(output_dir, "table2.csv"))
  tab
}
