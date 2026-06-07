#!/usr/bin/env bash
# setup.sh — cross-platform (Linux + macOS) bootstrap for the
# Pierson et al. veil-of-darkness replication.
#
# Idempotent: re-runs only do work that's still missing.
#
# Usage:
#   ./setup.sh                # full setup (R packages + Quarto + data)
#   ./setup.sh --no-data      # skip the Stanford dataset download
#   ./setup.sh --no-quarto    # skip Quarto install (use existing one)
#   ./setup.sh --help

set -euo pipefail

# ---------- config ----------
QUARTO_VERSION="1.9.37"
TX_URL="https://stacks.stanford.edu/file/druid:yg821jf8611/yg821jf8611_tx_statewide_2020_04_01.csv.zip"
TX_ZIP="data/raw/tx_statewide_2020_04_01.csv.zip"
GAZ_URL="https://www2.census.gov/geo/docs/maps-data/data/gazetteer/2020_Gazetteer/2020_Gaz_counties_national.zip"
GAZ_ZIP="data/raw/2020_Gaz_counties_national.zip"
GAZ_TXT="data/raw/2020_Gaz_counties_national.txt"

DO_DATA=1
DO_QUARTO=1
for arg in "$@"; do
  case "$arg" in
    --no-data)    DO_DATA=0 ;;
    --no-quarto)  DO_QUARTO=0 ;;
    --help|-h)
      sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "unknown flag: $arg" >&2; exit 2 ;;
  esac
done

# ---------- helpers ----------
say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }
fail() { printf '\033[1;31mXX\033[0m  %s\n' "$*" >&2; exit 1; }

# ---------- detect OS / arch ----------
OS="$(uname -s)"
ARCH="$(uname -m)"
case "$OS" in
  Linux)   PLATFORM=linux ;;
  Darwin)  PLATFORM=macos ;;
  *) fail "unsupported OS: $OS  (this script targets Linux and macOS)" ;;
esac

# Map architecture to the suffix the Quarto release page uses
QUARTO_PKG=""
case "$PLATFORM:$ARCH" in
  linux:x86_64)         QUARTO_PKG="quarto-${QUARTO_VERSION}-linux-amd64.tar.gz" ;;
  linux:aarch64|linux:arm64) QUARTO_PKG="quarto-${QUARTO_VERSION}-linux-arm64.tar.gz" ;;
  macos:*)              QUARTO_PKG="quarto-${QUARTO_VERSION}-macos.tar.gz" ;;
  *) fail "unsupported platform/arch: $PLATFORM/$ARCH" ;;
esac

say "platform=$PLATFORM arch=$ARCH quarto_pkg=$QUARTO_PKG"

# ---------- check R ----------
if ! command -v Rscript >/dev/null 2>&1; then
  warn "R is not installed."
  case "$PLATFORM" in
    linux)
      cat <<EOF >&2
Install R with one of:
   Debian/Ubuntu :   sudo apt update && sudo apt install r-base
   Fedora        :   sudo dnf install R
   Arch          :   sudo pacman -S r
   CachyOS       :   sudo pacman -S r
   openSUSE      :   sudo zypper install R-base
EOF
      ;;
    macos)
      cat <<EOF >&2
Install R with one of:
   Homebrew      :   brew install --cask r
   Pkg installer :   https://cran.r-project.org/bin/macosx/
EOF
      ;;
  esac
  exit 1
fi

R_VER="$(Rscript -e 'cat(getRversion() >= "4.2")')"
if [ "$R_VER" != "TRUE" ]; then
  fail "need R >= 4.2; got $(Rscript -e 'cat(as.character(getRversion()))')"
fi
say "R OK: $(Rscript -e 'cat(as.character(getRversion()))')"

# ---------- install R packages ----------
say "installing R packages (via pak) — first run can take a few minutes …"
Rscript R/setup.R

