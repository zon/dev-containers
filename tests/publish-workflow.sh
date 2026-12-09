#!/bin/sh
set -eu

workflow=${1:-.github/workflows/publish.yml}
justfile=${2:-justfile}
action=${3:-.github/actions/publish-image/action.yml}
reusable=${4:-.github/workflows/publish-image.yml}
version_script=${5:-.github/scripts/version.sh}
versions_script=${6:-.github/scripts/versions.sh}

fail() {
  echo "publish workflow: $*" >&2
  exit 1
}

version_variable() {
  case "$1" in
    base) echo base_version ;;
    go) echo go_dev_version ;;
    terraform) echo terraform_dev_version ;;
    rust) echo rust_dev_version ;;
    bevy) echo bevy_dev_version ;;
  esac
}

job_block() {
  awk -v name="$1" '
    $0 == "  " name ":" { in_job = 1; next }
    in_job && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { exit }
    in_job { print }
  ' "$workflow"
}

count_of() {
  printf '%s\n' "$2" | grep -cF -- "$1" || true
}

images="base go terraform rust bevy"

for file in "$workflow" "$action" "$reusable" "$version_script" "$versions_script"; do
  [ -f "$file" ] || fail "$file does not exist"
done
[ -x "$version_script" ] || fail "$version_script is not executable"
[ -x "$versions_script" ] || fail "$versions_script is not executable"

grep -qF '  pull_request:' "$workflow" || fail "does not run on pull requests"
grep -qF '  workflow_dispatch:' "$workflow" || fail "does not run on manual dispatch"
grep -qF 'packages: write' "$workflow" || fail "cannot publish packages"
grep -qF 'concurrency:' "$workflow" || fail "does not serialize publishing runs"
for path in '.github/actions/publish-image/**' '.github/scripts/**' \
  '.github/workflows/publish-image.yml'; do
  grep -qF "$path" "$workflow" || fail "does not run when $path changes"
done

# Build, scan, and push live in the composite action; jobs live in the reusable
# workflow. Neither workflow should repeat them.
for file in "$workflow" "$reusable"; do
  for step in 'docker/metadata-action@' 'docker/build-push-action@' \
    'aquasecurity/trivy-action@' 'docker push'; do
    count=$(grep -cF "$step" "$file" || true)
    [ "$count" -eq 0 ] || fail "$file duplicates $step"
  done
done

verify=$(job_block verify)
[ -n "$verify" ] || fail "missing verify job"
printf '%s\n' "$verify" | grep -qF "if: github.event_name == 'pull_request'" \
  || fail "verify job does not run only on pull requests"
printf '%s\n' "$verify" | grep -qF 'run: .github/scripts/versions.sh >> "$GITHUB_OUTPUT"' \
  || fail "verify job does not resolve versions from the justfile"
count=$(count_of 'uses: ./.github/actions/publish-image' "$verify")
[ "$count" -eq 5 ] || fail "verify invokes the publish action $count times, expected 5"
count=$(count_of "push: 'false'" "$verify")
[ "$count" -eq 5 ] || fail "verify pushes $count images, expected 0"
count=$(count_of "skip-existing: 'false'" "$verify")
[ "$count" -eq 5 ] || fail "verify skips $count images, expected 0"
count=$(count_of 'Log in to GHCR' "$verify")
[ "$count" -eq 0 ] || fail "verify logs in to GHCR"

