# R/_smoke_test.R — quick end-to-end test on a small sample, to catch
# schema/typo issues before committing to a full quarto render.
#
# Run with:  Rscript R/_smoke_test.R

suppressPackageStartupMessages({
  source("R/setup.R")
  source("R/data.R")
  source("R/sun.R")
  source("R/vod.R")
})

cat("\n== ensure data on disk ==\n")
csv <- ensure_tx_csv()
ensure_centroids()
centroids <- data.table::fread("data/tx_county_centroids.csv")
cat("centroids: ", nrow(centroids), " counties\n", sep = "")
cat("columns: ", paste(names(centroids), collapse = ", "), "\n", sep = "")

cat("\n== read first 200k rows of TX csv to inspect schema ==\n")
peek <- data.table::fread(csv, nrows = 200000L, na.strings = c("", "NA"))
cat("raw columns:\n")
print(names(peek))
cat("\nfirst row:\n")
print(peek[1])

needed <- c("date", "time", "county_name", "subject_race")
missing <- setdiff(needed, names(peek))
if (length(missing)) stop("schema mismatch — missing columns: ",
                          paste(missing, collapse = ", "))

cat("\n== load a 1% sample and run the pipeline ==\n")
samp <- load_tx_vod_sample(sample_frac = 0.01, use_cache = FALSE)
cat("sample rows: ", format(nrow(samp), big.mark = ","), "\n", sep = "")
cat("date range:  ", format(range(samp$date)), "\n")
cat("counties:    ", length(unique(samp$county_name)), "\n", sep = "")

samp_lit <- attach_darkness(samp, centroids)
itw <- inter_twilight_window(centroids)
samp_itw <- restrict_inter_twilight(samp_lit, itw)

cat("\n== fit core model ==\n")
m <- fit_vod(samp_itw, df = 6L)
co <- summary(m)$coeftable
cat(sprintf("beta_d = %.4f  s.e. = %.4f  z = %.2f  n = %s\n",
            co["dark", "Estimate"], co["dark", "Std. Error"],
            co["dark", "z value"], format(nobs(m), big.mark = ",")))

cat("\n== smoke test OK ==\n")
