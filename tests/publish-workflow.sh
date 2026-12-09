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

version_environment() {
  case "$1" in
    base) echo BASE_VERSION ;;
    go) echo GO_DEV_VERSION ;;
    rust) echo RUST_DEV_VERSION ;;
    bevy) echo BEVY_DEV_VERSION ;;
  esac
}

images="base go rust bevy"

grep -qF '  pull_request:' "$workflow" || fail "does not run on pull requests"
grep -qF '  workflow_dispatch:' "$workflow" || fail "does not run on manual dispatch"
grep -qF 'platforms: linux/amd64' "$workflow" || fail "does not build linux/amd64"
grep -qF 'push: false' "$workflow" || fail "build step pushes before scanning"
grep -qF "if: github.event_name != 'pull_request'" "$workflow" \
  || fail "push step does not skip pull requests"
grep -qF 'docker push' "$workflow" || fail "does not push built images"

order=$(awk '
  /^[[:space:]]+context: containers\// {
    sub(/^.*containers\//, "")
    sub(/\/.*$/, "")
    print
  }
' "$workflow")

for image in $images; do
  grep -qF "context: containers/$image" "$workflow" \
    || fail "missing $image-dev build context"
  grep -qF "file: containers/$image/Containerfile" "$workflow" \
    || fail "missing $image-dev Containerfile"

  count=$(printf '%s\n' "$order" | grep -cx "$image" || true)
  [ "$count" -eq 1 ] || fail "builds $image-dev $count times"
done

line_of() {
  printf '%s\n' "$order" | grep -nx "$1" | cut -d: -f1
}

base_line=$(line_of base)
go_line=$(line_of go)
rust_line=$(line_of rust)
bevy_line=$(line_of bevy)

[ "$base_line" -lt "$go_line" ] || fail "builds go-dev before base-dev"
[ "$base_line" -lt "$rust_line" ] || fail "builds rust-dev before base-dev"
[ "$rust_line" -lt "$bevy_line" ] || fail "builds bevy-dev before rust-dev"

for image in $images; do
  variable=$(version_variable "$image")
  environment=$(version_environment "$image")
  expected=$(sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" "$justfile")
  [ -n "$expected" ] || fail "$justfile does not define $variable"

  actual=$(sed -n "s/^[[:space:]]*${environment}: \"\([^\"]*\)\"$/\1/p" "$workflow")
  [ "$actual" = "$expected" ] \
    || fail "$image-dev version is '${actual:-missing}', expected '$expected'"

  grep -qF 'type=raw,value=${{ env.'"$environment"' }},enable={{is_default_branch}}' "$workflow" \
    || fail "$image-dev does not tag its own version"
  grep -qF "$image-dev:\${{ env.$environment }}" "$workflow" \
    || fail "$image-dev is not tagged locally with its version"
done

grep -qF 'type=raw,value=latest,enable={{is_default_branch}}' "$workflow" \
  || fail "does not tag latest"

revision_count=$(grep -cF 'org.opencontainers.image.revision=${{ github.sha }}' "$workflow" || true)
[ "$revision_count" -eq 4 ] \
  || fail "records the source commit $revision_count times, expected 4"
label_count=$(grep -cF 'labels: ${{ steps.meta-' "$workflow" || true)
[ "$label_count" -eq 4 ] \
  || fail "applies resolved labels $label_count times, expected 4"

trivy_count=$(grep -cF 'uses: aquasecurity/trivy-action@' "$workflow" || true)
[ "$trivy_count" -eq 4 ] || fail "runs Trivy $trivy_count times, expected 4"
scan_count=$(grep -cF 'severity: CRITICAL' "$workflow" || true)
[ "$scan_count" -eq 4 ] || fail "scans $scan_count images with Trivy, expected 4"
exit_count=$(grep -cF "exit-code: '1'" "$workflow" || true)
[ "$exit_count" -eq 4 ] \
  || fail "sets the Trivy exit code $exit_count times, expected 4"

push_line=$(grep -nF 'name: Push images' "$workflow" | cut -d: -f1 | head -n 1 || true)
[ -n "$push_line" ] || fail "does not push built images"

for image in $images; do
  build_line=$(grep -nF "name: Build $image-dev" "$workflow" | cut -d: -f1 | head -n 1 || true)
  scan_line=$(grep -nF "name: Scan $image-dev with Trivy" "$workflow" | cut -d: -f1 | head -n 1 || true)
  [ -n "$build_line" ] || fail "does not build $image-dev"
  [ -n "$scan_line" ] || fail "does not scan $image-dev with Trivy"
  [ "$build_line" -lt "$scan_line" ] || fail "scans $image-dev before building it"
  [ "$scan_line" -lt "$push_line" ] || fail "pushes before scanning $image-dev"

  image_ref='image-ref: ${{ fromJSON(steps.meta-'"$image"'.outputs.json).tags[0] }}'
  grep -qF "$image_ref" "$workflow" || fail "does not scan the $image-dev image"
done

grep -qF 'ralph-rust' "$workflow" && fail "still builds ralph-rust"

echo "publish workflow checks passed"
