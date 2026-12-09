#!/bin/sh
set -eu

justfile=${1:-justfile}

fail() {
  echo "build recipes: $*" >&2
  exit 1
}

build_count() {
  printf '%s\n' "$1" | awk -v image="$2" '
    index($0, "-f containers/" image "/Containerfile containers/" image) { count++ }
    END { print count + 0 }
  '
}

images="base go terraform rust bevy"

aggregate=$(just --dry-run --justfile "$justfile" build 2>&1)

for image in $images; do
  count=$(build_count "$aggregate" "$image")
  [ "$count" -eq 1 ] \
    || fail "just build builds $image-dev $count times"
done

total=$(printf '%s\n' "$aggregate" | grep -c '^podman build' || true)
[ "$total" -eq 5 ] || fail "just build runs $total builds, expected 5"

for image in $images; do
  recipe=$(just --dry-run --justfile "$justfile" "build-$image" 2>&1)

  count=$(build_count "$recipe" "$image")
  [ "$count" -eq 1 ] \
    || fail "just build-$image builds $image-dev $count times"

  case "$image" in
    base) forbidden="go terraform rust bevy" ;;
    go) forbidden="terraform rust bevy" ;;
    terraform) forbidden="rust bevy" ;;
    rust) forbidden="go terraform bevy" ;;
    bevy) forbidden="go terraform" ;;
  esac

  for other in $forbidden; do
    count=$(build_count "$recipe" "$other")
    [ "$count" -eq 0 ] \
      || fail "just build-$image also builds $other-dev"
  done
done

echo "build recipe checks passed"
