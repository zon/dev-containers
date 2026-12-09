#!/bin/sh
set -eu

image=${1:?image}
justfile=${2:-justfile}

case "$image" in
  base-dev) variable=base_version ;;
  go-dev) variable=go_dev_version ;;
  terraform-dev) variable=terraform_dev_version ;;
  rust-dev) variable=rust_dev_version ;;
  bevy-dev) variable=bevy_dev_version ;;
  *) echo "unknown image: $image" >&2; exit 1 ;;
esac

value=$(sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" "$justfile")
[ -n "$value" ] || { echo "missing $variable in $justfile" >&2; exit 1; }
printf '%s\n' "$value"
