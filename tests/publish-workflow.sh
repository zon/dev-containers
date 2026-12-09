#!/bin/sh
set -eu

workflow=${1:-.github/workflows/publish.yml}
justfile=${2:-justfile}

fail() {
  echo "publish workflow: $*" >&2
  exit 1
}

version_variable() {
  case "$1" in
    base) echo base_version ;;
    go) echo go_dev_version ;;
    rust) echo rust_dev_version ;;
    bevy) echo bevy_dev_version ;;
  esac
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

matrix_versions=$(awk '
  /^[[:space:]]+matrix:/ { in_matrix = 1; next }
  in_matrix && /^[[:space:]]*- image:/ { image = $3; next }
  in_matrix && /^[[:space:]]+version:/ {
    version = $2
    gsub(/"/, "", version)
    print image, version
  }
' "$workflow")

for image in base go rust bevy; do
  variable=$(version_variable "$image")
  expected=$(sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" "$justfile")
  [ -n "$expected" ] || fail "$justfile does not define $variable"

  actual=$(printf '%s\n' "$matrix_versions" | awk -v name="$image-dev" '$1 == name { print $2 }')
  [ "$actual" = "$expected" ] \
    || fail "$image-dev version is '${actual:-missing}', expected '$expected'"
done

grep -qF 'type=raw,value=${{ matrix.version }},enable={{is_default_branch}}' "$workflow" \
  || fail "does not tag each image with its own version"
grep -qF 'type=raw,value=latest,enable={{is_default_branch}}' "$workflow" \
  || fail "does not tag latest"

grep -qF 'org.opencontainers.image.revision=${{ github.sha }}' "$workflow" \
  || fail "does not record the source commit in the revision label"
grep -qF 'labels: ${{ steps.meta.outputs.labels }}' "$workflow" \
  || fail "does not apply the resolved labels to the image"

grep -qF 'ralph-rust' "$workflow" && fail "still builds ralph-rust"

echo "publish workflow checks passed"