verify_order=$(printf '%s\n' "$verify" | awk '
  /^[[:space:]]+image: (base|go|terraform|rust|bevy)-dev$/ {
    sub(/^.*image: /, "")
    sub(/-dev$/, "")
    print
  }
')
[ "$verify_order" = "$(printf '%s\n' "$images" | tr ' ' '\n')" ] \
  || fail "verify builds images out of dependency order: $(printf '%s' "$verify_order" | tr '\n' ' ')"

for image in $images; do
  printf '%s\n' "$verify" | grep -qF "image: $image-dev" \
    || fail "verify does not build $image-dev"
  printf '%s\n' "$verify" | grep -qF "context: containers/$image" \
    || fail "verify does not build $image-dev from its context"
  printf '%s\n' "$verify" | grep -qF "containerfile: containers/$image/Containerfile" \
    || fail "verify does not build $image-dev from its Containerfile"
  printf '%s\n' "$verify" | grep -qF "version: \${{ steps.versions.outputs.$image }}" \
    || fail "verify does not use the $image-dev version from the justfile"
done

for image in $images; do
  block=$(job_block "$image")
  [ -n "$block" ] || fail "missing $image publish job"

  printf '%s\n' "$block" | grep -qF "if: github.event_name != 'pull_request'" \
    || fail "$image publish job runs on pull requests"
  printf '%s\n' "$block" | grep -qF 'uses: ./.github/workflows/publish-image.yml' \
    || fail "$image publish job does not call the reusable workflow"
  printf '%s\n' "$block" | grep -qF "image: $image-dev" \
    || fail "$image publish job does not build $image-dev"
  printf '%s\n' "$block" | grep -qF "context: containers/$image" \
    || fail "$image publish job does not build from its context"
  printf '%s\n' "$block" | grep -qF "containerfile: containers/$image/Containerfile" \
    || fail "$image publish job does not build from its Containerfile"
  if printf '%s\n' "$block" | grep -qF 'runs-on:'; then
    fail "$image publish job repeats the runner setup"
  fi
  if printf '%s\n' "$block" | grep -qF 'steps:'; then
    fail "$image publish job repeats the steps"
  fi
  count=$(count_of 'uses: ./.github/workflows/publish-image.yml' "$block")
  [ "$count" -eq 1 ] || fail "$image publish job calls the reusable workflow $count times"
done

block=$(job_block base)
if printf '%s\n' "$block" | grep -qF 'needs:'; then
  fail "base publish job has a dependency"
fi

block=$(job_block go)
printf '%s\n' "$block" | grep -qF 'needs: base' \
  || fail "go publish job does not wait for base-dev"

block=$(job_block terraform)
printf '%s\n' "$block" | grep -qF 'needs: go' \
  || fail "terraform publish job does not wait for go-dev"

block=$(job_block rust)
printf '%s\n' "$block" | grep -qF 'needs: base' \
  || fail "rust publish job does not wait for base-dev"

block=$(job_block bevy)
printf '%s\n' "$block" | grep -qF 'needs: rust' \
  || fail "bevy publish job does not wait for rust-dev"

grep -qF '  workflow_call:' "$reusable" || fail "reusable workflow is not callable"
for input in image context containerfile; do
  grep -qF "      $input:" "$reusable" \
    || fail "reusable workflow does not declare $input"
done
grep -qF 'runs-on: ubuntu-latest' "$reusable" \
  || fail "reusable workflow does not choose a runner"
grep -qF 'IMAGE: ${{ inputs.image }}' "$reusable" \
  || fail "reusable workflow does not pass the image to the version script"
grep -qF 'run: echo "value=$(.github/scripts/version.sh "$IMAGE")" >> "$GITHUB_OUTPUT"' "$reusable" \
  || fail "reusable workflow does not resolve the image version"
grep -qF 'Log in to GHCR' "$reusable" || fail "reusable workflow does not log in to GHCR"
grep -qF 'image: ${{ inputs.image }}' "$reusable" \
  || fail "reusable workflow does not build the requested image"
grep -qF 'context: ${{ inputs.context }}' "$reusable" \
  || fail "reusable workflow does not use the image context"
grep -qF 'containerfile: ${{ inputs.containerfile }}' "$reusable" \
  || fail "reusable workflow does not use the Containerfile"
grep -qF 'version: ${{ steps.version.outputs.value }}' "$reusable" \
  || fail "reusable workflow does not pass the resolved version"
count=$(grep -cF "push: 'true'" "$reusable" || true)
[ "$count" -eq 1 ] || fail "reusable workflow does not push"
count=$(grep -cF "skip-existing: 'true'" "$reusable" || true)
[ "$count" -eq 1 ] || fail "reusable workflow does not skip published tags"
count=$(grep -cF 'uses: ./.github/actions/publish-image' "$reusable" || true)
[ "$count" -eq 1 ] || fail "reusable workflow invokes the publish action $count times"

action_line=$(grep -nF 'uses: ./.github/actions/publish-image' "$reusable" | cut -d: -f1 | head -n 1)
checkout_line=$(grep -nF 'Check out the repository' "$reusable" | cut -d: -f1 | head -n 1)
version_line=$(grep -nF 'Resolve ${{ inputs.image }} version' "$reusable" | cut -d: -f1 | head -n 1)
login_line=$(grep -nF 'Log in to GHCR' "$reusable" | cut -d: -f1 | head -n 1)
[ -n "$action_line" ] && [ -n "$checkout_line" ] && [ -n "$version_line" ] && [ -n "$login_line" ] \
  || fail "reusable workflow is missing checkout, version resolution, login, or the action"
[ "$checkout_line" -lt "$version_line" ] || fail "reusable workflow resolves versions before checkout"
[ "$version_line" -lt "$action_line" ] || fail "reusable workflow uses the version before resolving it"
[ "$login_line" -lt "$action_line" ] || fail "reusable workflow invokes the action before login"

grep -qF 'using: composite' "$action" || fail "action is not composite"
for input in image context containerfile version push skip-existing; do
  grep -qF "  $input:" "$action" || fail "action does not declare $input"
done

grep -qF "if: inputs.skip-existing == 'true'" "$action" \
  || fail "action does not gate the published-tag check"
grep -qF 'docker manifest inspect "ghcr.io/${{ github.repository_owner }}/${{ inputs.image }}:${{ inputs.version }}"' "$action" \
  || fail "action does not inspect the version tag"
count=$(grep -cF "steps.exists.outputs.exists != 'true'" "$action" || true)
[ "$count" -eq 4 ] || fail "action guards $count steps on the tag, expected 4"

grep -qF 'images: ghcr.io/${{ github.repository_owner }}/${{ inputs.image }}' "$action" \
  || fail "action does not tag the image"
grep -qF 'type=raw,value=${{ inputs.version }},enable={{is_default_branch}}' "$action" \
  || fail "action does not tag its version"
grep -qF 'type=raw,value=latest,enable={{is_default_branch}}' "$action" \
  || fail "action does not tag latest"
grep -qF 'org.opencontainers.image.revision=${{ github.sha }}' "$action" \
  || fail "action does not record the source commit"

grep -qF 'context: ${{ inputs.context }}' "$action" \
  || fail "action does not use the image context"
grep -qF 'file: ${{ inputs.containerfile }}' "$action" \
  || fail "action does not use the Containerfile"
grep -qF 'platforms: linux/amd64' "$action" || fail "action does not build linux/amd64"
grep -qF 'push: false' "$action" || fail "action pushes before scanning"
grep -qF 'ghcr.io/${{ github.repository_owner }}/${{ inputs.image }}:${{ inputs.version }}' "$action" \
  || fail "action does not tag the image locally with its version"
grep -qF 'name: Scan ${{ inputs.image }} with Trivy' "$action" \
  || fail "action does not scan the image"
grep -qF 'severity: CRITICAL' "$action" || fail "action does not scan critical findings"
grep -qF "exit-code: '1'" "$action" || fail "action does not fail on findings"
grep -qF 'ignore-unfixed: true' "$action" || fail "action does not ignore unfixed findings"
grep -qF "if: inputs.push == 'true'" "$action" || fail "action does not gate pushing"
grep -qF 'docker push "$tag"' "$action" || fail "action does not push its tags"

for step in 'docker/metadata-action@' 'docker/build-push-action@' \
  'aquasecurity/trivy-action@'; do
  count=$(grep -cF "$step" "$action" || true)
  [ "$count" -eq 1 ] || fail "action uses $step $count times, expected 1"
done

for image in $images; do
  variable=$(version_variable "$image")
  expected=$(sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" "$justfile")
  [ -n "$expected" ] || fail "$justfile does not define $variable"

  actual=$("$version_script" "$image-dev" "$justfile")
  [ "$actual" = "$expected" ] \
    || fail "$image-dev version is '$actual', expected '$expected'"
done

expected_versions=$(for image in $images; do
  variable=$(version_variable "$image")
  value=$(sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" "$justfile")
  printf '%s=%s\n' "$image" "$value"
done)
actual_versions=$("$versions_script" "$justfile")
[ "$actual_versions" = "$expected_versions" ] \
  || fail "versions script does not match the justfile"

grep -qF 'ralph-rust' "$workflow" && fail "still builds ralph-rust"
grep -qF 'ralph-rust' "$reusable" && fail "still builds ralph-rust"
grep -qF 'ralph-rust' "$action" && fail "still builds ralph-rust"

echo "publish workflow checks passed"
