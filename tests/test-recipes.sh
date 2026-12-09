#!/bin/sh
set -eu

justfile=${1:-justfile}

fail() {
  echo "test recipes: $*" >&2
  exit 1
}

tool_check_count() {
  printf '%s\n' "$1" | awk -v image="$2" '
    index($0, "podman run --rm --entrypoint /bin/sh ghcr.io/zon/" image "-dev:dev") { count++ }
    END { print count + 0 }
  '
}

images="base go terraform rust bevy"

aggregate=$(just --dry-run --justfile "$justfile" test 2>&1)

for image in $images; do
  count=$(tool_check_count "$aggregate" "$image")
  [ "$count" -eq 1 ] \
    || fail "just test checks $image-dev $count times"
done

total=$(printf '%s\n' "$aggregate" | grep -c '^podman run --rm --entrypoint /bin/sh' || true)
[ "$total" -eq 5 ] || fail "just test runs $total tool checks, expected 5"

for image in $images; do
  recipe=$(just --dry-run --justfile "$justfile" "test-$image" 2>&1)

  count=$(tool_check_count "$recipe" "$image")
  [ "$count" -eq 1 ] \
    || fail "just test-$image checks $image-dev $count times"

  case "$image" in
    base) forbidden="go terraform rust bevy" ;;
    go) forbidden="terraform rust bevy" ;;
    terraform) forbidden="go rust bevy" ;;
    rust) forbidden="go terraform bevy" ;;
    bevy) forbidden="go terraform" ;;
  esac

  for other in $forbidden; do
    count=$(tool_check_count "$recipe" "$other")
    [ "$count" -eq 0 ] \
      || fail "just test-$image also checks $other-dev"
  done
done

echo "test recipe checks passed"