# ---------- install Quarto CLI ----------
if [ "$DO_QUARTO" -eq 1 ]; then
  if command -v quarto >/dev/null 2>&1; then
    say "quarto already on PATH: $(quarto --version)"
  else
    QHOME="$HOME/.local/share/quarto"
    QBIN="$HOME/.local/bin"
    mkdir -p "$QHOME" "$QBIN"

    if [ -x "$QHOME/bin/quarto" ]; then
      say "quarto already installed in $QHOME"
    else
      QURL="https://github.com/quarto-dev/quarto-cli/releases/download/v${QUARTO_VERSION}/${QUARTO_PKG}"
      QTAR="data/raw/${QUARTO_PKG}"
      mkdir -p data/raw

      if [ ! -s "$QTAR" ]; then
        say "downloading Quarto $QUARTO_VERSION → $QTAR"
        curl -L --fail --retry 3 -o "$QTAR" "$QURL"
      else
        say "Quarto tarball already cached at $QTAR"
      fi

      say "extracting Quarto to $QHOME"
      rm -rf "$QHOME"
      mkdir -p "$QHOME"
      # the tarball top-level dir is "quarto-<version>"; strip one level
      tar -xzf "$QTAR" -C "$QHOME" --strip-components=1
    fi

    # Symlink into ~/.local/bin
    ln -sf "$QHOME/bin/quarto" "$QBIN/quarto"

    # Make Quarto usable in this shell session
    export PATH="$QBIN:$PATH"
    say "quarto installed: $(quarto --version)"

    # Friendly PATH reminder
    case ":$PATH:" in
      *":$QBIN:"*) : ;;
      *) warn "add $QBIN to your PATH permanently — for bash add to ~/.bashrc:"
         echo '       export PATH="$HOME/.local/bin:$PATH"' >&2 ;;
    esac
  fi
fi

# ---------- download dataset(s) ----------
mkdir -p data/raw data/processed output/figures

if [ "$DO_DATA" -eq 1 ]; then
  if [ -s "$TX_ZIP" ]; then
    say "TX dataset already cached at $TX_ZIP ($(du -h "$TX_ZIP" | cut -f1))"
  else
    say "downloading Texas State Patrol dataset → $TX_ZIP  (1.5–2 GB, several minutes)"
    curl -L --fail --retry 3 --progress-bar -o "$TX_ZIP" "$TX_URL" || {
      warn "download failed.  Manually fetch from openpolicing.stanford.edu/data/"
      warn "and place the file at $TX_ZIP, then re-run setup."
      exit 1
    }
  fi

  if [ -s "$GAZ_TXT" ]; then
    say "Census gazetteer already extracted at $GAZ_TXT"
  else
    if [ ! -s "$GAZ_ZIP" ]; then
      say "downloading 2020 Census Gazetteer (county centroids) → $GAZ_ZIP"
      curl -L --fail --retry 3 -o "$GAZ_ZIP" "$GAZ_URL"
    fi
    say "extracting gazetteer"
    # The zip contains a single .txt file; extract into data/raw/
    unzip -o -j -d data/raw "$GAZ_ZIP" >/dev/null
    # Normalize the extracted name (Census ships it with leading year prefix)
    if [ ! -f "$GAZ_TXT" ]; then
      mv data/raw/*counties_national*.txt "$GAZ_TXT" 2>/dev/null || true
    fi
    [ -s "$GAZ_TXT" ] || fail "gazetteer extraction failed; check data/raw/"
  fi
fi

# ---------- final sanity check ----------
say "verifying R libs load cleanly …"
Rscript -e 'invisible(lapply(c("data.table","dplyr","lubridate","hms","suncalc","fixest","ggplot2","modelsummary"), library, character.only = TRUE)); cat("R libs OK\n")'

if command -v quarto >/dev/null 2>&1; then
  say "quarto OK: $(quarto --version)"
fi

cat <<EOF

$(say "setup complete")

Next:
  quarto render vod_replication.qmd
  ./view.sh
EOF
