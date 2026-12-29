#!/bin/sh
set -eu

workflow=${1:-.github/workflows/publish.yml}
justfile=${2:-justfile}
action=${3:-.github/actions/publish-image/action.yml}
reusable=${4:-.github/workflows/publish-image.yml}
version_script=${5:-.github/scripts/version.sh}
versions_script=${6:-.github/scripts/versions.sh}
ci=${7:-.github/workflows/ci.yml}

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

for file in "$workflow" "$action" "$reusable" "$version_script" "$versions_script" "$ci" scripts/check-version.sh scripts/release-version.sh scripts/release.sh; do
  [ -f "$file" ] || fail "$file does not exist"
done
for script in scripts/check-version.sh scripts/release-version.sh scripts/release.sh; do
  [ -x "$script" ] || fail "$script is not executable"
done
[ -x "$version_script" ] || fail "$version_script is not executable"
[ -x "$versions_script" ] || fail "$versions_script is not executable"

for branch in dev main; do
  grep -qF "      - $branch" "$workflow" || fail "does not run on push to $branch"
done
grep -qF '  pull_request:' "$workflow" || fail "does not run on pull requests"
grep -qF '  workflow_dispatch:' "$workflow" || fail "does not run on manual dispatch"
grep -qF 'packages: write' "$workflow" || fail "cannot publish packages"
grep -qF 'contents: write' "$workflow" || fail "cannot push release tags"
grep -qF 'concurrency:' "$workflow" || fail "does not serialize publishing runs"
for path in 'containers/**' '.github/actions/publish-image/**' '.github/scripts/**' \
  '.github/workflows/publish-image.yml' 'justfile' 'scripts/**'; do
  grep -qF "$path" "$workflow" || fail "does not run when $path changes"
done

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

check=$(job_block check)
[ -n "$check" ] || fail "missing version check job"
printf '%s\n' "$check" | grep -qF 'scripts/check-version.sh origin/main HEAD' \
  || fail "check job does not check dev changes against main"
printf '%s\n' "$check" | grep -qF 'scripts/check-version.sh "$BASE" HEAD' \
  || fail "check job does not check prod changes against the previous main commit"
printf '%s\n' "$check" | grep -qF 'fetch-depth: 0' \
  || fail "check job does not fetch history for version comparisons"

for image in $images; do
  block=$(job_block "$image")
  [ -n "$block" ] || fail "missing $image publish job"

  printf '%s\n' "$block" | grep -qF "github.ref == 'refs/heads/dev'" \
    || fail "$image publish job does not run on dev"
  printf '%s\n' "$block" | grep -qF "github.ref == 'refs/heads/main'" \
    || fail "$image publish job does not run on main"
  printf '%s\n' "$block" | grep -qF 'uses: ./.github/workflows/publish-image.yml' \
    || fail "$image publish job does not call the reusable workflow"
  printf '%s\n' "$block" | grep -qF "mode: \${{ github.ref_name == 'dev' && 'dev' || 'prod' }}" \
    || fail "$image publish job does not select dev or prod mode"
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
printf '%s\n' "$block" | grep -qF 'needs: check' \
  || fail "base publish job does not wait for the version check"

block=$(job_block go)
printf '%s\n' "$block" | grep -qF 'needs: base' \
  || fail "go publish job does not wait for base-dev"
printf '%s\n' "$block" | grep -qF 'parent: base-dev' \
  || fail "go publish job does not name its parent"
printf '%s\n' "$block" | grep -qF 'parent-arg: BASE_IMAGE' \
  || fail "go publish job does not name its parent build argument"

block=$(job_block terraform)
printf '%s\n' "$block" | grep -qF 'needs: go' \
  || fail "terraform publish job does not wait for go-dev"
printf '%s\n' "$block" | grep -qF 'parent: go-dev' \
  || fail "terraform publish job does not name its parent"
printf '%s\n' "$block" | grep -qF 'parent-arg: GO_IMAGE' \
  || fail "terraform publish job does not name its parent build argument"

block=$(job_block rust)
printf '%s\n' "$block" | grep -qF 'needs: base' \
  || fail "rust publish job does not wait for base-dev"

block=$(job_block bevy)
printf '%s\n' "$block" | grep -qF 'needs: rust' \
  || fail "bevy publish job does not wait for rust-dev"
printf '%s\n' "$block" | grep -qF 'parent: rust-dev' \
  || fail "bevy publish job does not name its parent"
printf '%s\n' "$block" | grep -qF 'parent-arg: RUST_IMAGE' \
  || fail "bevy publish job does not name its parent build argument"

grep -qF '  workflow_call:' "$reusable" || fail "reusable workflow is not callable"
for input in mode image context containerfile parent parent-arg; do
  grep -qF "      $input:" "$reusable" \
    || fail "reusable workflow does not declare $input"
done
grep -qF 'runs-on: ubuntu-latest' "$reusable" \
  || fail "reusable workflow does not choose a runner"
grep -qF 'fetch-depth: 0' "$reusable" \
  || fail "reusable workflow does not fetch tags"
grep -qF 'fetch-tags: true' "$reusable" \
  || fail "reusable workflow does not fetch tags"
grep -qF 'scripts/release-version.sh "$MODE" "$IMAGE" >> "$GITHUB_OUTPUT"' "$reusable" \
  || fail "reusable workflow does not resolve the image release"
grep -qF 'steps.release.outputs.publish' "$reusable" \
  || fail "reusable workflow does not gate steps on the release check"
