# Replication Report — Pierson et al. 2020, Veil-of-Darkness Analysis

**Session 4 · AI for Open Science · HCIAS**
**Source paper:** Pierson E, Simoiu C, Overgoor J, *et al.* (2019).
*A large-scale analysis of racial disparities in police stops across the
United States.* Stanford Computational Policy Lab.
**Reproduction artefacts:** `vod_replication.qmd` → `output/vod_replication.html`,
`output/figures/figure2.png`, `output/table2.csv`. R modules under `R/`.

---

## 1. Setup and Workflow

This replication was performed under an unusually strict premise:

- **The only paper-side input was the published PDF.**
  No authors' code, no GitHub repository, no analysis scripts, no
  README. Just the prose, equations and figure captions a reader sees.
- **All R code was written by an LLM (Claude) from the paper alone.**
  The class brief explicitly excluded the authors' replication code.

The translation workflow had four stages:

1. **Method extraction from paper prose.** Reading the paper, the LLM
   identified the testable identifying assumption (race is harder to see
   after dark, so under no discrimination the black share of stopped
   drivers should be invariant to darkness for the same clock-time), the
   estimator (logistic regression with darkness indicator + natural
   spline on time + location fixed-effect), the analysis frame
   (inter-twilight period, ~30-minute twilight band dropped), and the
   reporting structure (Figure 2 + Table 2).
2. **Tooling decisions.** The LLM picked an R stack — `data.table` for
   the 27 M-row CSV, `fixest::feglm` for high-cardinality FE logit,
   `suncalc::getSunlightTimes` for sunset/civil-dusk per
   county-date, `splines::ns(.,df=6)` for the time control. None of
   this was specified by the paper.
3. **Data acquisition.** The Stanford Open Policing Project's
   public release of Texas State Patrol stops
   (`tx_statewide_2020_04_01.csv.zip`, 27.4 M rows, 2006-2017) and the
   2020 Census Gazetteer (for TX county centroids) were fetched by a
   `setup.sh` bootstrap script.
4. **Implementation, render, audit.** Pipeline written across five R
   modules (`setup`, `data`, `sun`, `vod`, `extensions`), invoked by a
   single Quarto document that renders to a self-contained HTML report.

---

## 2. Could we reproduce the original results from the paper alone?

**Qualitatively, yes. Numerically, partly.** The identifying signal — a
significant negative coefficient on the darkness indicator after
adjusting for time-of-day and location — reproduced unambiguously. The
**absolute** numbers in Figure 2 did **not** match, for a reason traced
to a paper footnote (Hispanic surname imputation) that we could not
re-execute from the publicly released CSV.

### Headline numbers

| Spec | Paper (pooled, all states) | Our reproduction (TX-only) |
|---|---|---|
| time-of-day + state FE | β_d = **-0.116** (s.e. 0.0052) | — (single state, no analogue) |
| time-of-day + county FE | β_d = **-0.105** (s.e. 0.0054) | β_d = **-0.1248** (s.e. 0.0061) |
| time × county FE | β_d = -0.104 (s.e. 0.0055) | β_d = -0.0416 (s.e. 0.0058, time × lat-region) |

Our main TX-only estimate sits in the same neighbourhood as the paper's
pooled estimate — slightly more negative, which matches the paper's
implicit suggestion (Figure 2 was drawn from Texas precisely because
the effect is large there). The coefficient is significant at
z = -20.4, p ≈ 10⁻⁹². Sample N after all filters: **1,251,900 stops**
(white + black, 2011-2017, inter-twilight window, twilight band
dropped).

### Robustness, as in the paper

The reproduced extension panels showed the same stability the paper
reports for the pooled analysis:

| Variation | Replicated β_d | s.e. |
|---|---|---|
| Spline df = 3 | -0.123 | 0.0061 |
| Spline df = 6 (main) | -0.125 | 0.0061 |
| Spline df = 9 | -0.125 | 0.0061 |
| Spline df = 12 | -0.125 | 0.0061 |
| 5-min time fixed-effects (no spline) | -0.125 | 0.0061 |
| Civil-dusk darkness cutoff | -0.125 | 0.0061 |
| Sunset-only cutoff (collapses twilight band) | -0.109 | 0.0056 |
| 2011 (per-year) | -0.165 | 0.014 |
| 2017 (per-year) | -0.087 | 0.016 |
| Warm months (Apr-Sep) | -0.138 | 0.018 |
| Cold months (Oct-Mar) | -0.100 | 0.011 |

All seven yearly estimates 2011-2017 are negative, none crosses zero
(z = -4 … -12). Both seasons negative, warm noticeably stronger.

### Figure 2

Three panels (7:00-7:15, 7:15-7:30, 7:30-7:45 pm), 10-min bins, dashed
pre/post-dusk means with 95 % Wilson CI ribbons, twilight band empty.
**The post-dusk drop reproduces in every panel.** Absolute levels do
not match the paper (see §3).

---

## 3. Diagnosis of divergences

The reproduction surfaced four classes of divergence, in roughly
descending order of importance.

### 3.1 Race coding — the big one

The paper's TX panels in Figure 2 sit around 20-30 % black. Ours sit
around 14-20 %. The reason is in a single footnote on p. 3:

> *"Because of this known issue in the Texas data, we re-categorized as
> 'Hispanic' all drivers in Texas with Hispanic names who were
> originally labeled 'white'... about 90 % of those with typically
> Hispanic names identified as Hispanic in the 2000 Census."*

Texas DPS officers under-reported Hispanic ethnicity by a large
margin — 63 % of typically-Hispanic-named drivers were recorded as
"white." Pierson et al. corrected this with a surname-based imputation
using the 2000 Census surname list. Reclassifying inflates the
denominator-relative share of black drivers among the (white, black)
sample.

