#!/usr/bin/env bash
# view.sh — open the rendered VOD replication report in your default browser.

set -eu

HTML="output/vod_replication.html"
MD="output/vod_replication.md"

if [ ! -f "$HTML" ] && [ ! -f "$MD" ]; then
  echo "no rendered output found — run:  quarto render vod_replication.qmd" >&2
  exit 1
fi

target="$HTML"
[ -f "$target" ] || target="$MD"

case "$(uname -s)" in
  Darwin)  open "$target" ;;
  Linux)
    if command -v xdg-open >/dev/null 2>&1; then
      xdg-open "$target" >/dev/null 2>&1 &
    elif [ -n "${BROWSER:-}" ]; then
      "$BROWSER" "$target" &
    else
      echo "no opener found.  Manually open:  $PWD/$target" >&2
      exit 1
    fi ;;
  *) echo "unsupported OS: $(uname -s).  Open manually: $PWD/$target" >&2; exit 1 ;;
esac