grep -qF 'Log in to GHCR' "$reusable" || fail "reusable workflow does not log in to GHCR"
grep -qF 'image: ${{ inputs.image }}' "$reusable" \
  || fail "reusable workflow does not build the requested image"
grep -qF 'context: ${{ inputs.context }}' "$reusable" \
  || fail "reusable workflow does not use the image context"
grep -qF 'containerfile: ${{ inputs.containerfile }}' "$reusable" \
  || fail "reusable workflow does not use the Containerfile"
grep -qF 'version: ${{ steps.release.outputs.version }}' "$reusable" \
  || fail "reusable workflow does not pass the resolved version"
grep -qF 'channel-tag: ${{ steps.release.outputs.channel }}' "$reusable" \
  || fail "reusable workflow does not pass the channel tag"
grep -qF 'build-args: ${{ steps.parent.outputs.build-args }}' "$reusable" \
  || fail "reusable workflow does not pass the dev parent build argument"
grep -qF "skip-existing: \${{ inputs.mode == 'prod' && 'true' || 'false' }}" "$reusable" \
  || fail "reusable workflow does not skip existing prod versions"
grep -qF 'git tag "$GIT_TAG"' "$reusable" \
  || fail "reusable workflow does not create a release tag"
grep -qF 'git push origin "refs/tags/$GIT_TAG"' "$reusable" \
  || fail "reusable workflow does not push a release tag"
count=$(grep -cF "push: 'true'" "$reusable" || true)
[ "$count" -eq 1 ] || fail "reusable workflow does not push"
count=$(grep -cF 'uses: ./.github/actions/publish-image' "$reusable" || true)
[ "$count" -eq 1 ] || fail "reusable workflow invokes the publish action $count times"

action_line=$(grep -nF 'uses: ./.github/actions/publish-image' "$reusable" | cut -d: -f1 | head -n 1)
checkout_line=$(grep -nF 'Check out the repository' "$reusable" | cut -d: -f1 | head -n 1)
version_line=$(grep -nF 'Resolve ${{ inputs.image }} release' "$reusable" | cut -d: -f1 | head -n 1)
login_line=$(grep -nF 'Log in to GHCR' "$reusable" | cut -d: -f1 | head -n 1)
[ -n "$action_line" ] && [ -n "$checkout_line" ] && [ -n "$version_line" ] && [ -n "$login_line" ] \
  || fail "reusable workflow is missing checkout, release resolution, login, or the action"
[ "$checkout_line" -lt "$version_line" ] || fail "reusable workflow resolves versions before checkout"
[ "$version_line" -lt "$action_line" ] || fail "reusable workflow uses the release before resolving it"
[ "$login_line" -lt "$action_line" ] || fail "reusable workflow invokes the action before login"

grep -qF 'using: composite' "$action" || fail "action is not composite"
for input in image context containerfile version channel-tag build-args push skip-existing; do
  grep -qF "  $input:" "$action" || fail "action does not declare $input"
done
grep -qF 'published:' "$action" || fail "action does not expose whether it published"

grep -qF "if: inputs.skip-existing == 'true'" "$action" \
  || fail "action does not gate the published-tag check"
grep -qF 'docker manifest inspect "ghcr.io/${{ github.repository_owner }}/${{ inputs.image }}:${{ inputs.version }}"' "$action" \
  || fail "action does not inspect the version tag"
count=$(grep -cF "steps.exists.outputs.exists != 'true'" "$action" || true)
[ "$count" -eq 4 ] || fail "action guards $count steps on the tag, expected 4"

grep -qF 'version_tag="${image}:${VERSION}"' "$action" \
  || fail "action does not tag its version"
grep -qF '${image}:${CHANNEL_TAG}' "$action" \
  || fail "action does not tag its channel"
grep -qF 'sha_tag="${image}:sha-${GITHUB_SHA:0:7}"' "$action" \
  || fail "action does not tag its source commit"
grep -qF 'build-args: ${{ inputs.build-args }}' "$action" \
  || fail "action does not pass build arguments"
grep -qF 'org.opencontainers.image.revision=${{ github.sha }}' "$action" \
  || fail "action does not record the source commit"

grep -qF 'context: ${{ inputs.context }}' "$action" \
  || fail "action does not use the image context"
grep -qF 'file: ${{ inputs.containerfile }}' "$action" \
  || fail "action does not use the Containerfile"
grep -qF 'platforms: linux/amd64' "$action" || fail "action does not build linux/amd64"
grep -qF 'push: false' "$action" || fail "action pushes before scanning"
grep -qF 'image-ref: ${{ steps.tags.outputs.version-tag }}' "$action" \
  || fail "action does not scan the version image"
grep -qF 'name: Scan ${{ inputs.image }} with Trivy' "$action" \
  || fail "action does not scan the image"
grep -qF 'severity: CRITICAL' "$action" || fail "action does not scan critical findings"
grep -qF "exit-code: '1'" "$action" || fail "action does not fail on findings"
grep -qF 'ignore-unfixed: true' "$action" || fail "action does not ignore unfixed findings"
grep -qF "if: inputs.push == 'true'" "$action" || fail "action does not gate pushing"
grep -qF 'docker push "$tag"' "$action" || fail "action does not push its tags"

for step in 'docker/build-push-action@' 'aquasecurity/trivy-action@'; do
  count=$(grep -cF "$step" "$action" || true)
  [ "$count" -eq 1 ] || fail "action uses $step $count times, expected 1"
done

grep -qF '  pull_request:' "$ci" || fail "CI does not run on pull requests"
grep -qF 'run: scripts/check-version.sh origin/main HEAD' "$ci" \
  || fail "CI does not check version bumps against main"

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