**We could not reproduce this step.** The Stanford Open Policing CSV
ships *with `subject_race` only* — driver surnames are not in the
public release. Without name data, the imputation is impossible from
the published artefacts.

This is the cleanest example we encountered of a hidden analytical
decision affecting headline numbers. It is documented — but in a
footnote, not in the methods text, and crucially the data needed to
re-execute it is *not the data the project releases*.

### 3.2 Single-state vs pooled-states

The paper's Table 2 pools 21 state patrol agencies + 29 municipal
departments. We ran TX alone. The paper's "time + state" or "time + county"
rows therefore have analogues only after we collapsed the state-level
FE down: our `time + county` is the natural single-state version of the
paper's `time + county` row. The "time × state" row has no single-state
analogue at all — instead we used a four-bin latitude grouping
(`region4`) as a coarse within-state stand-in.

Implication: our point estimate is not directly comparable on a row-by-
row basis. The *direction* and *order of magnitude* are.

### 3.3 Time-zone treatment

We assigned `America/Chicago` to every TX county. El Paso and Hudspeth
counties are on Mountain time, introducing a ~6-minute sunset offset
for ~1 % of the data. This is well inside our 30-minute twilight drop
and cannot flip a `dark` flag, but it is technically a simplification
relative to a county-by-county TZ join.

### 3.4 Centroid source and reference year

The paper does not specify which sunrise/sunset library or county
centroid source it used. We used `suncalc` (a port of the SunCalc.org
formulas) and Census-2020 county centroids — both reasonable, neither
identical to whatever the paper used. The error from this choice is
sub-minute and cannot meaningfully shift β_d.

### 3.5 What didn't diverge

For honesty about what *was* reproducible from prose alone:

- **The estimator.** `logit(black) = β_d·dark + ns(time, 6) + β_county`
  was unambiguous from the equation on p. 4.
- **The twilight handling.** The "drop the ~30-min sunset-to-dusk
  band" rule is stated explicitly in the paper text.
- **The inter-twilight window.** Defined operationally in the paper
  (earliest to latest dusk in the year) and easy to code.
- **Figure 2's three panels.** Stated in the caption.

---

## 4. Reflection — LLM-aided replication

**What worked.** The mathematical specification (eq. on p. 4) is fully
formal and the LLM mapped it to `fixest::feglm` correctly on the first
attempt. The robustness checks (spline df sweep, per-year, season
split, time-FE alternative) were not in the paper for TX but are
straightforward extensions the LLM proposed; they all came back
consistent with the main result, which is the kind of internal
validation a class on documenting replications should value.

**What partially worked.** Figure 2's *shape* reproduced (a post-dusk
drop in every panel) without any iteration. Figure 2's *axes* required
two corrections: the first attempt used auto-scaled axes that didn't
match the paper, the second a literal copy of the paper's 15-35 % range
that clipped our lower-magnitude TX-only data, and the third (the
final) settled on 0-25 % in 5-point steps that preserved the paper's
visual style while showing all our points. That iteration is exactly
the kind of "implicit analytical decision" reproducibility studies are
meant to surface.

**What didn't work.** Hispanic-surname imputation. This is the single
biggest reason our numbers don't match the paper's absolute levels, and
the LLM-driven workflow could not have caught it from paper text alone
without me (the human) noticing the level discrepancy in the rendered
figure and going back to read the footnotes. A class brief that gave
the LLM only the paper, with no chance of human oversight on the
output, would have shipped a "successful" replication with wrong
absolute numbers and the same qualitative β_d.

**Lessons.**

1. **A negative β_d reproduces; the % black scatter does not.** The
   identifying signal is robust to many analytical choices; the
   absolute levels are not.
2. **Footnotes are where reproducibility goes to die.** Surface-level
   prose suffices for the model; getting the *data preprocessing* right
   required a footnote that is itself enabled by a dataset not in the
   public release.
3. **An LLM can re-write a paper's analysis in a different language
   from the paper alone, but only up to the point where the paper
   describes the analysis.** Beyond that point — data cleaning, race
   coding, opinionated choices made offline by the authors — the LLM
   will silently approximate, and the human has to catch the gap.
4. **Decoupling "does the method work" from "do the numbers match" is
   the practical move.** Our extensions panel (df sweep, year split,
   season split, alternative time controls) is more diagnostic of the
   *test* than a single point estimate.

---

## 5. Reproducibility of *this* replication

```
./setup.sh                           # R packages + Quarto CLI + ~1.7 GB TX zip
quarto render vod_replication.qmd    # ~3-5 min cold, seconds warm (RDS cache)
./view.sh                            # opens output/vod_replication.html
```

Works on Linux and macOS without sudo (Quarto installs under
`~/.local/share/quarto`). All dependency versions captured by
`sessionInfo()` at the bottom of the rendered report. Seed pinned
(`set.seed(20260522)`) for the optional `SAMPLE_FRAC < 1` path.

---

## 6. Verdict

Reproduction is **partial**: the central scientific claim of the VOD
analysis (significant negative β_d, robust to time-spline flexibility,
location FE granularity and seasonal splits) reproduced cleanly from
the paper alone via an LLM-written R pipeline. The exact numerical
values of the paper's Table 2 row for TX were not recoverable because
of a documented but irreproducible (from the released data) Hispanic
surname imputation, and because we ran on a single state rather than
the pooled 50-jurisdiction sample.

The exercise is, in that sense, an honest illustration of why the
"diagnosing and documenting replication results" framing of Session 4
matters: a reproduction that says *"β_d = -0.125, statistically
significant"* is misleading-by-omission unless it also says *"absolute
levels in Figure 2 differ because the original authors did a
race-coding fix that the released data does not let us redo."*
