#!/bin/sh
set -eu

workflow=${1:-.github/workflows/publish.yml}

fail() {
  echo "publish workflow: $*" >&2
  exit 1
}

grep -qF '  pull_request:' "$workflow" || fail "does not run on pull requests"
grep -qF '  workflow_dispatch:' "$workflow" || fail "does not run on manual dispatch"
grep -qF 'platforms: linux/amd64' "$workflow" || fail "does not build linux/amd64"
grep -qF 'push: false' "$workflow" || fail "build step pushes before scanning"
grep -qF "if: github.event_name != 'pull_request'" "$workflow" \
  || fail "push step does not skip pull requests"
grep -qF 'docker push' "$workflow" || fail "does not push built images"

actual=$(awk '
  /^[[:space:]]+matrix:/ { in_matrix = 1; next }
  in_matrix && /^[[:space:]]*- image:/ { print $3 }
' "$workflow" | sort)

expected=$(printf '%s\n' base-dev go-dev rust-dev bevy-dev | sort)
[ "$actual" = "$expected" ] || fail "matrix images are: $(echo $actual)"

for image in base go rust bevy; do
  grep -qF "context: containers/$image" "$workflow" \
    || fail "missing $image-dev build context"
  grep -qF "file: containers/$image/Containerfile" "$workflow" \
    || fail "missing $image-dev Containerfile"
done

grep -qF 'ralph-rust' "$workflow" && fail "still builds ralph-rust"

echo "publish workflow checks passed"
