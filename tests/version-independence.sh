#!/bin/sh
set -eu

justfile=${1:-justfile}

fail() {
  echo "version independence: $*" >&2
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

version_argument() {
  case "$1" in
    base) echo BASE_VERSION ;;
    go) echo GO_DEV_VERSION ;;
    terraform) echo TERRAFORM_DEV_VERSION ;;
    rust) echo RUST_DEV_VERSION ;;
    bevy) echo BEVY_DEV_VERSION ;;
  esac
}

images="base go terraform rust bevy"

for image in $images; do
  variable=$(version_variable "$image")
  grep -qE "^${variable} := \"[^\"]+\"$" "$justfile" \
    || fail "$image does not set $variable to its own literal version"
done

for image in $images; do
  variable=$(version_variable "$image")
  argument=$(version_argument "$image")
  recipe=$(just --justfile "$justfile" --show "build-$image")

  printf '%s\n' "$recipe" | grep -qF -- "--build-arg ${argument}={{ ${variable} }}" \
    || fail "build-$image does not build with $variable"

  for other in $images; do
    if [ "$other" = "$image" ]; then
      continue
    fi
    other_variable=$(version_variable "$other")
    if printf '%s\n' "$recipe" | grep -qF "$other_variable"; then
      fail "build-$image uses $other_variable"
    fi
  done
done

temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT

for image in $images; do
  bumped=$(version_variable "$image")
  sed "s/^${bumped} := .*/${bumped} := \"9.9.9\"/" "$justfile" > "$temporary/justfile"

  for other in $images; do
    variable=$(version_variable "$other")
    actual=$(just --justfile "$temporary/justfile" --evaluate "$variable")

    if [ "$other" = "$image" ]; then
      [ "$actual" = "9.9.9" ] \
        || fail "changing $image did not change $variable"
      continue
    fi

    expected=$(just --justfile "$justfile" --evaluate "$variable")
    [ "$actual" = "$expected" ] \
      || fail "changing $image changed $variable"
  done
done

echo "version independence checks passed"
