#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT

fail() {
  echo "versioning: $*" >&2
  exit 1
}

make_repo() {
  directory=$1
  mkdir -p "$directory"
  cp -R "$repo/justfile" "$repo/containers" "$repo/scripts" "$directory/"
  git -C "$directory" init -q -b main
  git -C "$directory" config user.name test
  git -C "$directory" config user.email test@example.com
  git -C "$directory" add .
  git -C "$directory" commit -q -m main
}

set_version() {
  file=$1
  variable=$2
  value=$3
  sed -i "s/^${variable} := .*/${variable} := \"${value}\"/" "$file"
}

just_value() {
  file=$1
  variable=$2
  sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" "$file" | head -n 1
}

expect_failure() {
  description=$1
  shift
  if "$@" >/dev/null 2>&1; then
    fail "$description"
  fi
}

expect_success() {
  description=$1
  shift
  if ! "$@" >/dev/null 2>&1; then
    fail "$description"
  fi
}

work="$temporary/check"
make_repo "$work"
git -C "$work" switch -q -c dev

check() {
  (cd "$work" && "$work/scripts/check-version.sh" "$@")
}

release_version() {
  (cd "$work" && "$work/scripts/release-version.sh" "$@")
}

printf '\n# change\n' >> "$work/containers/go/Containerfile"
git -C "$work" commit -q -am "change go without bump"
expect_failure "allowed a changed image without a version bump" \
  check main HEAD

base_version=$(just_value "$work/justfile" base_version)

git -C "$work" reset -q --hard main
set_version "$work/justfile" go_dev_version 1.9.9
git -C "$work" commit -q -am "bump go without child"
printf '\n# change\n' >> "$work/containers/go/Containerfile"
git -C "$work" commit -q -am "change go with bump"
expect_failure "allowed a parent change without bumping its child" \
  check main HEAD

git -C "$work" reset -q --hard main
printf '\n# change\n' >> "$work/containers/go/Containerfile"
sed -i "s/^ARG GO_DEV_VERSION=.*/ARG GO_DEV_VERSION=1.9.9/" "$work/containers/go/Containerfile"
set_version "$work/justfile" go_dev_version 1.9.9
sed -i "s/^ARG GO_IMAGE=.*/ARG GO_IMAGE=ghcr.io\/zon\/go-dev:1.9.9/" "$work/containers/terraform/Containerfile"
set_version "$work/justfile" terraform_dev_version 1.9.9
git -C "$work" commit -q -am "change go and bump its child"
expect_success "rejected a changed image with its child bumped" \
  check main HEAD
expect_success "--require-bump rejected a real bump" \
  check --require-bump main HEAD

git -C "$work" reset -q --hard main
expect_failure "--require-bump accepted no version change" \
  check --require-bump main HEAD

git -C "$work" reset -q --hard main
set_version "$work/justfile" base_version 9.9.9
printf '\n# change\n' >> "$work/containers/base/Containerfile"
git -C "$work" commit -q -am "change base without children"
expect_failure "allowed a base change without bumping its descendants" \
  check main HEAD

git -C "$work" reset -q --hard main
set_version "$work/justfile" go_version 9.9.9
git -C "$work" commit -q -am "change go tool pin without bump"
expect_failure "allowed a justfile pin change without an image bump" \
  check main HEAD

prod_output=$(release_version prod base-dev)
printf '%s\n' "$prod_output" | grep -qF "publish=true" || fail "prod release did not publish"
printf '%s\n' "$prod_output" | grep -qF "version=${base_version}" || fail "prod release used the wrong version"
printf '%s\n' "$prod_output" | grep -qF "channel=latest" || fail "prod release used the wrong channel"
printf '%s\n' "$prod_output" | grep -qF "git-tag=base-dev-v${base_version}" || fail "prod release used the wrong git tag"

git -C "$work" reset -q --hard main
dev_output=$(release_version dev base-dev)
printf '%s\n' "$dev_output" | grep -qF "publish=false" \
  || fail "dev release published an image with no change from main"

set_version "$work/justfile" base_version 9.9.9
git -C "$work" commit -q -am "bump base for dev"
dev_output=$(release_version dev base-dev)
printf '%s\n' "$dev_output" | grep -qF "publish=true" || fail "dev release did not publish an unreleased image"
printf '%s\n' "$dev_output" | grep -qF "version=9.9.9-d1" || fail "dev release did not start at d1"
printf '%s\n' "$dev_output" | grep -qF "channel=dev" || fail "dev release used the wrong channel"
printf '%s\n' "$dev_output" | grep -qF "git-tag=base-dev-v9.9.9-d1" || fail "dev release used the wrong git tag"

git -C "$work" tag base-dev-v9.9.9-d1
dev_output=$(release_version dev base-dev)
printf '%s\n' "$dev_output" | grep -qF "publish=false" \
  || fail "dev release published a commit that already has a dev tag"

git -C "$work" tag -d base-dev-v9.9.9-d1 >/dev/null
git -C "$work" tag base-dev-v0.9.0-d4 main
git -C "$work" tag base-dev-v0.9.0-d7 main
dev_output=$(release_version dev base-dev)
printf '%s\n' "$dev_output" | grep -qF "version=9.9.9-d8" \
  || fail "dev release did not continue the dev number sequence"

# Promotion fast-forwards main to dev once every unreleased image has a dev tag.
remote="$temporary/origin.git"
git init -q --bare "$remote"
promote="$temporary/promote"
git clone -q "$remote" "$promote" 2>/dev/null
cp -R "$repo/justfile" "$repo/containers" "$repo/scripts" "$promote/"
git -C "$promote" config user.name test
git -C "$promote" config user.email test@example.com
git -C "$promote" add .
git -C "$promote" commit -q -m main
git -C "$promote" push -q -u origin main
git -C "$promote" switch -q -c dev
printf '\n# change\n' >> "$promote/containers/go/Containerfile"
sed -i "s/^ARG GO_DEV_VERSION=.*/ARG GO_DEV_VERSION=1.9.9/" "$promote/containers/go/Containerfile"
set_version "$promote/justfile" go_dev_version 1.9.9
sed -i "s/^ARG GO_IMAGE=.*/ARG GO_IMAGE=ghcr.io\/zon\/go-dev:1.9.9/" "$promote/containers/terraform/Containerfile"
set_version "$promote/justfile" terraform_dev_version 1.9.9
git -C "$promote" commit -q -am "dev change"
git -C "$promote" push -q -u origin dev

main_before=$(git -C "$promote" rev-parse origin/main)
expect_failure "promoted dev without dev release tags" \
  sh -c "cd '$promote' && '$promote/scripts/release.sh'"
[ "$(git -C "$promote" rev-parse origin/main)" = "$main_before" ] \
  || fail "failed promotion moved main"

git -C "$promote" tag "go-dev-v9.9.9-d1"
git -C "$promote" tag "terraform-dev-v9.9.9-d1"
git -C "$promote" push -q origin --tags
expect_success "promotion failed with dev release tags" \
  sh -c "cd '$promote' && '$promote/scripts/release.sh'"
[ "$(git -C "$remote" rev-parse main)" = "$(git -C "$remote" rev-parse dev)" ] \
  || fail "promotion did not fast-forward main to dev"

printf '%s\n' "versioning checks passed"
