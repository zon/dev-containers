#!/bin/sh
set -eu

justfile=${1:-justfile}
directory=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

for image in base go terraform rust bevy; do
  printf '%s=%s\n' "$image" "$("$directory/version.sh" "$image-dev" "$justfile")"
done
