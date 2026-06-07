# Veil of Darkness — Session 4 replication

Reproduces the veil-of-darkness (VOD) analysis from Pierson et al. 2020 ("A
large-scale analysis of racial disparities in police stops across the United
States") for the Texas State Patrol subset that backs Figure 2 of the paper.

## Quick start

```bash
./setup.sh                       # installs R packages, Quarto CLI, downloads data
quarto render vod_replication.qmd
./view.sh                        # opens output/vod_replication.html
```

Works on Linux (x86_64 / aarch64) and macOS (Intel / Apple Silicon). No sudo
required for the Quarto install — it lands in `~/.local/share/quarto`.

## What gets produced

- `output/vod_replication.html` — self-contained literate report
- `output/figures/figure2.png` — three-panel reproduction of paper Fig. 2
- `output/table2.csv` and `output/table2.html` — Table 2-style coefficient table

## Layout

```
R/           helper modules (setup, data, sun, vod, extensions)
data/raw/    cached downloads (Stanford TX + Census Gazetteer)
data/processed/  filtered analysis sample (RDS)
output/      Quarto-rendered HTML + figures + tables
```

## Knobs

- `SAMPLE_FRAC` env var (e.g. `SAMPLE_FRAC=0.25 quarto render ...`) — sample
  the analysis frame when memory is tight. Default 1.0 (full TX).
- `./setup.sh --no-data` — skip the Stanford download (e.g. when the file is
  already in `data/raw/`).
