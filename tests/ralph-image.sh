#!/bin/sh
set -eu

justfile=${1:-justfile}
workflow=${2:-.github/workflows/publish.yml}
containers=${3:-containers}

fail() {
  echo "ralph image: $*" >&2
  exit 1
}

for file in "$justfile" "$workflow"; do
  grep -qF 'ralph-rust' "$file" \
    && fail "$file still names the ralph-rust image"
  grep -qF 'ghcr.io/zon/ralph' "$file" \
    && fail "$file still builds from the Ralph image"
done

for containerfile in "$containers"/*/Containerfile; do
  [ -f "$containerfile" ] || continue
  awk '
    /^[[:space:]]*[Ff][Rr][Oo][Mm][[:space:]]/ {
      image = $0
      sub(/^[[:space:]]*[Ff][Rr][Oo][Mm][[:space:]]+/, "", image)
      while (image ~ /^--[^[:space:]]+[[:space:]]+/) {
        sub(/^--[^[:space:]]+[[:space:]]+/, "", image)
      }
      sub(/[[:space:]].*$/, "", image)
      if (image ~ /(^|\/)ralph(-[^\/]*)?(:[^\/]*)?(@.*)?$/) {
        print FILENAME ": " $0
        bad = 1
      }
    }
    END { exit bad }
  ' "$containerfile" || fail "$containerfile builds from the Ralph image"
done

echo "ralph image checks passed"
