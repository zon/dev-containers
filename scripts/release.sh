#!/usr/bin/env bash
set -euo pipefail

if [[ -n "$(git status --porcelain)" ]]; then
    echo "error: working tree is not clean" >&2
    exit 1
fi

git fetch --quiet origin dev main
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"$script_dir/check-version.sh" --require-bump origin/main origin/dev

images="base-dev go-dev terraform-dev rust-dev bevy-dev"
version_variable() {
    case "$1" in
        base-dev) echo base_version ;;
        go-dev) echo go_dev_version ;;
        terraform-dev) echo terraform_dev_version ;;
        rust-dev) echo rust_dev_version ;;
        bevy-dev) echo bevy_dev_version ;;
    esac
}
read_value() {
    local ref="$1" name="$2"
    git show "$ref:justfile" | sed -n "s/^${name} := \"\([^\"]*\)\"/\1/p" | head -n 1
}
version_gt() {
    [[ "$1" != "$2" ]] && [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

for image in $images; do
    variable="$(version_variable "$image")"
    dev_version="$(read_value origin/dev "$variable")"
    main_version="$(read_value origin/main "$variable")"
    if ! version_gt "$dev_version" "$main_version"; then
        continue
    fi
    if ! git tag --points-at origin/dev | grep -qE "^${image}-v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-d[1-9][0-9]*$"; then
        echo "error: dev tip has no ${image} dev release; wait for the dev build" >&2
        exit 1
    fi
done

git switch main
git pull --ff-only --quiet
if ! git merge-base --is-ancestor origin/main origin/dev; then
    echo "error: dev does not contain main; merge main into dev first" >&2
    exit 1
fi
git merge --ff-only origin/dev
git push origin main
