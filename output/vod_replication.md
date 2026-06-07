# Veil of Darkness — Texas State Patrol replication
Replication of Pierson et al. (2020)
2026-05-22

- [Objective](#objective)
- [1. Data](#1-data)
- [2. Darkness variable](#2-darkness-variable)
- [3. Inter-twilight window](#3-inter-twilight-window)
- [4. Core regression — β_d](#4-core-regression--β_d)
- [5. Figure 2 reproduction](#5-figure-2-reproduction)
- [6. Table 2 reproduction (TX-only
  specs)](#6-table-2-reproduction-tx-only-specs)
- [7. Extensions — robustness](#7-extensions--robustness)
  - [7.1 Spline df sweep](#71-spline-df-sweep)
  - [7.2 Civil dusk vs sunset as the darkness
    cutoff](#72-civil-dusk-vs-sunset-as-the-darkness-cutoff)
  - [7.3 Time fixed-effects (5-min bins) instead of
    spline](#73-time-fixed-effects-5-min-bins-instead-of-spline)
  - [7.4 Per-year β_d](#74-per-year-β_d)
  - [7.5 Warm vs cold months](#75-warm-vs-cold-months)
- [8. Diagnostics](#8-diagnostics)
- [9. What did we reproduce, and what’s still
  fragile?](#9-what-did-we-reproduce-and-whats-still-fragile)

## Objective

Reconstruct the veil-of-darkness (VOD) analysis from Pierson et
al. (2020), “A large-scale analysis of racial disparities in police
stops across the United States” — specifically the Texas State Patrol
subset that backs Figure 2 and the relevant rows of Table 2.

The session-plan slide for today lists the deliverables explicitly:

- **Core tasks** — darkness variable · time controls · regression model
- **Extensions** — robustness checks · alternative specifications ·
  replicate findings beyond Figure 2 / Table 2

## 1. Data

The Texas State Patrol stops file from the Stanford Open Policing
Project (downloaded by `setup.sh`) is 27 M rows covering 2006-2017. We
follow the paper and restrict to **2011–2017** and to drivers identified
as **white or black**. Field-level columns we touch: `date`, `time`,
`county_name`, `subject_race`.

``` r
sample <- load_tx_vod_sample(sample_frac = SAMPLE_FRAC)
data.table::data.table(
  rows     = format(nrow(sample),  big.mark = ","),
  counties = data.table::uniqueN(sample$county_name),
  date_lo  = format(min(sample$date)),
  date_hi  = format(max(sample$date)),
  pct_black = sprintf("%.1f%%", 100 * mean(sample$black))
)
```

            rows counties    date_lo    date_hi pct_black
          <char>    <int>     <char>     <char>    <char>
    1: 9,000,152      254 2011-01-01 2017-12-31     16.7%

``` r
head(sample, 5)
```

             date     time county_name subject_race  year time_min black
           <IDat>   <char>      <char>       <char> <int>    <num> <int>
    1: 2011-01-01 00:24:00   van zandt        white  2011       24     0
    2: 2011-01-01 00:24:00    harrison        white  2011       24     0
    3: 2011-01-01 00:24:00   jefferson        white  2011       24     0
    4: 2011-01-01 00:24:00    chambers        white  2011       24     0
    5: 2011-01-01 00:24:00        bell        black  2011       24     1

The cached RDS in `data/processed/` short-circuits the slow CSV read on
re-runs.

## 2. Darkness variable

For each stop we compute the local sunset and civil dusk (sun 6° below
the horizon) using `suncalc::getSunlightTimes()` at the county centroid.
Following the paper, we treat the ~30-minute interval between sunset and
dusk as “neither light nor dark” and drop those stops.

``` r
ensure_centroids()
centroids <- data.table::fread("data/tx_county_centroids.csv")
head(centroids, 6)
```

       county_name      lat        lon
            <char>    <num>      <num>
    1:    anderson 31.84126  -95.66173
    2:     andrews 32.31226 -102.64021
    3:    angelina 31.25190  -94.61113
    4:     aransas 28.12262  -96.96750
    5:      archer 33.61630  -98.68727
    6:   armstrong 34.96418 -101.35664

``` r
cat(sprintf("(%d Texas counties total)\n", nrow(centroids)))
```

    (254 Texas counties total)

``` r
sample_lit_all <- attach_darkness(sample, centroids,
                                  drop_twilight = FALSE,
                                  twilight_definition = "civil_dusk")
sample_lit_all[, .N, by = dark_class]
```

       dark_class       N
           <char>   <int>
    1:      light 7036590
    2:       dark 1773340
    3:   twilight  190222

``` r
sample_lit <- sample_lit_all[dark_class != "twilight"]
```

## 3. Inter-twilight window

The formal test (Table 2) keeps only stops whose clock-time falls inside
the year’s earliest dusk to latest dusk — the *inter-twilight* window.
The dusk clock-time spans roughly 5 p.m. to 10 p.m. in Texas. (Figure 2,
in contrast, uses narrow clock-time windows around 7 p.m., so we keep
the wider `sample_lit` for that.)

``` r
itw <- inter_twilight_window(centroids, reference_year = 2014L)
head(itw, 6)
```

       county_name earliest_dusk_min latest_dusk_min
            <char>             <num>           <num>
    1:    anderson          1066.500        1261.667
    2:     andrews          1093.483        1290.983
    3:    angelina          1063.417        1255.750
    4:     aransas          1078.600        1256.483
    5:      archer          1075.100        1279.183
    6:   armstrong          1083.017        1294.183

``` r
cat(sprintf("(%d counties, dusk window spans ~%.0f–%.0f minutes after midnight)\n",
            nrow(itw), min(itw$earliest_dusk_min), max(itw$latest_dusk_min)))
```

    (254 counties, dusk window spans ~1058–1304 minutes after midnight)

``` r
sample_itw     <- restrict_inter_twilight(sample_lit,     itw)
sample_itw_all <- restrict_inter_twilight(sample_lit_all, itw)
```

We also attach `lat` to `sample_itw` (the centroid was joined upstream);
it will be used for the latitude-band region grouping in Table 2.

## 4. Core regression — β_d

Logistic regression with a 6-df natural spline on time-of-day plus a
county fixed-effect, exactly the eq. on p. 4 of the paper:

$$\Pr(\text{black}_i \mid d_i, t_i, g_i)
  = \operatorname{logit}^{-1}\!\bigl(\beta_d \cdot d_i + \gamma^\top \mathrm{ns}_6(t_i) + \beta_{g[i]}\bigr)$$

``` r
m_core <- fit_vod(sample_itw, location_var = "county_name", df = 6L)
summary(m_core)
```

    GLM estimation, family = binomial, Dep. Var.: black
    Observations: 1,251,900
    Fixed-effects: county_name: 254
    Standard-errors: IID 
                                    Estimate Std. Error   z value   Pr(>|z|)    
    dark                           -0.124757   0.006115 -20.40165  < 2.2e-16 ***
    splines::ns(time_min, df = 6)1  0.127911   0.018990   6.73582 1.6300e-11 ***
    splines::ns(time_min, df = 6)2  0.201708   0.025521   7.90364 2.7087e-15 ***
    splines::ns(time_min, df = 6)3  0.206003   0.022420   9.18821  < 2.2e-16 ***
    splines::ns(time_min, df = 6)4  0.381318   0.020193  18.88356  < 2.2e-16 ***
    splines::ns(time_min, df = 6)5  0.403002   0.048555   8.29998  < 2.2e-16 ***
    splines::ns(time_min, df = 6)6  0.304804   0.035423   8.60474  < 2.2e-16 ***
    ---
    Signif. codes:  0 '***' 0.001 '**' 0.01 '*' 0.05 '.' 0.1 ' ' 1
    Log-Likelihood:  -511,652.6   Adj. Pseudo R2: 0.079327
               BIC: 1,026,969.8     Squared Cor.: 0.073463

The sign and magnitude of `dark` is the headline result. The paper’s
pooled-state estimate with time + county controls is **−0.105** (s.e.
0.0054). Single-state TX should land in the same neighbourhood, possibly
more negative since TX dominates Figure 2.

``` r
co <- summary(m_core)$coeftable
data.table::data.table(
  spec   = "core: time(ns6) + county FE",
  coef   = co["dark", "Estimate"],
  se     = co["dark", "Std. Error"],
  z      = co["dark", "z value"],
  p      = co["dark", "Pr(>|z|)"],
  n      = nobs(m_core)
)
```

                              spec       coef          se         z            p
                            <char>      <num>       <num>     <num>        <num>
    1: core: time(ns6) + county FE -0.1247573 0.006115058 -20.40165 1.616712e-92
             n
         <int>
    1: 1251900

## 5. Figure 2 reproduction

Three 15-minute clock-time windows (7:00–7:45 p.m.), x-axis = minutes
since dusk in 10-min bins, y-axis = % black, twilight band (sunset →
dusk) removed.

``` r
p2 <- make_figure2(sample_lit, bin_width = 10L)
ggplot2::ggsave("output/figures/figure2.png", p2,
                width = 10, height = 4.5, dpi = 150)
p2
```

<div id="fig-fig2">

![](vod_replication_files/figure-commonmark/fig-fig2-1.png)

Figure 1: Reproduction of Pierson et al. Figure 2 for Texas. Each panel
is a 15-minute clock-time window; x = minutes since local dusk; dashed
lines = pre/post-dusk means; grey ribbons = 95% binomial Wilson CIs.

</div>

## 6. Table 2 reproduction (TX-only specs)

The paper’s Table 2 reports β_d under 10 different controls; for a
single state we use four TX-adapted specs that probe each design choice:

- `time + county` — main spec (eq. above)
- `time + lat-region` — replace county FE with a coarser 4-level
  latitude band
- `time × lat-region` — let the time spline vary by latitude band
- `sunset-only dark` — re-define `dark` as `time ≥ sunset` (no twilight
  band)

``` r
mods <- make_table2(sample_itw)
table2 <- render_table2(mods, output_dir = "output")
table2
```

                    spec    coef     se      z        p       n
                  <char>   <num>  <num>  <num>    <num>   <int>
    1:     time + county -0.1248 0.0061 -20.40 1.62e-92 1251900
    2: time + lat-region -0.0497 0.0059  -8.49 2.08e-17 1251900
    3: time × lat-region -0.0416 0.0058  -7.13 9.96e-13 1251900

For a side-by-side coefficient view:

``` r
modelsummary::modelsummary(
  mods,
  coef_omit = "^(?!dark)",
  gof_omit  = "AIC|BIC|RMSE|Adj|Log",
  stars     = TRUE,
  output    = "html"
)
```

<!-- preamble start -->
&#10;    <script src="https://cdn.jsdelivr.net/gh/vincentarelbundock/tinytable@main/inst/tinytable.js"></script>
&#10;    <script>
      // Create table-specific functions using external factory
      const tableFns_j4nojwoq2jpfxdhac56z = TinyTable.createTableFunctions("tinytable_j4nojwoq2jpfxdhac56z");
      // tinytable span after
      window.addEventListener('load', function () {
          var cellsToStyle = [
            // tinytable style arrays after
          { positions: [ { i: '7', j: 2 }, { i: '7', j: 3 }, { i: '7', j: 4 } ], css_id: 'tinytable_css_ddujmqp4zix8t66kpnsr',}, 
          { positions: [ { i: '2', j: 2 }, { i: '2', j: 3 }, { i: '2', j: 4 } ], css_id: 'tinytable_css_v72qlfog4no2hdm33nwu',}, 
          { positions: [ { i: '1', j: 2 }, { i: '3', j: 2 }, { i: '4', j: 2 }, { i: '5', j: 2 }, { i: '6', j: 2 }, { i: '1', j: 3 }, { i: '3', j: 3 }, { i: '4', j: 3 }, { i: '5', j: 3 }, { i: '6', j: 3 }, { i: '1', j: 4 }, { i: '3', j: 4 }, { i: '4', j: 4 }, { i: '5', j: 4 }, { i: '6', j: 4 } ], css_id: 'tinytable_css_xrbwf3nhpy3dqg4izw1o',}, 
          { positions: [ { i: '0', j: 2 }, { i: '0', j: 3 }, { i: '0', j: 4 } ], css_id: 'tinytable_css_55n2pvhzjzl7jbibohz9',}, 
          { positions: [ { i: '7', j: 1 } ], css_id: 'tinytable_css_qxckqs7ospve8ubhgfwt',}, 
          { positions: [ { i: '2', j: 1 } ], css_id: 'tinytable_css_r71fp15dahl38wt1pgp8',}, 
          { positions: [ { i: '1', j: 1 }, { i: '3', j: 1 }, { i: '4', j: 1 }, { i: '5', j: 1 }, { i: '6', j: 1 } ], css_id: 'tinytable_css_fol5l9nqbslnpnrn79yh',}, 
          { positions: [ { i: '0', j: 1 } ], css_id: 'tinytable_css_ltdgzpdpunfr6kvorlf8',}, 
          ];
&#10;          // Loop over the arrays to style the cells
          cellsToStyle.forEach(function (group) {
              group.positions.forEach(function (cell) {
                  tableFns_j4nojwoq2jpfxdhac56z.styleCell(cell.i, cell.j, group.css_id);
              });
          });
      });
    </script>
&#10;    <link rel="stylesheet" href="https://cdn.jsdelivr.net/gh/vincentarelbundock/tinytable@main/inst/tinytable.css">
    <style>
    /* tinytable css entries after */
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_ddujmqp4zix8t66kpnsr, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_ddujmqp4zix8t66kpnsr {  position: relative; --border-bottom: 1; --border-left: 0; --border-right: 0; --border-top: 0; --line-color-bottom: var(--tt-line-color); --line-color-left: var(--tt-line-color); --line-color-right: var(--tt-line-color); --line-color-top: var(--tt-line-color); --line-width-bottom: 0.08em; --line-width-left: 0.1em; --line-width-right: 0.1em; --line-width-top: 0.1em; --trim-bottom-left: 0%; --trim-bottom-right: 0%; --trim-left-bottom: 0%; --trim-left-top: 0%; --trim-right-bottom: 0%; --trim-right-top: 0%; --trim-top-left: 0%; --trim-top-right: 0%; ; text-align: center }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_v72qlfog4no2hdm33nwu, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_v72qlfog4no2hdm33nwu {  position: relative; --border-bottom: 1; --border-left: 0; --border-right: 0; --border-top: 0; --line-color-bottom: var(--tt-line-color); --line-color-left: var(--tt-line-color); --line-color-right: var(--tt-line-color); --line-color-top: var(--tt-line-color); --line-width-bottom: 0.05em; --line-width-left: 0.1em; --line-width-right: 0.1em; --line-width-top: 0.1em; --trim-bottom-left: 0%; --trim-bottom-right: 0%; --trim-left-bottom: 0%; --trim-left-top: 0%; --trim-right-bottom: 0%; --trim-right-top: 0%; --trim-top-left: 0%; --trim-top-right: 0%; ; text-align: center }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_xrbwf3nhpy3dqg4izw1o, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_xrbwf3nhpy3dqg4izw1o { text-align: center }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_55n2pvhzjzl7jbibohz9, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_55n2pvhzjzl7jbibohz9 {  position: relative; --border-bottom: 1; --border-left: 0; --border-right: 0; --border-top: 1; --line-color-bottom: var(--tt-line-color); --line-color-left: var(--tt-line-color); --line-color-right: var(--tt-line-color); --line-color-top: var(--tt-line-color); --line-width-bottom: 0.05em; --line-width-left: 0.1em; --line-width-right: 0.1em; --line-width-top: 0.08em; --trim-bottom-left: 0%; --trim-bottom-right: 0%; --trim-left-bottom: 0%; --trim-left-top: 0%; --trim-right-bottom: 0%; --trim-right-top: 0%; --trim-top-left: 0%; --trim-top-right: 0%; ; text-align: center }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_qxckqs7ospve8ubhgfwt, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_qxckqs7ospve8ubhgfwt {  position: relative; --border-bottom: 1; --border-left: 0; --border-right: 0; --border-top: 0; --line-color-bottom: var(--tt-line-color); --line-color-left: var(--tt-line-color); --line-color-right: var(--tt-line-color); --line-color-top: var(--tt-line-color); --line-width-bottom: 0.08em; --line-width-left: 0.1em; --line-width-right: 0.1em; --line-width-top: 0.1em; --trim-bottom-left: 0%; --trim-bottom-right: 0%; --trim-left-bottom: 0%; --trim-left-top: 0%; --trim-right-bottom: 0%; --trim-right-top: 0%; --trim-top-left: 0%; --trim-top-right: 0%; ; text-align: left }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_r71fp15dahl38wt1pgp8, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_r71fp15dahl38wt1pgp8 {  position: relative; --border-bottom: 1; --border-left: 0; --border-right: 0; --border-top: 0; --line-color-bottom: var(--tt-line-color); --line-color-left: var(--tt-line-color); --line-color-right: var(--tt-line-color); --line-color-top: var(--tt-line-color); --line-width-bottom: 0.05em; --line-width-left: 0.1em; --line-width-right: 0.1em; --line-width-top: 0.1em; --trim-bottom-left: 0%; --trim-bottom-right: 0%; --trim-left-bottom: 0%; --trim-left-top: 0%; --trim-right-bottom: 0%; --trim-right-top: 0%; --trim-top-left: 0%; --trim-top-right: 0%; ; text-align: left }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_fol5l9nqbslnpnrn79yh, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_fol5l9nqbslnpnrn79yh { text-align: left }
    #tinytable_j4nojwoq2jpfxdhac56z td.tinytable_css_ltdgzpdpunfr6kvorlf8, #tinytable_j4nojwoq2jpfxdhac56z th.tinytable_css_ltdgzpdpunfr6kvorlf8 {  position: relative; --border-bottom: 1; --border-left: 0; --border-right: 0; --border-top: 1; --line-color-bottom: var(--tt-line-color); --line-color-left: var(--tt-line-color); --line-color-right: var(--tt-line-color); --line-color-top: var(--tt-line-color); --line-width-bottom: 0.05em; --line-width-left: 0.1em; --line-width-right: 0.1em; --line-width-top: 0.08em; --trim-bottom-left: 0%; --trim-bottom-right: 0%; --trim-left-bottom: 0%; --trim-left-top: 0%; --trim-right-bottom: 0%; --trim-right-top: 0%; --trim-top-left: 0%; --trim-top-right: 0%; ; text-align: left }
    </style>
    <div class="container">
      <table class="tinytable" id="tinytable_j4nojwoq2jpfxdhac56z" style="width: auto; margin-left: auto; margin-right: auto;" data-quarto-disable-processing='true'>
        &#10;        <thead>
              <tr>
                <th scope="col" data-row="0" data-col="1"> </th>
                <th scope="col" data-row="0" data-col="2">time + county</th>
                <th scope="col" data-row="0" data-col="3">time + lat-region</th>
                <th scope="col" data-row="0" data-col="4">time × lat-region</th>
              </tr>
        </thead>
        <tfoot><tr><td colspan='4'>+ p &lt; 0.1, * p &lt; 0.05, ** p &lt; 0.01, *** p &lt; 0.001</td></tr></tfoot>
        <tbody>
                <tr>
                  <td data-row="1" data-col="1">dark</td>
                  <td data-row="1" data-col="2">−0.125***</td>
                  <td data-row="1" data-col="3">−0.050***</td>
                  <td data-row="1" data-col="4">−0.042***</td>
                </tr>
                <tr>
                  <td data-row="2" data-col="1"></td>
                  <td data-row="2" data-col="2">(0.006)</td>
                  <td data-row="2" data-col="3">(0.006)</td>
                  <td data-row="2" data-col="4">(0.006)</td>
                </tr>
                <tr>
                  <td data-row="3" data-col="1">Num.Obs.</td>
                  <td data-row="3" data-col="2">1251900</td>
                  <td data-row="3" data-col="3">1251900</td>
                  <td data-row="3" data-col="4">1251900</td>
                </tr>
                <tr>
                  <td data-row="4" data-col="1">R2</td>
                  <td data-row="4" data-col="2">0.080</td>
                  <td data-row="4" data-col="3">0.013</td>
                  <td data-row="4" data-col="4">0.013</td>
                </tr>
                <tr>
                  <td data-row="5" data-col="1">R2 Within</td>
                  <td data-row="5" data-col="2">0.001</td>
                  <td data-row="5" data-col="3">0.001</td>
                  <td data-row="5" data-col="4"></td>
                </tr>
                <tr>
                  <td data-row="6" data-col="1">FE: county_name</td>
                  <td data-row="6" data-col="2">X</td>
                  <td data-row="6" data-col="3"></td>
                  <td data-row="6" data-col="4"></td>
                </tr>
                <tr>
                  <td data-row="7" data-col="1">FE: region4</td>
                  <td data-row="7" data-col="2"></td>
                  <td data-row="7" data-col="3">X</td>
                  <td data-row="7" data-col="4"></td>
                </tr>
        </tbody>
      </table>
    </div>
<!-- hack to avoid NA insertion in last line -->

## 7. Extensions — robustness

### 7.1 Spline df sweep

``` r
df_sweep <- sweep_spline_df(sample_itw, df_values = c(3L, 6L, 9L, 12L))
df_sweep
```

          df       coef          se         z       n
       <int>      <num>       <num>     <num>   <int>
    1:     3 -0.1232093 0.006098118 -20.20449 1251900
    2:     6 -0.1247573 0.006115058 -20.40165 1251900
    3:     9 -0.1247154 0.006115454 -20.39347 1251900
    4:    12 -0.1248106 0.006116819 -20.40450 1251900

``` r
ggplot(df_sweep, aes(df, coef)) +
  geom_pointrange(aes(ymin = coef - 1.96 * se,
                      ymax = coef + 1.96 * se)) +
  geom_hline(yintercept = 0, linetype = "dotted") +
  labs(x = "ns() degrees of freedom", y = expression(beta[d]),
       title = "VOD coefficient under varying time-spline flexibility") +
  theme_minimal()
```

<div id="fig-df-sweep">

![](vod_replication_files/figure-commonmark/fig-df-sweep-1.png)

Figure 2: β_d under varying spline flexibility. Stable estimates → time
control is not driving the result.

</div>

### 7.2 Civil dusk vs sunset as the darkness cutoff

``` r
darkness_def_sensitivity(sample_itw_all)
```

                           darkness_def       coef          se         z       n
                                 <char>      <num>       <num>     <num>   <int>
    1:       civil dusk (paper default) -0.1247573 0.006115058 -20.40165 1251900
    2: sunset-only (collapses twilight) -0.1085103 0.005637002 -19.24965 1406311

### 7.3 Time fixed-effects (5-min bins) instead of spline

``` r
time_fe_vod(sample_itw)
```

                                   spec      coef          se         z       n
                                 <char>     <num>       <num>     <num>   <int>
    1: time-FE (5-min bins) + county FE -0.125014 0.006116794 -20.43783 1251900

### 7.4 Per-year β_d

``` r
yearly <- yearly_vod(sample_itw)
yearly
```

        year        coef         se          z      n
       <int>       <num>      <num>      <num>  <int>
    1:  2011 -0.16488988 0.01410923 -11.686671 252173
    2:  2012 -0.14562030 0.01504972  -9.675951 216950
    3:  2013 -0.11059514 0.01625741  -6.802752 186539
    4:  2014 -0.07434691 0.01772165  -4.195258 154972
    5:  2015 -0.12961671 0.01868850  -6.935641 131390
    6:  2016 -0.11030992 0.01770652  -6.229903 143457
    7:  2017 -0.08659449 0.01606794  -5.389271 165557

``` r
ggplot(yearly, aes(year, coef)) +
  geom_pointrange(aes(ymin = coef - 1.96 * se,
                      ymax = coef + 1.96 * se)) +
  geom_hline(yintercept = 0, linetype = "dotted") +
  scale_x_continuous(breaks = yearly$year) +
  labs(x = "year", y = expression(beta[d])) +
  theme_minimal()
```

<div id="fig-yearly">

![](vod_replication_files/figure-commonmark/fig-yearly-1.png)

Figure 3: Year-by-year β_d. The negative effect should be visible in
each year.

</div>

### 7.5 Warm vs cold months

A test for whether driver-behavior changes across seasons could be
inflating the VOD effect.

``` r
season_split_vod(sample_itw)
```

               season        coef         se         z      n
               <char>       <num>      <num>     <num>  <int>
    1: cold (Oct–Mar) -0.09989971 0.01137216 -8.784584 620714
    2: warm (Apr–Sep) -0.13807469 0.01814098 -7.611202 631112

## 8. Diagnostics

``` r
data.table::data.table(
  stage = c("raw rows (post-cache)",
            "after attach_darkness (twilight kept)",
            "after dropping twilight",
            "after inter-twilight window filter"),
  n     = c(nrow(sample), nrow(sample_lit_all),
            nrow(sample_lit), nrow(sample_itw))
)
```

                                       stage       n
                                      <char>   <int>
    1:                 raw rows (post-cache) 9000152
    2: after attach_darkness (twilight kept) 9000152
    3:               after dropping twilight 8809930
    4:    after inter-twilight window filter 1251900

``` r
sessionInfo()
```

    R version 4.6.0 (2026-04-24)
    Platform: x86_64-pc-linux-gnu
    Running under: CachyOS

    Matrix products: default
    BLAS:   /usr/lib/libblas.so.3.12.0 
    LAPACK: /usr/lib/liblapack.so.3.12.0  LAPACK version 3.12.0

    locale:
     [1] LC_CTYPE=en_US.UTF-8       LC_NUMERIC=C              
     [3] LC_TIME=de_DE.UTF-8        LC_COLLATE=en_US.UTF-8    
     [5] LC_MONETARY=de_DE.UTF-8    LC_MESSAGES=en_US.UTF-8   
     [7] LC_PAPER=de_DE.UTF-8       LC_NAME=C                 
     [9] LC_ADDRESS=C               LC_TELEPHONE=C            
    [11] LC_MEASUREMENT=de_DE.UTF-8 LC_IDENTIFICATION=C       

    time zone: Europe/Berlin
    tzcode source: system (glibc)

    attached base packages:
    [1] splines   stats     graphics  grDevices utils     datasets  methods  
    [8] base     

    other attached packages:
     [1] rmarkdown_2.31     knitr_1.51         here_1.0.2         glue_1.8.1        
     [5] modelsummary_2.6.0 scales_1.4.0       ggplot2_4.0.3      fixest_0.14.1     
     [9] suncalc_0.5.1      hms_1.1.4          lubridate_1.9.5    dplyr_1.2.1       
    [13] data.table_1.18.4 

    loaded via a namespace (and not attached):
     [1] sandwich_3.1-1      generics_0.1.4      dreamerr_1.5.0     
     [4] lattice_0.22-9      digest_0.6.39       magrittr_2.0.5     
     [7] evaluate_1.0.5      grid_4.6.0          timechange_0.4.0   
    [10] RColorBrewer_1.1-3  fastmap_1.2.0       rprojroot_2.1.1    
    [13] jsonlite_2.0.0      backports_1.5.1     Formula_1.2-5      
    [16] stringmagic_1.2.0   numDeriv_2016.8-1.1 cli_3.6.6          
    [19] rlang_1.2.0         performance_0.17.0  tinytable_0.16.0   
    [22] withr_3.0.2         yaml_2.3.12         datawizard_1.3.1   
    [25] tools_4.6.0         checkmate_2.3.4     bayestestR_0.18.0  
    [28] vctrs_0.7.3         R6_2.6.1            zoo_1.8-15         
    [31] lifecycle_1.0.5     insight_1.5.1       pkgconfig_2.0.3    
    [34] pillar_1.11.1       gtable_0.3.6        Rcpp_1.1.1-1.1     
    [37] xfun_0.57           tibble_3.3.1        tidyselect_1.2.1   
    [40] parameters_0.29.0   farver_2.1.2        htmltools_0.5.9    
    [43] nlme_3.1-169        tables_0.9.33       labeling_0.4.3     
    [46] compiler_4.6.0      S7_0.2.2           

``` r
if (nzchar(Sys.which("quarto"))) {
  cat("\nquarto: ", system("quarto --version", intern = TRUE), "\n", sep = "")
}
```


    quarto: 1.9.37

## 9. What did we reproduce, and what’s still fragile?

- **Reproduced**: β_d \< 0, statistically significant; visual
  reproduction of the post-dusk drop in % black across all three
  Figure-2 panels; stability under varying spline df, season split, and
  per-year subsets.
- **Approximated, not literal**: paper uses pooled multi-state data for
  Table 2; we use TX only. Direction and magnitude should match within
  paper’s reported state-level sensitivity, but exact numbers will
  differ.
- **Absolute-level gap in Figure 2 vs the paper**: the paper’s TX panels
  sit around 20–30 % black, ours around 14–20 %. The paper (p. 3,
  footnote on Hispanic imputation) reclassifies Texas drivers with
  Hispanic surnames who were *recorded as white* — about 63 % of
  typically-Hispanic-named drivers were mis-labelled white in raw TX DPS
  data. Re-classifying them shrinks the “white” pool and so raises black
  share among (white, black) pairs. The Stanford CSV ships **without
  driver names**, so we can’t redo that imputation here. The *post-dusk
  drop* — which is the actual identifying signal for the test — is
  unaffected and reproduces cleanly.
- **Possible failure modes** (worth flagging when documenting
  reproductions): artificial street lighting reducing the
  natural-experiment validity; driver-behavior change across seasons;
  misrecorded race (the paper notes Texas DPS had this issue for
  Hispanic drivers — irrelevant here since we restrict to white/black).
